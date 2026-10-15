import Foundation

nonisolated protocol SubscriptionClientProtocol: Sendable {
    func details(forceRefresh: Bool) async throws -> SubscriptionDetails
    func offer(forceRefresh: Bool) async throws -> SubscriptionOffer
    func status(forceRefresh: Bool) async throws -> SubscriptionEntitlementStatus
}

extension SubscriptionClientProtocol {
    func status(forceRefresh: Bool) async throws -> SubscriptionEntitlementStatus {
        let value = try await details(forceRefresh: forceRefresh)
        return SubscriptionEntitlementStatus(
            entitlement: value.entitlement,
            status: value.status,
            productID: value.productID,
            expiresAt: value.expiresAt,
            willRenew: value.willRenew
        )
    }
}

nonisolated final class SubscriptionClient: Sendable {
    private let apiClient: APIClient

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func details() async throws -> SubscriptionDetails {
        try await apiClient.send(APIRequest(endpoint: APIEndpoint(path: "/subscriptions/me")))
    }

    func offer() async throws -> SubscriptionOffer {
        try await apiClient.send(APIRequest(endpoint: APIEndpoint(path: "/subscriptions/offer")))
    }

    func status() async throws -> SubscriptionEntitlementStatus {
        try await apiClient.send(APIRequest(endpoint: APIEndpoint(path: "/subscriptions/status")))
    }
}

nonisolated enum SubscriptionQueryKeys {
    static let all: QueryKey = ["subscriptions"]
    static let details: QueryKey = ["subscriptions", "me"]
    static let offer: QueryKey = ["subscriptions", "offer"]
    static let status: QueryKey = ["subscriptions", "status"]
}

nonisolated final class SubscriptionQueryClient: SubscriptionClientProtocol, Sendable {
    private let service: SubscriptionClient
    private let queryClient: QueryClient

    init(service: SubscriptionClient, queryClient: QueryClient) {
        self.service = service
        self.queryClient = queryClient
    }

    func details(forceRefresh: Bool = false) async throws -> SubscriptionDetails {
        let service = self.service
        return try await queryClient.fetch(
            Query(
                key: SubscriptionQueryKeys.details,
                policy: QueryPolicy(staleTime: 60)
            ) { try await service.details() },
            force: forceRefresh
        )
    }

    func offer(forceRefresh: Bool = false) async throws -> SubscriptionOffer {
        let service = self.service
        return try await queryClient.fetch(
            Query(
                key: SubscriptionQueryKeys.offer,
                policy: QueryPolicy(staleTime: 10 * 60)
            ) { try await service.offer() },
            force: forceRefresh
        )
    }


    func status(forceRefresh: Bool = false) async throws -> SubscriptionEntitlementStatus {
        let service = self.service
        return try await queryClient.fetch(
            Query(key: SubscriptionQueryKeys.status) { try await service.status() },
            force: forceRefresh
        )
    }
}
