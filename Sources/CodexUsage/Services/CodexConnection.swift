import Foundation

protocol QuotaReading: Sendable {
    func read() async throws -> QuotaSnapshot
}

/// Serial utility work; each read owns and closes its process before returning.
final class CodexConnection: QuotaReading, Sendable {
    private let worker = QuotaQueryWorker(label: "local.codexusage.connection")
    private let executable: URL?
    private let runtime: URL
    private let timeout: TimeInterval

    init(executable: URL? = nil, runtime: URL? = nil, timeout: TimeInterval = 25) {
        self.executable = executable
        self.runtime = runtime ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("local.codexusage.menubar/runtime", isDirectory: true)
        self.timeout = timeout
    }

    func read() async throws -> QuotaSnapshot {
        try await worker.read { [self] cancellation in
            let session = try QuerySession(executable: executable ?? Self.findExecutable(),
                                           runtime: runtime, timeout: timeout, cancellation: cancellation)
            return try session.read()
        }
    }

    static func findExecutable(
        applicationDirectories: [URL] = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        ],
        standalonePaths: [String] = ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
    ) throws -> URL {
        // Prefer the packaged launcher; retain the native payload and older layout
        // as fallbacks. Resolve on each query so a desktop update needs no restart.
        let relativePaths = [
            "Contents/Resources/codex-cli/bin/codex",
            "Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "Contents/Resources/codex"
        ]
        let files = FileManager.default
        func isExecutable(_ url: URL) -> Bool {
            var isDirectory: ObjCBool = false
            return files.fileExists(atPath: url.path, isDirectory: &isDirectory) &&
                !isDirectory.boolValue && files.isExecutableFile(atPath: url.path)
        }
        func bundledExecutable(in apps: [URL]) -> URL? {
            apps.lazy.flatMap { app in relativePaths.map { app.appendingPathComponent($0) } }
                .first(where: isExecutable)
        }

        let standardApps = applicationDirectories.flatMap { directory in
            ["ChatGPT.app", "Codex.app"].map { directory.appendingPathComponent($0, isDirectory: true) }
        }
        if let executable = bundledExecutable(in: standardApps) { return executable }

        // The combined ChatGPT app still uses the Codex bundle identifier, even
        // when users rename it or keep a separate copy of ChatGPT Classic.
        for directory in applicationDirectories {
            let apps = try? files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                      options: .skipsHiddenFiles)
            let renamedApps = (apps ?? []).filter { app in
                app.pathExtension == "app" && Bundle(url: app)?.bundleIdentifier == "com.openai.codex"
            }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            if let executable = bundledExecutable(in: renamedApps) { return executable }
        }

        let standaloneExecutables = standalonePaths.lazy.map { URL(fileURLWithPath: $0) }
        guard let executable = standaloneExecutables.first(where: isExecutable) else { throw QuotaError.unavailable }
        return executable
    }
}

private final class QuerySession {
    private let process: QuotaProcess
    private let cancellation: QueryCancellation
    private let decoder = JSONDecoder()
    private var buffer = Data()
    private var serial = 0

    init(executable: URL, runtime: URL, timeout: TimeInterval, cancellation: QueryCancellation) throws {
        self.cancellation = cancellation
        try FileManager.default.createDirectory(at: runtime, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let quoted = String(decoding: try encoder.encode(runtime.path), as: UTF8.self)
        process = QuotaProcess(executable: executable,
                               arguments: ["app-server", "--listen", "stdio://", "-c", "sqlite_home=" + quoted,
                                           "-c", "log_dir=" + quoted, "-c", "analytics.enabled=false"],
                               directory: runtime, timeout: timeout, cancellation: cancellation, acceptsInput: true)
    }

    func read() throws -> QuotaSnapshot {
        defer { process.close() }
        do {
            try process.start()
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
            let _: EmptyResult = try call("initialize", params: ["clientInfo": [
                "name": "codex_usage_menubar", "title": "Codex Usage Menu Bar", "version": version
            ]])
            try send(["method": "initialized"])
            return try call("account/rateLimits/read")
        } catch {
            try cancellation.check()
            throw error is QuotaError ? error : (error is DecodingError ? QuotaError.malformed : QuotaError.disconnected)
        }
    }

    private struct EmptyResult: Decodable {}
    private static let responseIDKey = CodingUserInfoKey(rawValue: "responseID")!
    private struct Response<Value: Decodable>: Decodable {
        let matches: Bool
        let result: Value?

        private enum CodingKeys: String, CodingKey { case id, result, error }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let id = try? values.decode(Int.self, forKey: .id)
            matches = id != nil && id == decoder.userInfo[QuerySession.responseIDKey] as? Int
            guard matches else { result = nil; return }
            if values.contains(.error), try !values.decodeNil(forKey: .error) { throw QuotaError.account }
            result = try values.decodeIfPresent(Value.self, forKey: .result)
        }
    }

    private func send(_ object: [String: Any]) throws {
        var bytes = try JSONSerialization.data(withJSONObject: object)
        bytes.append(10)
        try process.write(bytes)
    }

    private func call<Value: Decodable>(_ method: String, params: [String: Any]? = nil) throws -> Value {
        serial += 1
        var request: [String: Any] = ["method": method, "id": serial]
        if let params { request["params"] = params }
        try send(request)
        decoder.userInfo[Self.responseIDKey] = serial
        while true {
            // Decode directly into the result model, avoiding a JSON dictionary round trip.
            let response = try decoder.decode(Response<Value>.self, from: readLine())
            guard response.matches else { continue }
            guard let result = response.result else { throw QuotaError.malformed }
            return result
        }
    }

    private func readLine() throws -> Data {
        while true {
            _ = try process.checkDeadline()
            if let end = buffer.firstIndex(of: 10) {
                let line = Data(buffer[..<end])
                buffer.removeSubrange(...end)
                return line
            }
            let bytes = try process.readChunk()
            guard !bytes.isEmpty else { throw QuotaError.disconnected }
            buffer.append(bytes)
            guard buffer.count <= 4_000_000 else { throw QuotaError.malformed }
        }
    }

}
