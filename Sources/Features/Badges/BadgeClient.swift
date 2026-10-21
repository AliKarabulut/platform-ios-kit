import Foundation

/// One server-owned badge and the member's state in this app. Clients never infer an award.
nonisolated struct BadgeItem: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let key: String
    let title: String
    let description: String
    let metric: String
    let threshold: Int
    let value: Int
    let earnedAt: String?
    let isEquipped: Bool

    var isEarned: Bool { earnedAt != nil }
}

nonisolated struct BadgeCatalogue: Decodable, Sendable {
    let items: [BadgeItem]
    let equippedBadgeId: String?
}

nonisolated struct BadgeClient: Sendable {
    let apiClient: APIClient

    func current() async throws -> BadgeCatalogue {
        try await apiClient.send(APIRequest(endpoint: APIEndpoint(path: "/badges")))
    }

    /// Explicit reconciliation repairs missed event hints and applies newly added definitions.
    func refresh() async throws -> BadgeCatalogue {
        try await apiClient.send(APIRequest(
            endpoint: APIEndpoint(.post, path: "/badges/refresh"),
            body: EmptyBadgeBody()
        ))
    }

    func equip(_ id: String?) async throws -> BadgeCatalogue {
        try await apiClient.send(APIRequest(
            endpoint: APIEndpoint(.put, path: "/badges/equipped"),
            body: EquipBadgeBody(badgeId: id)
        ))
    }
}

private nonisolated struct EmptyBadgeBody: Encodable, Sendable {}
private nonisolated struct EquipBadgeBody: Encodable, Sendable {
    let badgeId: String?
    private enum CodingKeys: String, CodingKey { case badgeId }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let badgeId { try container.encode(badgeId, forKey: .badgeId) }
        else { try container.encodeNil(forKey: .badgeId) }
    }
}
