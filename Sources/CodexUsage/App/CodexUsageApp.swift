import SwiftUI
import AppKit
import Combine

@main
struct CodexUsageApp: App {
    @NSApplicationDelegateAdaptor(UsageApplicationDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class UsageApplicationDelegate: NSObject, NSApplicationDelegate {
    private var codexStore: UsageStore?
    private var grokStore: UsageStore?
    private var sharedSettings: AnyCancellable?
    private var statusController: StatusItemController?
    private var terminating = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let codex = UsageStore()
        let grok = UsageStore(connection: GrokConnection(), monitor: nil, preferences: nil, startImmediately: false)
        codexStore = codex
        grokStore = grok
        // The two providers refresh independently but use the same macOS activity signals and locale.
        sharedSettings = codex.$state.sink { [weak grok] state in
            grok?.updateSystemState(state.energy)
            grok?.setLanguage(state.language)
        }
        grok.refresh()
        statusController = StatusItemController(codexStore: codex, grokStore: grok)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.statusController?.showPopover()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusController?.showPopover()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        codexStore?.stop()
        grokStore?.stop()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if terminating { return .terminateLater }
        let pending = [codexStore?.stop(), grokStore?.stop()].compactMap { $0 }
        guard !pending.isEmpty else { return .terminateNow }
        terminating = true
        Task {
            for task in pending { await task.value }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
