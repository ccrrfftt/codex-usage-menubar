import Foundation

final class GrokConnection: QuotaReading, Sendable {
    private let worker = QuotaQueryWorker(label: "local.codexusage.grok.connection")
    private let executable: URL?
    private let runtime: URL
    private let timeout: TimeInterval

    init(executable: URL? = nil, runtime: URL? = nil, timeout: TimeInterval = 25) {
        self.executable = executable
        self.runtime = runtime ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("codexusage-grok", isDirectory: true)
        self.timeout = timeout
    }

    func read() async throws -> QuotaSnapshot {
        try await worker.read { [self] cancellation in
            let cli = try executable ?? Self.findExecutable()
            try FileManager.default.createDirectory(at: runtime, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            // Reuse the CLI's login with its normal home and an isolated leader socket.
            let allowed = ["HOME", "USER", "LOGNAME", "PATH", "LANG", "LC_CTYPE", "TMPDIR"]
            let environment = ProcessInfo.processInfo.environment.filter { allowed.contains($0.key) }
            let process = QuotaProcess(
                executable: cli, arguments: ["usage", "--json", "--leader-socket",
                                            runtime.appendingPathComponent("usage.sock").path],
                directory: runtime, timeout: timeout, cancellation: cancellation, environment: environment)
            defer { process.close() }
            do {
                try process.start()
                var response = Data()
                while true {
                    let bytes = try process.readChunk()
                    if bytes.isEmpty { break }
                    response.append(bytes)
                    guard response.count <= 262_144 else { throw QuotaError.malformed }
                }
                guard try process.waitForExit() == 0 else { throw QuotaError.grokQueryFailed }
                return try JSONDecoder().decode(GrokUsageResponse.self, from: response).snapshot()
            } catch {
                try cancellation.check()
                throw error is QuotaError ? error : (error is DecodingError ? QuotaError.malformed : QuotaError.grokQueryFailed)
            }
        }
    }

    private static func findExecutable() throws -> URL {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        let candidates = [home.appendingPathComponent(".local/bin/grok"),
                          home.appendingPathComponent(".grok/bin/grok"),
                          URL(fileURLWithPath: "/opt/homebrew/bin/grok"),
                          URL(fileURLWithPath: "/usr/local/bin/grok")]
        guard let cli = candidates.first(where: { url in
            var directory: ObjCBool = false
            return files.fileExists(atPath: url.path, isDirectory: &directory)
                && !directory.boolValue && files.isExecutableFile(atPath: url.path)
        }) else { throw QuotaError.grokCLINotFound }
        return cli
    }
}
