import AppKit
import Combine
import SwiftUI

/// Keep only menu-bar chrome in AppKit; the existing SwiftUI view owns the popover.
@MainActor
final class StatusItemController: NSObject {
    private let codexStore: UsageStore
    private let grokStore: UsageStore
    private let item: NSStatusItem
    private let popover = NSPopover()
    private let countdownScheduler = RefreshScheduler()
    private var observation: AnyCancellable?
    private var appearanceObservation: NSKeyValueObservation?
    private var displayedArtwork: StatusItemArtwork?
    private var displayedAppearance: NSAppearance.Name?
    private var countdownUpdateAt: Date?

    init(codexStore: UsageStore, grokStore: UsageStore) {
        self.codexStore = codexStore
        self.grokStore = grokStore
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        if let button = item.button {
            // Use the button's native image so AppKit can reuse the status item snapshot.
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleNone
            button.target = self
            button.action = #selector(togglePopover)
            appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, let button = self.item.button, let artwork = self.displayedArtwork else { return }
                    self.updateArtwork(artwork, on: button)
                }
            }
        }
        let content = NSHostingController(rootView: UsageMenuView(codexStore: codexStore, grokStore: grokStore))
        content.sizingOptions = [.preferredContentSize]
        popover.contentViewController = content
        popover.behavior = .transient
        // Resize immediately below the status-item anchor; do not recenter the
        // SwiftUI content through an animated intermediate window height.
        popover.animates = false
        let updates = codexStore.$state.combineLatest(grokStore.$state)
        let labels = updates.map { pair -> MenuBarState in
            let (codex, grok) = pair
            return MenuBarState(codex: codex.statusItem,
                                grok: grok.statusItem(label: grok.language.text(.grokStatusItemLabel)),
                                label: codex.language.text(.combinedStatusItemLabel))
        }
        observation = labels.removeDuplicates().sink { [weak self] state in
            self?.updateButton(codex: state.codex, grok: state.grok, label: state.label)
        }
    }

    private struct MenuBarState: Equatable {
        let codex: StatusItemState
        let grok: StatusItemState
        let label: String
    }

    private func updateButton(codex: StatusItemState, grok: StatusItemState, label: String) {
        guard let button = item.button else { return }
        updateArtwork(StatusItemArtwork(codex: .init(codex), grok: .init(grok)), on: button)
        let tooltip = "\(codex.tooltip)\n\n\(grok.tooltip)"
        let value = "\(codex.accessibilityLabel) \(codex.accessibilityValue)\n\(grok.accessibilityLabel) \(grok.accessibilityValue)"
        if button.toolTip != tooltip { button.toolTip = tooltip }
        if button.accessibilityLabel() != label { button.setAccessibilityLabel(label) }
        if button.accessibilityValue() as? String != value { button.setAccessibilityValue(value) }
        let next = [codex.countdownUpdateAt, grok.countdownUpdateAt].compactMap { $0 }.min()
        guard countdownUpdateAt != next else { return }
        countdownUpdateAt = next
        if let next {
            countdownScheduler.schedule(after: max(0.1, next.timeIntervalSinceNow)) { [weak self] in
                self?.codexStore.updateDisplayTime()
                self?.grokStore.updateDisplayTime()
            }
        } else {
            countdownScheduler.cancel()
        }
    }

    private func updateArtwork(_ artwork: StatusItemArtwork, on button: NSStatusBarButton) {
        let appearance = button.effectiveAppearance
        let colorAppearance = artwork.isTemplate ? nil : appearance.name
        guard displayedArtwork != artwork || displayedAppearance != colorAppearance,
              let image = artwork.render(appearance: appearance) else { return }
        displayedArtwork = artwork
        displayedAppearance = colorAppearance
        button.image = image
    }

    @objc private func togglePopover() {
        if popover.isShown { popover.performClose(nil) }
        else { showPopover() }
    }

    func showPopover() {
        guard let button = item.button, !popover.isShown else { return }
        codexStore.prepareForDisplay()
        grokStore.prepareForDisplay()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
}
