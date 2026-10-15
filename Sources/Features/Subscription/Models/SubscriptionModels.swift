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
    let readings: SubscriptionQuota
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

    private enum CodingKeys: String, CodingKey {
        case entitlement, status, expiresAt, willRenew, quotas, resetsAt
        case productID = "productId"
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
    static let freeOwnReadings = 3
}

nonisolated enum PaywallSource: String, CaseIterable, Sendable {
    case onboarding
    case profile
    case quotaTranslation = "quota_translation"
    case quotaReadings = "quota_readings"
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

nonisolated protocol SubscriptionPurchaseGateway: Sendable {
    var isConfigured: Bool { get }
    func plans() async throws -> [SubscriptionPlan]
    func purchase(plan: SubscriptionPlan) async -> SubscriptionPurchaseOutcome
    func restore() async -> SubscriptionRestoreOutcome
    func presentOfferCode() async -> Bool
    func managementTarget(isPlus: Bool) async -> SubscriptionManagementTarget
    func syncIdentity(userID: String?) async
    func restoreAfterMerge() async
}

extension SubscriptionPurchaseGateway {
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
