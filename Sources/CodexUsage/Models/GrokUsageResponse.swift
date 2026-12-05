import Foundation

/// Account-level fields from the official Grok CLI's `usage --json` response.
struct GrokUsageResponse: Decodable {
    let status: String
    let plan: String?
    let period: String?
    let usedPercent: Double?
    let resetsAt: String?

    func snapshot() throws -> QuotaSnapshot {
        guard status == "ok", let usedPercent, usedPercent.isFinite else {
            throw QuotaError.grokUnavailableQuota
        }
        let reset = resetsAt.flatMap { value in
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: value) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: value)
        }
        let window = QuotaWindow(usedPercent: usedPercent, windowDurationMins: nil,
                                 resetsAt: reset?.timeIntervalSince1970,
                                 periodKind: period.flatMap(QuotaPeriod.init(rawValue:)))
        let bucket = QuotaBucket(limitId: "grok-build", limitName: "Grok Build", primary: window,
                                secondary: nil, planType: plan, rateLimitReachedType: nil,
                                spendControlReached: nil)
        return QuotaSnapshot(main: bucket)
    }
}
