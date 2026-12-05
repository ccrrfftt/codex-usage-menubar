import Foundation
import Darwin

/// Isolates blocking process I/O on a utility queue, one read at a time per provider.
final class QuotaQueryWorker: Sendable {
    private let queue: DispatchQueue

    init(label: String) {
        queue = DispatchQueue(label: label, qos: .utility, autoreleaseFrequency: .workItem)
    }

    func read<Value: Sendable>(_ operation: @escaping @Sendable (QueryCancellation) throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        let cancellation = QueryCancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    let result = Result {
                        try cancellation.check()
                        return try operation(cancellation)
                    }
                    continuation.resume(with: result)
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }
}

/// A single-byte pipe wakes a blocked poll immediately without a polling timer.
final class QueryCancellation: @unchecked Sendable {
    let signal = Pipe()
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.withLock {
            guard !cancelled else { return }
            cancelled = true
            try? signal.fileHandleForWriting.write(contentsOf: Data([1]))
        }
    }

    func check() throws {
        if lock.withLock({ cancelled }) { throw CancellationError() }
    }
}

final class QuotaProcess {
    private let process = Process()
    private let exited = DispatchSemaphore(value: 0)
    private let input: Pipe?
    private let output = Pipe()
    private let cancellation: QueryCancellation
    private let deadline: TimeInterval

    init(executable: URL, arguments: [String], directory: URL, timeout: TimeInterval,
         cancellation: QueryCancellation, acceptsInput: Bool = false, environment: [String: String]? = nil) {
        self.cancellation = cancellation
        input = acceptsInput ? Pipe() : nil
        deadline = ProcessInfo.processInfo.systemUptime + timeout
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = environment
        process.standardInput = input.map { $0 as Any } ?? FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let exited = self.exited
        process.terminationHandler = { _ in exited.signal() }
    }

    func start() throws {
        try cancellation.check()
        try process.run()
    }

    func write(_ bytes: Data) throws {
        try cancellation.check()
        guard let input, process.isRunning else { throw QuotaError.disconnected }
        try input.fileHandleForWriting.write(contentsOf: bytes)
    }

    func checkDeadline() throws -> TimeInterval {
        try cancellation.check()
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0 else { throw QuotaError.timedOut }
        return remaining
    }

    func readChunk() throws -> Data {
        while true {
            let remaining = try checkDeadline()
            var descriptors = [
                pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0),
                pollfd(fd: cancellation.signal.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            ]
            let ready = Darwin.poll(&descriptors, 2, Int32(max(1, remaining * 1000)))
            try cancellation.check()
            if ready < 0 {
                if errno == EINTR { continue }
                throw QuotaError.disconnected
            }
            if ready > 0 { return output.fileHandleForReading.availableData }
        }
    }

    func waitForExit() throws -> Int32 {
        while process.isRunning {
            let remaining = try checkDeadline()
            if exited.wait(timeout: .now() + min(0.05, remaining)) == .success { break }
        }
        try cancellation.check()
        return process.terminationStatus
    }

    func close() {
        try? input?.fileHandleForWriting.close()
        defer { try? output.fileHandleForReading.close() }
        guard process.isRunning else { return }
        // Prefer EOF shutdown before terminating a stalled child owned by this read.
        if exited.wait(timeout: .now() + .milliseconds(100)) == .success { return }
        if process.isRunning { process.terminate() }
        if exited.wait(timeout: .now() + .milliseconds(250)) == .success { return }
        if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
        _ = exited.wait(timeout: .now() + .milliseconds(250))
    }
}
