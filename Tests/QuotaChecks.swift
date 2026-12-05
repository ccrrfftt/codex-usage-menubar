import Foundation

@main
struct QuotaChecks {
    static func main() throws {
        var checked = 0
        func decode(_ json: String) throws -> QuotaSnapshot {
            try JSONDecoder().decode(QuotaSnapshot.self, from: Data(json.utf8))
        }
        func check(_ success: @autoclosure () -> Bool, _ name: String) {
            guard success() else { fatalError("FAILED: " + name) }
            checked += 1
            print("PASS: " + name)
        }
        let mapped = try decode(#"{"rateLimits":{"primary":{"usedPercent":99}},"rateLimitsByLimitId":{"codex":{"limitId":"codex","primary":{"usedPercent":18,"windowDurationMins":10080}}}}"#)
        check(mapped.main?.headline?.remaining == 82 && mapped.main?.headline?.period() == "7 天额度", "multi-bucket precedence and actual period")
        let missing = try decode(#"{"rateLimits":{"primary":{"usedPercent":null},"secondary":null}}"#)
        check(missing.main?.headline?.remaining == nil && quotaPercent(missing.main?.headline?.remaining) == "—", "null is unavailable, not full quota")
        let multiple = try decode(#"{"rateLimits":{"primary":{"usedPercent":10,"windowDurationMins":300},"secondary":{"usedPercent":65,"windowDurationMins":10080}}}"#)
        check(multiple.main?.headline?.remaining == 35 && multiple.main?.windows.count == 2, "most restrictive window wins")
        for (used, expected) in [(130.0, 0.0), (-5.0, 100.0), (20.5, 79.5)] {
            check(QuotaWindow(usedPercent: used, windowDurationMins: nil, resetsAt: nil).remaining == expected, "clamped remaining for usage \(used)")
        }
        let expired = QuotaWindow(usedPercent: 88, windowDurationMins: 10080, resetsAt: 100)
        check(expired.remaining == 12 && resetCountdown(expired.resetDate, now: Date(timeIntervalSince1970: 200)) == "等待额度更新", "elapsed reset does not invent a new allowance")
        let noMain = try decode(#"{"rateLimits":{"primary":{"usedPercent":1}},"rateLimitsByLimitId":{"spark":{"limitId":"spark","primary":{"usedPercent":0}}}}"#)
        check(noMain.main == nil, "no substitution of unrelated or legacy quota")
        let cards = try decode(#"{"rateLimitResetCredits":{"availableCount":3,"credits":[{"id":"example"}]}}"#)
        check(cards.resetCardCount == 3, "reset count uses availableCount, not the detail list length")
        let unknownCards = try decode(#"{"rateLimitResetCredits":null}"#)
        check(unknownCards.resetCardCount == nil, "unknown reset count stays unavailable")
        let zeroCards = try decode(#"{"rateLimitResetCredits":{"availableCount":0}}"#)
        check(zeroCards.resetCardCount == 0, "zero reset cards is a known value")
        let datedCards = try decode(#"{"rateLimitResetCredits":{"availableCount":3,"credits":[{"expiresAt":300,"status":"available"},{"expiresAt":100,"status":"available"},{"expiresAt":null,"status":"available"},{"expiresAt":50,"status":"used"}]}}"#)
        check(datedCards.resetCards?.count == 3, "only available or unspecified cards appear")
        check(datedCards.resetCards?.first?.expirationDate == Date(timeIntervalSince1970: 100), "cards sorted by earliest expiry")
        check(datedCards.resetCards?.last?.expirationDate == nil, "unknown expiry remains unknown and sorts last")
        check(unknownCards.resetCards == nil, "unavailable card detail is not an empty fetched list")
        let identifiers = try decode(#"{"rateLimitsByLimitId":{"spark":{"limitId":"codex","primary":{"usedPercent":30}},"codex":{"primary":{"usedPercent":20}},"other":{"primary":{"usedPercent":40}}}}"#)
        check(identifiers.main?.id == "codex" && identifiers.otherBuckets.map(\.id) == ["other", "spark"], "map keys provide stable authoritative bucket IDs")
        let malformedLegacy = try decode(#"{"rateLimits":"obsolete","rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":20}}}}"#)
        check(malformedLegacy.main?.headline?.remaining == 80, "unused legacy data cannot break a valid modern response")
        check(QuotaWindow(usedPercent: .infinity, windowDurationMins: 1e30, resetsAt: nil).period() == "额度周期未提供", "oversized periods cannot trap integer conversion")
        check(resetCountdown(Date(timeIntervalSince1970: 1e30)) == "重置时间未提供", "oversized reset dates cannot trap integer conversion")
        let ac = EnergyState()
        var battery = ac; battery.onBattery = true
        let cadence: (EnergyState) -> TimeInterval? = { EnergyPolicy.refreshInterval(state: $0) }
        check(cadence(ac) == 60, "AC queries every minute in the background")
        check(cadence(battery) == 300, "battery queries every five minutes in the background")
        check(EnergyPolicy.foregroundRefreshInterval(state: ac) == 60 &&
              EnergyPolicy.foregroundRefreshInterval(state: battery) == 60, "opening can refresh after one minute on either power source")
        check(EnergyPolicy.refreshInterval(state: ac, failures: 1) == 120, "AC query failure doubles retry delay")
        check(EnergyPolicy.refreshInterval(state: battery, failures: 1) == 600, "battery query failure doubles retry delay")
        var asleep = ac; asleep.systemSleeping = true
        check(cadence(asleep) == nil, "system sleep stops query scheduling")
        asleep = ac; asleep.displaySleeping = true
        check(cadence(asleep) == nil, "screen sleep stops query scheduling")
        var offline = ac; offline.networkAvailable = false
        check(cadence(offline) == nil, "offline state schedules no queries")
        var inactive = ac; inactive.sessionInactive = true
        check(cadence(inactive) == nil, "inactive user session schedules no queries")
        check(EnergyPolicy.refreshInterval(state: ac, failures: 10) == 1800, "AC failures back off to thirty minutes")
        check(EnergyPolicy.refreshInterval(state: battery, failures: 10) == 1800, "battery failures back off to thirty minutes")
        check(EnergyPolicy.timerTolerance(interval: 300) == 30, "timer coalescing tolerance is applied")
        check(AppLanguage.restored(from: "en") == .english && AppLanguage.restored(from: nil) == .chinese && AppLanguage.restored(from: "invalid") == .chinese, "language preference restores safely with a Chinese default")
        check(AppLanguage.chinese.other.other == .chinese, "one-click language toggle is reversible")
        check(mapped.main?.headline?.period(in: .english) == "7-day limit", "English quota period uses the actual window length")
        check(quotaPercent(79.5, language: .english) == "79.5%" && quotaPercent(nil, language: .english) == "—", "English formatting preserves fractional and missing quota")
        let reference = Date(timeIntervalSince1970: 1000)
        check(resetCountdown(reference.addingTimeInterval(26 * 3600), now: reference, language: .english) == "in 1d 2h", "English reset countdown preserves the duration")
        check(resetCountdown(reference, now: reference, language: .english) == "Waiting for usage update", "English expired-reset state does not invent fresh quota")
        for (seconds, expected) in [(183600.0, "2d3h"), (86400, "1d0h"), (86399, "23h59m"),
                                    (8100, "2h15m"), (3600, "1h0m"), (3599, "0h59m"),
                                    (59, "0h0m"), (0, "—"), (-1, "—")] {
            let result = compactResetCountdown(reference.addingTimeInterval(seconds), now: reference)
            check(result.text == expected, "compact reset countdown formats \(seconds) seconds as \(expected)")
        }
        let dayReset = reference.addingTimeInterval(86400)
        let dayBoundary = compactResetCountdown(dayReset, now: reference).updateAt
        check(dayBoundary.map { compactResetCountdown(dayReset, now: $0).text } == "23h59m",
              "countdown schedules the transition from days to hours and minutes")
        let nearReset = reference.addingTimeInterval(59)
        check(compactResetCountdown(nearReset, now: reference).updateAt == nearReset &&
              compactResetCountdown(nearReset, now: nearReset).updateAt == nil,
              "countdown reaches the reset time and stops scheduling afterward")
        check(compactResetCountdown(nil, now: reference).updateAt == nil &&
              compactResetCountdown(Date(timeIntervalSince1970: 1e30), now: reference).updateAt == nil,
              "unknown or oversized reset dates need no countdown updates")
        let exampleDate = ISO8601DateFormatter().date(from: "2026-09-21T00:23:00Z")!
        check(AppLanguage.english.dateTime(exampleDate, includeYear: true).contains("Sep") && AppLanguage.chinese.dateTime(exampleDate, includeYear: true).contains("年"), "date language follows the app rather than the system locale")
        check(AppLanguage.english.cardCount(1) == "1 card" && AppLanguage.english.cardCount(3) == "3 cards", "English reset-card counts have correct singular and plural")
        let englishError = UsageState(lastError: .timedOut, language: .english)
        check(englishError.errorMessage == "Usage request timed out. Check your connection.", "stored error type can render in English without another request")
        check(englishError.statusItem.accessibilityLabel == "Codex remaining quota" && englishError.energyDescription.contains("every minute"), "menu-bar accessibility and power help follow the language")
        check(QuotaRingState(remaining: 100).fraction == 1 && QuotaRingState(remaining: 0).fraction == 0, "full and exhausted quota map to full and empty rings")
        check(QuotaRingState(remaining: 19.9).isLow && !QuotaRingState(remaining: 20).isLow, "warning starts strictly below twenty percent")
        check(QuotaRingState(remaining: 0).isLow, "empty quota retains the red warning")
        check(QuotaRingState(remaining: nil).fraction == nil && !QuotaRingState(remaining: nil).isLow, "missing quota is unknown rather than empty or full")
        check(QuotaRingState(remaining: .nan) == QuotaRingState(remaining: .infinity) && QuotaRingState(remaining: .nan).fraction == nil, "nonfinite quota has a stable unknown ring state")
        check(QuotaRingState(remaining: -5).fraction == 0 && QuotaRingState(remaining: 120).fraction == 1, "ring drawing is bounded to one turn")
        var ringState = UsageState(snapshot: multiple, updatedAt: .now)
        check(ringState.statusItem.ring.fraction == 0.35 && ringState.statusItem.title == "35%", "ring and percentage share the most restrictive remaining quota")
        let oldRing = ringState.statusItem.ring
        ringState.lastError = .timedOut
        check(ringState.statusItem.ring == oldRing && ringState.statusItem.title.hasSuffix(" ·"), "stale data retains the ring with the existing stale indicator")
        let timed = try decode(#"{"rateLimits":{"primary":{"usedPercent":65,"resetsAt":4600},"secondary":{"usedPercent":80,"resetsAt":3700}}}"#)
        var timedState = UsageState(snapshot: timed, updatedAt: reference, now: reference, language: .english)
        check(timedState.statusItem.title == "20%" && timedState.statusItem.countdown == "0h45m" &&
              timedState.statusItem.accessibilityValue.contains("in 45m"), "both menu-bar rows describe the same quota window")
        timedState.energy.networkAvailable = false
        check(timedState.statusItem.countdownUpdateAt != nil && timedState.statusItem.title.hasSuffix(" ·"),
              "offline countdown still updates from the last available quota")
        timedState.energy.displaySleeping = true
        check(timedState.statusItem.countdownUpdateAt == nil, "countdown updates pause when the display sleeps")
        let currentSchema = try decode(#"""
        {
            "accountId": "demo-account",
            "ordinaryUsageAllowed": true,
            "rateLimitUpsell": {"banner_type": "example"},
            "rateLimits": {"primary": {"usedPercent": 28, "windowDurationMins": 10080, "resetsAt": 1896048000}},
            "rateLimitsByLimitId": {"codex": {
                "primary": {"usedPercent": 28, "windowDurationMins": 10080, "resetsAt": 1896048000},
                "individualLimit": null, "normalModelSlug": "demo-model", "credits": null
            }},
            "rateLimitResetCredits": {"availableCount": 1, "credits": [{
                "id": "demo-card", "resetType": "codexRateLimits", "status": "available",
                "grantedAt": 1890000000, "expiresAt": 1896048000
            }]}
        }
        """#)
        check(currentSchema.main?.headline?.remaining == 72 && currentSchema.resetCardCount == 1 && currentSchema.resetCards?.count == 1, "new optional account fields preserve quota and reset-card decoding")
        let blocked = try decode(#"{"ordinaryUsageAllowed":false,"rateLimits":{"primary":{"usedPercent":20,"resetsAt":100}}}"#)
        let blockedState = UsageState(snapshot: blocked, updatedAt: .now)
        check(blockedState.remaining == 80 && blockedState.restrictionMessage == AppLanguage.chinese.text(.ordinaryUsageUnavailable), "positive remaining quota cannot hide the server's included-usage restriction")
        check(blockedState.statusItem.tooltip.contains(AppLanguage.chinese.text(.ordinaryUsageUnavailable)) && blockedState.statusItem.accessibilityValue.contains(AppLanguage.chinese.text(.ordinaryUsageUnavailable)), "restriction is available in the status-item tooltip and accessibility value")
        let blockedEnglish = UsageState(snapshot: blocked, updatedAt: .now, language: .english)
        check(blockedEnglish.restrictionMessage == AppLanguage.english.text(.ordinaryUsageUnavailable), "server restriction switches language locally")
        let allowed = try decode(#"{"ordinaryUsageAllowed":true,"rateLimits":{"primary":{"usedPercent":20}}}"#)
        check(allowed.ordinaryUsageAllowed == true && UsageState(snapshot: allowed).restrictionMessage == nil, "explicit permission does not create a restriction warning")
        let unknownPermission = try decode(#"{"ordinaryUsageAllowed":null,"rateLimits":{"primary":{"usedPercent":0}}}"#)
        check(unknownPermission.ordinaryUsageAllowed == nil && mapped.ordinaryUsageAllowed == nil && UsageState(snapshot: unknownPermission).restrictionMessage == nil, "null and legacy missing permission stay unknown rather than becoming true")
        let spendingLimit = try decode(#"{"rateLimits":{"spendControlReached":true,"primary":{"usedPercent":10}}}"#)
        check(UsageState(snapshot: spendingLimit).restrictionMessage == AppLanguage.chinese.text(.limitReached), "existing spending-limit warning remains supported")
        let reachedLimit = try decode(#"{"ordinaryUsageAllowed":true,"rateLimits":{"rateLimitReachedType":"rate_limit_reached"}}"#)
        check(UsageState(snapshot: reachedLimit).restrictionMessage == AppLanguage.chinese.text(.limitReached), "bucket limit warning is not erased by an unrelated permission flag")
        let grok = try JSONDecoder().decode(GrokUsageResponse.self,
            from: Data(#"{"status":"ok","plan":"example","period":"weekly","usedPercent":12.5,"resetsAt":"2030-01-08T00:00:00.125Z"}"#.utf8)).snapshot()
        check(grok.main?.headline?.remaining == 87.5 && grok.main?.headline?.period(in: .english) == "Weekly quota",
              "Grok uses the reported plan percentage and period")
        check(grok.main?.headline?.resetsAt == 1_894_060_800.125 && grok.resetCardCount == nil,
              "Grok uses the reported reset timestamp without inheriting Codex reset cards")
        let grokMonthly = try JSONDecoder().decode(GrokUsageResponse.self,
            from: Data(#"{"status":"ok","period":"monthly","usedPercent":100}"#.utf8)).snapshot()
        check(grokMonthly.main?.headline?.remaining == 0 && grokMonthly.main?.headline?.period() == "每月额度"
              && grokMonthly.main?.headline?.resetDate == nil, "Grok distinguishes exhaustion from missing reset time")
        let grokMissing = try JSONDecoder().decode(GrokUsageResponse.self, from: Data(#"{"status":"ok","usedPercent":null}"#.utf8))
        do {
            _ = try grokMissing.snapshot()
            check(false, "Grok rejects missing usage")
        } catch QuotaError.grokUnavailableQuota {
            check(true, "Grok rejects missing usage")
        }
        print("\(checked) checks passed.")
    }
}
