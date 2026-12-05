import Foundation

enum QuotaError: LocalizedError, Equatable, Sendable {
    case unavailable, disconnected, timedOut, account, malformed
    case grokCLINotFound, grokQueryFailed, grokUnavailableQuota

    var errorDescription: String? { message(in: .chinese) }

    func message(in language: AppLanguage) -> String {
        switch self {
        case .unavailable: language.text(.errorUnavailable)
        case .disconnected: language.text(.errorDisconnected)
        case .timedOut: language.text(.errorTimedOut)
        case .account: language.text(.errorAccount)
        case .malformed: language.text(.errorMalformed)
        case .grokCLINotFound: language.text(.grokCLINotFound)
        case .grokQueryFailed: language.text(.grokQueryFailed)
        case .grokUnavailableQuota: language.text(.grokQuotaUnavailable)
        }
    }
}
