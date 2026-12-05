import SwiftUI
import AppKit

struct DemoProgressStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.08))
                Capsule().fill(Color.green)
                    .frame(width: geometry.size.width * (configuration.fractionCompleted ?? 0))
            }
        }.frame(height: 5)
    }
}

// Offline documentation fixture. No account, Codex process, network, or preferences are read.
@main @MainActor
struct DemoImage {
    private static func quotaCard(_ title: String, snapshot: QuotaSnapshot, now: Date,
                                  showsResetCards: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer()
                if showsResetCards {
                    Text("EN").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                }
                Circle().fill(.green).frame(width: 5, height: 5)
                Text("DEMO").font(.caption2).foregroundStyle(.secondary)
            }
            QuotaSummaryView(main: snapshot.main, now: now, language: .chinese)
            if showsResetCards {
                ResetCardsView(count: snapshot.resetCardCount, cards: snapshot.resetCards,
                               now: now, language: .chinese)
            }
            Text("更新于 00:00:00").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(10)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
    }

    static func main() throws {
        _ = NSApplication.shared
        let fixedNow = Date(timeIntervalSince1970: 1893456000) // 2030-01-01 00:00 UTC
        let data = Data(#"{"rateLimits":{"planType":"demo","primary":{"usedPercent":28,"windowDurationMins":10080,"resetsAt":1893715200}},"rateLimitResetCredits":{"availableCount":2,"credits":[{"status":"available","expiresAt":1896048000},{"status":"available","expiresAt":1898467200}]}}"#.utf8)
        let codex = try JSONDecoder().decode(QuotaSnapshot.self, from: data)
        let grok = try GrokUsageResponse(status: "ok", plan: "demo", period: "weekly", usedPercent: 5,
                                        resetsAt: "2030-01-06T04:00:00Z").snapshot()
        let artwork = StatusItemArtwork(
            codex: .init(UsageState(snapshot: codex, updatedAt: fixedNow, now: fixedNow).statusItem),
            grok: .init(UsageState(snapshot: grok, updatedAt: fixedNow, now: fixedNow).statusItem)
        )
        guard let appearance = NSAppearance(named: .aqua), let menuImage = artwork.render(appearance: appearance) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let content = VStack(alignment: .leading, spacing: 12) {
            Label("演示数据 · SAMPLE DATA", systemImage: "photo.badge.checkmark")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.blue)
            HStack(spacing: 4) {
                Text("菜单栏").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Image(nsImage: menuImage).renderingMode(.original)
            }
            Divider()
            quotaCard("Codex 用量", snapshot: codex, now: fixedNow, showsResetCards: true)
            quotaCard("Grok Build", snapshot: grok, now: fixedNow)
            HStack {
                Label("刷新", systemImage: "arrow.clockwise")
                Spacer()
                Text("退出应用")
            }.font(.caption2)
            Text("所有数值与日期均为虚构示例")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .padding(16).frame(width: 308)
        .background(Color(red: 0.94, green: 0.96, blue: 0.99))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .padding(12).background(Color(red: 0.85, green: 0.89, blue: 0.96))
        .environment(\.colorScheme, .light)
        .progressViewStyle(DemoProgressStyle())
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        guard let cg = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        let bitmap = NSBitmapImageRep(cgImage: cg)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        print("Wrote offline demo image: \(cg.width) × \(cg.height)")
    }
}
