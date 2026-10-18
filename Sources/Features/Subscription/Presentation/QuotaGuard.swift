import Foundation

/// `data.kind` of a 402 `QUOTA_EXCEEDED`, and a key of `GET /subscriptions/me → quotas`
/// (`QUOTA_KINDS` in `platform-backend/src/modules/subscriptions/domain/plan-limits.ts`).
nonisolated enum QuotaKind: String, CaseIterable, Sendable {
    case translation
    case narration
    case dictionary
    case decks
    case studyLearn = "study_learn"
    case studyTest = "study_test"
    case studyUnscramble = "study_unscramble"
    case studyHangman = "study_hangman"
    case games
}

/// Maps the backend's refusals and quota kinds to the paywall source that explains them.
nonisolated enum QuotaGate {
    static let quotaExceededCode = "QUOTA_EXCEEDED"
    static let contentPlusRequiredCode = "CONTENT_PLUS_REQUIRED"
    static let translationPlusRequiredCode = "TRANSLATION_PLUS_REQUIRED"
    static let narrationPlusRequiredCode = "NARRATION_PLUS_REQUIRED"

    /// The counter a study mode starts against (`STUDY_USAGE_KINDS`); nil for an unlimited mode
    /// (match, swipe).
    static func studyKind(mode: String) -> QuotaKind? {
        switch mode {
        case "learn": .studyLearn
        case "test": .studyTest
        case "unscramble": .studyUnscramble
        case "hangman": .studyHangman
        default: nil
        }
    }

    static func paywallSource(for kind: QuotaKind) -> PaywallSource {
        switch kind {
        case .translation: .quotaTranslation
        case .narration: .narration
        case .dictionary: .quotaDictionary
        case .decks: .quotaDecks
        case .studyLearn, .studyTest, .studyUnscramble, .studyHangman: .quotaStudy
        case .games: .quotaGames
        }
    }

    static func exceededKind(_ error: Error) -> QuotaKind? {
        guard let backend = error as? BackendAPIError, backend.code == quotaExceededCode,
              case let .string(kind)? = backend.data["kind"]
        else { return nil }
        return QuotaKind(rawValue: kind)
    }

    static func isContentPlusRequired(_ error: Error) -> Bool {
        (error as? BackendAPIError)?.code == contentPlusRequiredCode
    }

    static func paywallSource(for error: Error) -> PaywallSource? {
        guard let backend = error as? BackendAPIError else { return nil }
        switch backend.code {
        case quotaExceededCode: return exceededKind(error).map(paywallSource(for:))
        case contentPlusRequiredCode: return .lockedContent
        case translationPlusRequiredCode: return .fullTranslation
        case narrationPlusRequiredCode: return .readAloud
        default: return nil
        }
    }
}

extension SubscriptionQuotas {
    subscript(kind: QuotaKind) -> SubscriptionQuota? {
        switch kind {
        case .translation: translation
        case .narration: narration
        case .dictionary: dictionary
        case .decks: decks
        case .studyLearn: studyLearn
        case .studyTest: studyTest
        case .studyUnscramble: studyUnscramble
        case .studyHangman: studyHangman
        case .games: games
        }
    }
}

/// The Free-plan gate every feature asks: `allow(kind)` before an action (from the cached
/// `GET /subscriptions/me` quotas) and `handleError(error)` after a refusal; both open the paywall
/// with the matching source. The app sets `subscriptionStore` and `activity` once at launch.
@MainActor
final class QuotaGuard {
    static let shared = QuotaGuard()

    weak var subscriptionStore: SubscriptionStore?
    var activity: ActivityReporter = .disabled
    private let presentPaywall: @MainActor (PaywallSource) -> Void

    init(
        subscriptionStore: SubscriptionStore? = nil,
        presentPaywall: @escaping @MainActor (PaywallSource) -> Void = { PaywallPresenter.present(source: $0) }
    ) {
        self.subscriptionStore = subscriptionStore
        self.presentPaywall = presentPaywall
    }

    var isPlus: Bool { subscriptionStore?.isPlus == true }

    func quota(_ kind: QuotaKind) -> SubscriptionQuota? {
        subscriptionStore?.details?.quotas[kind]
    }

    /// False, with the paywall opened, when the cached quota says `kind` is spent. Unknown quotas
    /// (not loaded yet, nil kind) allow: the server still refuses with a 402.
    @discardableResult
    func allow(_ kind: QuotaKind?) -> Bool {
        // Quotas read before a purchase stay spent until the backend hears of it; Plus has none.
        guard let kind, !isPlus, quota(kind)?.isSpent == true else { return true }
        reportExceeded(kind, via: "precheck")
        presentPaywall(QuotaGate.paywallSource(for: kind))
        return false
    }

    /// True when `error` was a 402 `QUOTA_EXCEEDED`: the quotas are refreshed and the paywall
    /// opened. The caller then shows nothing else for the error.
    @discardableResult
    func handleError(_ error: Error) -> Bool {
        guard let kind = QuotaGate.exceededKind(error) else { return false }
        reportExceeded(kind, via: "server")
        refreshQuotas()
        presentPaywall(QuotaGate.paywallSource(for: kind))
        return true
    }

    /// Like `handleError`, and also the Plus-only refusals (`CONTENT_PLUS_REQUIRED`,
    /// `TRANSLATION_PLUS_REQUIRED`, `NARRATION_PLUS_REQUIRED`).
    @discardableResult
    func handlePlusRefusal(_ error: Error) -> Bool {
        guard let source = QuotaGate.paywallSource(for: error) else { return false }
        if let kind = QuotaGate.exceededKind(error) {
            reportExceeded(kind, via: "server")
            refreshQuotas()
        }
        presentPaywall(source)
        return true
    }

    /// Re-reads `GET /subscriptions/me` after an action that used or freed a unit.
    func refreshQuotas() {
        guard let subscriptionStore else { return }
        Task { await subscriptionStore.refresh() }
    }

    private func reportExceeded(_ kind: QuotaKind, via: String) {
        activity(.quotaExceeded, ["kind": .string(kind.rawValue), "via": .string(via)])
    }
}
