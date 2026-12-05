import SwiftUI
import AppKit

struct UsageMenuView: View {
    @ObservedObject var codexStore: UsageStore
    @ObservedObject var grokStore: UsageStore

    var body: some View {
        let codex = codexStore.state
        let grok = grokStore.state
        let language = codex.language
        VStack(alignment: .leading, spacing: 8) {
            card(title: language.text(.title), state: codex, language: language, showsCodexDetails: true)
            card(title: "Grok Build", state: grok, language: language)
            HStack(spacing: 6) {
                Button {
                    codexStore.refresh()
                    grokStore.refresh()
                } label: {
                    Label(language.text(.refresh), systemImage: "arrow.clockwise")
                }
                .disabled(codex.isRefreshing && grok.isRefreshing)
                Spacer()
                Button(language.text(.quit)) { NSApplication.shared.terminate(nil) }
                    .font(.caption2).buttonStyle(.plain)
                    .keyboardShortcut("q", modifiers: .command)
            }.controlSize(.small)
        }
        .padding(10)
        .frame(width: 288, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .transaction { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
    }

    private func card(title: String, state: UsageState, language: AppLanguage,
                      showsCodexDetails: Bool = false) -> some View {
        let main = state.snapshot?.main
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer()
                if showsCodexDetails {
                    Button(language.toggleTitle, action: codexStore.toggleLanguage)
                        .font(.system(size: 10, weight: .medium))
                        .buttonStyle(.bordered).controlSize(.mini)
                        .help(language.toggleHint)
                        .accessibilityLabel(language.toggleHint)
                }
                Circle().fill(state.stale ? Color.orange : Color.green).frame(width: 5, height: 5)
                    .accessibilityHidden(true)
                let plan = main?.planType?.uppercased() ?? (state.isRefreshing ? language.text(.connecting) : "—")
                Text(plan).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            QuotaSummaryView(main: main, now: state.now, language: language)
            if showsCodexDetails {
                ResetCardsView(count: state.snapshot?.resetCardCount, cards: state.snapshot?.resetCards,
                               now: state.now, language: language)
            }
            if let error = state.errorMessage {
                Text(error).font(.caption2).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let restriction = state.restrictionMessage {
                Text(restriction).font(.caption2).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let others = state.snapshot?.otherBuckets, !others.isEmpty {
                OtherQuotasView(buckets: others, language: language)
            }
            Text(state.updateLabel).font(.caption2).foregroundStyle(.secondary)
                .help(state.energyDescription)
        }
        .padding(10)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
    }
}
