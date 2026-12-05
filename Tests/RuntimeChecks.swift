import Combine
import Foundation
import Darwin

private actor ControlledReader: QuotaReading {
    private(set) var requests = 0
    private var pending: [Int: CheckedContinuation<QuotaSnapshot, Error>] = [:]

    func read() async throws -> QuotaSnapshot {
        try await withCheckedThrowingContinuation { continuation in
            pending[requests] = continuation
            requests += 1
        }
    }

    // Deliberately allows a late reply after cancellation to exercise stale-result rejection.
    func resolve(_ id: Int, _ result: Result<QuotaSnapshot, Error>) {
        pending.removeValue(forKey: id)?.resume(with: result)
    }
}

@MainActor
private final class TestClock { var value: TimeInterval = 1000 }

@MainActor
private final class TestScheduler: RefreshScheduling {
    private(set) var delay: TimeInterval?
    private var action: (@MainActor () -> Void)?
    func schedule(after delay: TimeInterval, action: @escaping @MainActor () -> Void) {
        self.delay = delay
        self.action = action
    }
    func cancel() { delay = nil; action = nil }
    func fire() {
        let pending = action
        cancel()
        pending?()
    }
}

@main @MainActor
struct RuntimeChecks {
    private static var checked = 0

    static func check(_ success: Bool, _ label: String) {
        precondition(success, "FAILED: " + label)
        checked += 1
        print("PASS: " + label)
    }

    static func waitFor(_ condition: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw QuotaError.timedOut
    }

    static func snapshot(used: Int) throws -> QuotaSnapshot {
        try JSONDecoder().decode(QuotaSnapshot.self,
                                 from: Data("{\"rateLimits\":{\"primary\":{\"usedPercent\":\(used)}}}".utf8))
    }

    static func checkStore() async throws {
        let reader = ControlledReader(), clock = TestClock()
        let store = UsageStore(connection: reader, monitor: nil, preferences: nil, startImmediately: false, uptime: { clock.value })
        defer { store.stop() }
        var publications = 0, menuUpdates = 0
        let observation = store.$state.dropFirst().sink { _ in publications += 1 }
        let menuObservation = store.$state.map(\.statusItem).removeDuplicates().sink { _ in menuUpdates += 1 }
        defer { observation.cancel(); menuObservation.cancel() }
        store.refresh()
        store.refresh()
        try await waitFor { await reader.requests == 1 }
        check(await reader.requests == 1, "simultaneous refresh triggers share one request")
        await reader.resolve(0, .success(try snapshot(used: 65)))
        try await waitFor { !store.state.isRefreshing }
        check(publications == 2 && store.state.remaining == 35, "successful refresh publishes exactly start and coherent completion")
        clock.value += 30
        store.prepareForDisplay()
        await Task.yield()
        check(await reader.requests == 1 && menuUpdates == 3, "opening a fresh panel neither queries nor rewrites the menu bar")
        clock.value += 31
        store.prepareForDisplay()
        try await waitFor { await reader.requests == 2 }
        await reader.resolve(1, .failure(QuotaError.timedOut))
        try await waitFor { !store.state.isRefreshing }
        check(store.state.remaining == 35 && store.state.stale && store.state.lastError != nil,
              "failure preserves and marks the last successful snapshot")
        clock.value += 61
        store.prepareForDisplay()
        await Task.yield()
        check(await reader.requests == 2, "opening the panel respects failure backoff")
        clock.value += 60
        store.prepareForDisplay()
        try await waitFor { await reader.requests == 3 }
        var offline = EnergyState(); offline.networkAvailable = false
        store.updateSystemState(offline)
        check(!store.state.isRefreshing, "going offline clears the cancelled request state immediately")
        clock.value += 6
        store.updateSystemState(EnergyState())
        try await waitFor { await reader.requests == 4 }
        await reader.resolve(2, .success(try snapshot(used: 99)))
        try await Task.sleep(for: .milliseconds(20))
        check(store.state.isRefreshing && store.state.remaining == 35, "late cancelled reply cannot overwrite a reconnect request")
        await reader.resolve(3, .success(try snapshot(used: 10)))
        try await waitFor { !store.state.isRefreshing }
        check(store.state.remaining == 90 && store.state.lastError == nil, "reconnect commits only the new successful result")
        clock.value += 61
        store.refresh()
        try await waitFor { await reader.requests == 5 }
        store.stop()
        store.refresh()
        await reader.resolve(4, .success(try snapshot(used: 99)))
        try await Task.sleep(for: .milliseconds(20))
        let finalRequests = await reader.requests
        check(store.state.remaining == 90 && finalRequests == 5, "stop cancels pending work and rejects further refreshes")
    }

    static func checkExecutableDiscovery() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("codex-discovery-checks-" + UUID().uuidString)
        let system = root.appendingPathComponent("Applications")
        let user = root.appendingPathComponent("User/Applications")
        defer { try? files.removeItem(at: root) }
        func fixture(_ path: String, under directory: URL = system, executable: Bool = true) throws -> URL {
            let url = directory.appendingPathComponent(path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: url)
            try files.setAttributes([.posixPermissions: executable ? 0o700 : 0o600], ofItemAtPath: url.path)
            return url
        }
        func discover(_ fallback: [String] = []) throws -> URL {
            try CodexConnection.findExecutable(applicationDirectories: [system, user], standalonePaths: fallback)
        }
        let legacy = try fixture("ChatGPT.app/Contents/Resources/codex")
        let payload = try fixture("ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex")
        let launcher = try fixture("ChatGPT.app/Contents/Resources/codex-cli/bin/codex")
        check(try discover() == launcher, "current packaged launcher takes precedence over older layouts")
        try files.removeItem(at: launcher)
        check(try discover() == payload, "native CLI payload remains usable when the launcher is absent")
        try files.removeItem(at: payload)
        check(try discover() == legacy, "legacy desktop layout remains compatible")
        try files.removeItem(at: legacy)
        let userLauncher = try fixture("Codex.app/Contents/Resources/codex-cli/bin/codex", under: user)
        check(try discover() == userLauncher, "Codex-named app in the user Applications directory is discovered")
        try files.removeItem(at: userLauncher)
        let standalone = try fixture("Homebrew/bin/codex", under: root)
        check(try discover([standalone.path]) == standalone, "standalone CLI remains a fallback")
        let renamed = try fixture("ChatGPT 2.app/Contents/Resources/codex-cli/bin/codex", under: user)
        let renamedApp = user.appendingPathComponent("ChatGPT 2.app")
        let info = renamedApp.appendingPathComponent("Contents/Info.plist")
        let plist = try PropertyListEncoder().encode(["CFBundleIdentifier": "com.openai.codex"])
        try plist.write(to: info)
        let discovered = try discover([standalone.path])
        check(discovered.resolvingSymlinksInPath().path == renamed.resolvingSymlinksInPath().path,
              "renamed ChatGPT bundle is discovered by the Codex bundle identifier")
        try files.removeItem(at: renamedApp)
        let unreadable = try fixture("ChatGPT.app/Contents/Resources/codex-cli/bin/codex", executable: false)
        check(try discover([standalone.path]) == standalone, "non-executable candidates are skipped")
        try files.removeItem(at: unreadable)
        try files.createDirectory(at: launcher, withIntermediateDirectories: true)
        check(try discover([standalone.path]) == standalone, "directories cannot be selected as executables")
        var unavailable = false
        do { _ = try discover() } catch QuotaError.unavailable { unavailable = true }
        check(unavailable, "missing CLI reports the existing unavailable state")
    }

    static func checkProcess() async throws {
        let executable = URL(fileURLWithPath: CommandLine.arguments[1])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("codex-usage-checks-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func directory(_ name: String, mode: String) throws -> URL {
            let url = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try mode.write(to: url.appendingPathComponent("mode"), atomically: true, encoding: .utf8)
            return url
        }
        func contents(_ file: URL) -> String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }
        let normal = try directory("normal", mode: "normal")
        let client = CodexConnection(executable: executable, runtime: normal)
        check(try await client.read().main?.headline?.remaining == 35, "subprocess handles notifications and split JSON responses")
        check(contents(normal.appendingPathComponent("requests")) == "initialize\ninitialized\naccount/rateLimits/read\n",
              "subprocess sends only handshake and read-only quota request")
        let descriptorsBefore = try FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count
        for _ in 0..<8 { _ = try await client.read() }
        try await Task.sleep(for: .milliseconds(100))
        let descriptorsAfter = try FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count
        check(descriptorsAfter <= descriptorsBefore + 2, "repeated reads do not accumulate pipe descriptors")
        let hung = try directory("hung", mode: "hang")
        let hungClient = CodexConnection(executable: executable, runtime: hung)
        let pending = Task { try await hungClient.read() }
        try await waitFor { contents(hung.appendingPathComponent("requests")).contains("account/rateLimits/read") }
        let start = ProcessInfo.processInfo.systemUptime
        pending.cancel()
        var wasCancelled = false
        do { _ = try await pending.value } catch is CancellationError { wasCancelled = true }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        check(wasCancelled && elapsed < 1, "cancellation interrupts a blocked read in under one second")
        let pid = Int32(contents(hung.appendingPathComponent("pid")))!
        try await waitFor { kill(pid, 0) != 0 }
        check(kill(pid, 0) != 0, "cancelled query process exits")
        try "normal".write(to: hung.appendingPathComponent("mode"), atomically: true, encoding: .utf8)
        check(try await hungClient.read().main?.headline?.remaining == 35, "connection remains reusable after cancellation")
        let slow = try directory("slow", mode: "slow")
        var timedOut = false
        do { _ = try await CodexConnection(executable: executable, runtime: slow, timeout: 0.4).read() }
        catch QuotaError.timedOut { timedOut = true }
        check(timedOut, "handshake and quota read share a single total deadline")
        let malformed = try directory("malformed", mode: "malformed")
        var malformedRejected = false
        do { _ = try await CodexConnection(executable: executable, runtime: malformed).read() }
        catch QuotaError.malformed { malformedRejected = true }
        check(malformedRejected, "malformed responses fail without waiting for the timeout")
        let denied = try directory("denied", mode: "error")
        var safeError = false
        do { _ = try await CodexConnection(executable: executable, runtime: denied).read() }
        catch QuotaError.account { safeError = true }
        check(safeError, "upstream error details do not escape into the UI")
        let unrelated = try directory("unrelated", mode: "unrelated")
        check(try await CodexConnection(executable: executable, runtime: unrelated).read().main?.headline?.remaining == 35,
              "unrelated response shapes and string IDs are ignored before decoding their payload")
        let stubborn = try directory("stubborn", mode: "stubborn")
        let stubbornRead = Task { try await CodexConnection(executable: executable, runtime: stubborn).read() }
        try await waitFor { contents(stubborn.appendingPathComponent("requests")).contains("account/rateLimits/read") }
        let stubbornPID = Int32(contents(stubborn.appendingPathComponent("pid")))!
        let cleanupStarted = ProcessInfo.processInfo.systemUptime
        stubbornRead.cancel()
        var stubbornCancelled = false
        do { _ = try await stubbornRead.value } catch is CancellationError { stubbornCancelled = true }
        let cleanupElapsed = ProcessInfo.processInfo.systemUptime - cleanupStarted
        let childExited = kill(stubbornPID, 0) != 0
        if !childExited { kill(stubbornPID, SIGKILL) } // Cleanup before reporting a failed assertion.
        check(stubbornCancelled && childExited && cleanupElapsed < 1.5,
              "a child ignoring SIGTERM is gone before cancellation completes")
        let grokRuntime = try directory("grok-normal", mode: "normal")
        let grokClient = GrokConnection(executable: executable, runtime: grokRuntime)
        check(try await grokClient.read().main?.headline?.remaining == 75,
              "Grok uses only the read-only quota command and its own socket")
        let grokError = try directory("grok-error", mode: "error")
        do {
            _ = try await GrokConnection(executable: executable, runtime: grokError).read()
            check(false, "Grok handles a failed CLI exit")
        } catch QuotaError.grokQueryFailed {
            check(true, "Grok handles a failed CLI exit")
        }
        print(String(format: "Unresponsive child cleanup: %.3f seconds", cleanupElapsed))
        print(String(format: "Blocked read cancellation: %.3f seconds; file descriptors: %d -> %d", elapsed, descriptorsBefore, descriptorsAfter))
    }

    static func checkScheduling() async throws {
        let reader = ControlledReader(), clock = TestClock(), scheduler = TestScheduler()
        let store = UsageStore(connection: reader, monitor: nil, scheduler: scheduler, preferences: nil,
                               startImmediately: false, uptime: { clock.value })
        defer { store.stop() }
        store.refresh()
        try await waitFor { await reader.requests == 1 }
        await reader.resolve(0, .success(try snapshot(used: 10)))
        try await waitFor { !store.state.isRefreshing }
        check(scheduler.delay == 60, "store schedules the actual AC timer for one minute")
        var battery = EnergyState(); battery.onBattery = true
        store.updateSystemState(battery)
        check(scheduler.delay == 300, "power change reschedules the actual timer for five minutes on battery")
        clock.value += 4
        store.refresh()
        check(scheduler.delay == 1, "rapid manual refresh keeps a short cooldown")
        store.updateSystemState(EnergyState())
        check(scheduler.delay == 1, "power events cannot postpone an explicitly requested refresh")
        clock.value += 1
        scheduler.fire()
        try await waitFor { await reader.requests == 2 }
        check(await reader.requests == 2, "cooldown fires exactly one pending refresh")
        var offline = EnergyState(); offline.networkAvailable = false
        store.updateSystemState(offline)
        check(scheduler.delay == nil, "offline transition cancels the actual timer")
        await reader.resolve(1, .success(try snapshot(used: 99)))
        clock.value += 6
        store.updateSystemState(EnergyState())
        try await waitFor { await reader.requests == 3 }
        let cleanup = store.stop()
        await reader.resolve(2, .success(try snapshot(used: 99)))
        await cleanup?.value
        check(cleanup != nil && scheduler.delay == nil && store.state.remaining == 90,
              "quit can await cancelled work without accepting its late result")
    }

    static func checkLanguageSwitch() async throws {
        let reader = ControlledReader(), scheduler = TestScheduler(), clock = TestClock()
        let store = UsageStore(connection: reader, monitor: nil, scheduler: scheduler, preferences: nil,
                               startImmediately: false, uptime: { clock.value })
        defer { store.stop() }
        store.refresh()
        try await waitFor { await reader.requests == 1 }
        store.toggleLanguage()
        check(store.state.language == .english && store.state.isRefreshing, "language switches immediately during an in-flight query")
        await reader.resolve(0, .success(try snapshot(used: 65)))
        try await waitFor { !store.state.isRefreshing }
        check(store.state.language == .english && store.state.remaining == 35, "query completion preserves the selected language and quota")
        let updated = store.state.updatedAt
        store.toggleLanguage()
        check(store.state.language == .chinese && store.state.updatedAt == updated && scheduler.delay == 60, "language switch preserves data timestamp and refresh schedule")
        check(await reader.requests == 1, "language switch sends no additional query")
        clock.value += 61
        store.refresh()
        try await waitFor { await reader.requests == 2 }
        await reader.resolve(1, .failure(QuotaError.timedOut))
        try await waitFor { !store.state.isRefreshing }
        store.toggleLanguage()
        check(store.state.lastError == .timedOut && store.state.errorMessage == AppLanguage.english.text(.errorTimedOut), "existing errors switch language without losing their meaning")
    }

    static func main() async throws {
        try checkExecutableDiscovery()
        try await checkStore()
        try await checkScheduling()
        try await checkLanguageSwitch()
        try await checkProcess()
        print("\(checked) runtime checks passed.")
    }
}
