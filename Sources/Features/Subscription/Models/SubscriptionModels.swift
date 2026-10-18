import Foundation

nonisolated enum SubscriptionEntitlement: String, Codable, Sendable {
    case free
    case plus

    var isPlus: Bool { self == .plus }
}

nonisolated enum SubscriptionStatus: String, Codable, Sendable {
    case none
    case active
    case trialing
    case expired
    case cancelled
    case gracePeriod = "grace_period"
    case billingRetry = "billing_retry"
}

nonisolated struct SubscriptionQuotas: Codable, Equatable, Sendable {
    let translation: SubscriptionQuota
    let narration: SubscriptionQuota
    let dictionary: SubscriptionQuota?
    let decks: SubscriptionQuota?
    let studyLearn: SubscriptionQuota?
    let studyTest: SubscriptionQuota?
    let studyUnscramble: SubscriptionQuota?
    let studyHangman: SubscriptionQuota?
    /// Live matches a day (the `games` capability); absent from a backend without it.
    let games: SubscriptionQuota?
}

nonisolated struct SubscriptionDetails: Codable, Equatable, Sendable {
    let entitlement: SubscriptionEntitlement
    let status: SubscriptionStatus
    let productID: String?
    let expiresAt: String?
    let willRenew: Bool
    let quotas: SubscriptionQuotas
    let resetsAt: String
    /// A product change the store has scheduled for `pendingChangeAt` (the period's end); the user
    /// keeps `productID` until then. Nil when nothing is scheduled or from an older backend.
    var pendingProductID: String? = nil
    var pendingChangeAt: String? = nil

    private enum CodingKeys: String, CodingKey {
        case entitlement, status, expiresAt, willRenew, quotas, resetsAt, pendingChangeAt
        case productID = "productId"
        case pendingProductID = "pendingProductId"
    }
}

nonisolated struct SubscriptionOffer: Codable, Equatable, Sendable {
    let appID: String
    let productID: String?
    let titleKey: String
    let trialDays: Int
    let price: Decimal?
    let currency: String?

    private enum CodingKeys: String, CodingKey {
        case titleKey, trialDays, price, currency
        case appID = "appId"
        case productID = "productId"
    }
}

nonisolated struct SubscriptionEntitlementStatus: Codable, Equatable, Sendable {
    let entitlement: SubscriptionEntitlement
    let status: SubscriptionStatus
    let productID: String?
    let expiresAt: String?
    let willRenew: Bool

    private enum CodingKeys: String, CodingKey {
        case entitlement, status, expiresAt, willRenew
        case productID = "productId"
    }
}

nonisolated enum SubscriptionPlanID: String, CaseIterable, Codable, Sendable {
    case yearly
    case monthly
    case weekly
}

nonisolated struct SubscriptionPlan: Equatable, Identifiable, Sendable {
    let id: SubscriptionPlanID
    let productID: String
    let price: String
    let monthlyEquivalent: String?
    let savingsPercent: Int?
    let trialDays: Int

    static func preview(appID: String) -> [SubscriptionPlan] {
        let language = appID.split(separator: "-").last.map(String.init) ?? "en"
        return SubscriptionPlanID.allCases.map { id in
            SubscriptionPlan(
                id: id,
                productID: "\(AppKitHost.storeProductPrefix).\(language).plus.\(id.rawValue)",
                price: "",
                monthlyEquivalent: nil,
                savingsPercent: nil,
                trialDays: 0
            )
        }
    }
}

nonisolated enum SubscriptionConstants {
    static let freeDailyTranslations = 3
    static let freeDailyNarrations = 3
}

nonisolated enum PaywallSource: String, CaseIterable, Sendable {
    case onboarding
    case profile
    case quotaTranslation = "quota_translation"
    case narration
    case readAloud = "read_aloud"
    case fullTranslation = "full_translation"
    case lockedContent = "locked_content"
    case quotaDictionary = "quota_dictionary"
    case quotaDecks = "quota_decks"
    case quotaStudy = "quota_study"
    case quotaGames = "quota_games"
    case deepLink = "deep_link"
}

nonisolated enum SubscriptionPurchaseOutcome: Equatable, Sendable {
    case purchased
    /// The store took the purchase as a change of an active plan that starts later (an App Store
    /// crossgrade to another term or a downgrade); the current plan runs until `effectiveAt`.
    case changeScheduled(effectiveAt: Date?)
    case alreadyOwned
    case cancelled
    case failed
    case unavailable
}

nonisolated enum SubscriptionRestoreOutcome: Equatable, Sendable {
    case restored
    case none
    case failed
    case unavailable
}

nonisolated enum SubscriptionManagementTarget: Equatable, Sendable {
    case customerCenter
    case store(URL)
    case unavailable
}

/// What the store itself says about the reader's Plus, before the backend's webhook catches up.
nonisolated struct StoreEntitlement: Equatable, Sendable {
    let productID: String
    let expiresAt: Date?
    let willRenew: Bool
    let isTrial: Bool
}

nonisolated protocol SubscriptionPurchaseGateway: Sendable {
    var isConfigured: Bool { get }
    func plans() async throws -> [SubscriptionPlan]
    func purchase(plan: SubscriptionPlan) async -> SubscriptionPurchaseOutcome
    /// The store's active Plus entitlement, nil when it reports none (or cannot be asked).
    func storeEntitlement() async -> StoreEntitlement?
    func restore() async -> SubscriptionRestoreOutcome
    func presentOfferCode() async -> Bool
    func managementTarget(isPlus: Bool) async -> SubscriptionManagementTarget
    func syncIdentity(userID: String?) async
    func restoreAfterMerge() async
}

extension SubscriptionPurchaseGateway {
    func storeEntitlement() async -> StoreEntitlement? { nil }
    func syncIdentity(userID: String?) async {}
    func restoreAfterMerge() async {}
}

nonisolated struct UnavailableSubscriptionPurchaseGateway: SubscriptionPurchaseGateway {
    let isConfigured = false
    func plans() async throws -> [SubscriptionPlan] { [] }
    func purchase(plan: SubscriptionPlan) async -> SubscriptionPurchaseOutcome { .unavailable }
    func restore() async -> SubscriptionRestoreOutcome { .unavailable }
    func presentOfferCode() async -> Bool { false }
    func managementTarget(isPlus: Bool) async -> SubscriptionManagementTarget {
        guard let url = URL(string: "https://apps.apple.com/account/subscriptions") else {
            return .unavailable
        }
        return .store(url)
    }
}
