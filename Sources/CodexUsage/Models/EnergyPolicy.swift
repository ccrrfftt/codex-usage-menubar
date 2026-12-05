import Foundation

struct EnergyState: Equatable, Sendable {
    var onBattery = false
    var systemSleeping = false
    var displaySleeping = false
    var sessionInactive = false
    var networkAvailable = true

    var allowsDisplayUpdates: Bool { !systemSleeping && !displaySleeping && !sessionInactive }
    var allowsRefresh: Bool { allowsDisplayUpdates && networkAvailable }
}

enum EnergyPolicy {
    static func refreshInterval(state: EnergyState, failures: Int = 0) -> TimeInterval? {
        retryInterval(state: state, base: state.onBattery ? 300 : 60, failures: failures)
    }

    static func foregroundRefreshInterval(state: EnergyState, failures: Int = 0) -> TimeInterval? {
        retryInterval(state: state, base: 60, failures: failures)
    }

    private static func retryInterval(state: EnergyState, base: TimeInterval, failures: Int) -> TimeInterval? {
        guard state.allowsRefresh else { return nil }
        return min(1800, base * pow(2, Double(min(max(failures, 0), 5))))
    }

    static func timerTolerance(interval: TimeInterval) -> TimeInterval {
        min(30, interval * 0.1)
    }
}
