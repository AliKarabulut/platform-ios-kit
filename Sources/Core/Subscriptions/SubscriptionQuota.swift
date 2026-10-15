import Foundation

/// One allowance as `GET /v1/subscriptions/me` and every owned-lookup answer carry it.
nonisolated struct SubscriptionQuota: Codable, Equatable, Sendable {
    let used: Int
    let limit: Int?
    let remaining: Int?

    var isSpent: Bool { remaining == 0 }
}
