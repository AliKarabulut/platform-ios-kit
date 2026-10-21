import Combine
import Foundation

nonisolated struct AvatarCatalogueItem: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let imageUrl: URL
}

nonisolated struct AvatarCataloguePage: Decodable, Sendable {
    nonisolated struct Pagination: Decodable, Sendable {
        let nextCursor: String?
        let hasMore: Bool
    }
    let items: [AvatarCatalogueItem]
    let pagination: Pagination
}

/// Catalogue ids are the only accepted selection input. The server resolves the account URL.
nonisolated struct AvatarClient: Sendable {
    let apiClient: APIClient

    func list(query: String, cursor: String? = nil) async throws -> AvatarCataloguePage {
        var parameters = [APIQueryItem("q", String(query.prefix(200))), APIQueryItem("limit", "40")]
        if let cursor { parameters.append(APIQueryItem("cursor", cursor)) }
        return try await apiClient.send(APIRequest(endpoint: APIEndpoint(path: "/avatars", query: parameters)))
    }

    func select(id: String) async throws -> URL {
        let response: Selection = try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.put, path: "/avatars/me"), body: SelectionBody(avatarId: id)
        ))
        return response.avatarUrl
    }

    func currentURL() async throws -> URL? {
        let response: Current = try await apiClient.send(APIRequest(endpoint: APIEndpoint(path: "/auth/me")))
        return response.avatarUrl
    }

    private nonisolated struct SelectionBody: Encodable, Sendable { let avatarId: String }
    private nonisolated struct Selection: Decodable, Sendable { let avatarUrl: URL }
    private nonisolated struct Current: Decodable, Sendable { let avatarUrl: URL? }
}

@MainActor
final class AvatarCatalogueStore: ObservableObject {
    @Published private(set) var items: [AvatarCatalogueItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var failed = false
    @Published private(set) var hasMore = false
    private var cursor: String?
    private var query = ""
    private var generation = 0

    func search(_ query: String, client: AvatarClient?) async {
        generation += 1
        let generation = generation
        self.query = query
        cursor = nil
        items = []
        failed = false
        hasMore = false
        guard let client else { failed = true; isLoading = false; return }
        isLoading = true
        defer { if generation == self.generation { isLoading = false } }
        do {
            let response = try await client.list(query: query)
            guard generation == self.generation, !Task.isCancelled else { return }
            items = response.items
            cursor = response.pagination.nextCursor
            hasMore = response.pagination.hasMore
        } catch {
            guard generation == self.generation, !Task.isCancelled else { return }
            failed = true
        }
    }

    func loadMore(client: AvatarClient?) async {
        guard let client, hasMore, !isLoading else { return }
        let generation = generation
        isLoading = true
        defer { if generation == self.generation { isLoading = false } }
        do {
            let response = try await client.list(query: query, cursor: cursor)
            guard generation == self.generation, !Task.isCancelled else { return }
            items += response.items.filter { next in !items.contains { $0.id == next.id } }
            cursor = response.pagination.nextCursor
            hasMore = response.pagination.hasMore
            failed = false
        } catch {
            guard generation == self.generation, !Task.isCancelled else { return }
            failed = true
        }
    }
}

extension PersistedAuthUser {
    nonisolated func replacingAvatarURL(_ url: String?) -> PersistedAuthUser {
        PersistedAuthUser(id: id, kind: kind, registeredAt: registeredAt, name: name, username: username,
            email: email, avatarUrl: url, providers: providers, locale: locale, timezone: timezone,
            onboardingCompleted: onboardingCompleted, onboardingCompletedAt: onboardingCompletedAt, preferences: preferences)
    }
}
