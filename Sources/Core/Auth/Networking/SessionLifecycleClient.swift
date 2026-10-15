import Foundation

nonisolated protocol SessionLifecycleClientProtocol: Sendable {
    func logout() async throws
    func deleteAccount(with credential: ProviderCredential) async throws -> AccountDeletionScheduled
    func deleteGuestAccount() async throws -> GuestAccountDeletion
}

nonisolated struct AccountDeletionScheduled: Decodable, Equatable, Sendable {
    let deletionScheduled: Bool
    let scheduledFor: String
}

nonisolated struct GuestAccountDeletion: Decodable, Equatable, Sendable {
    let deleted: Bool
    let subscriptionActive: Bool
}

nonisolated final class SessionLifecycleClient: SessionLifecycleClientProtocol, Sendable {
    private let apiClient: APIClient

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func logout() async throws {
        let _: NoContent = try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.post, path: "/auth/logout"),
            body: EmptyBody()
        ))
    }

    func deleteAccount(with credential: ProviderCredential) async throws -> AccountDeletionScheduled {
        let body: DeleteAccountBody
        switch credential {
        case let .apple(identityToken, _):
            body = DeleteAccountBody(
                oauthReauth: OAuthReauth(provider: "apple", identityToken: identityToken, idToken: nil)
            )
        case let .google(idToken):
            body = DeleteAccountBody(
                oauthReauth: OAuthReauth(provider: "google", identityToken: nil, idToken: idToken)
            )
        }
        return try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.delete, path: "/auth/me"),
            body: body
        ))
    }

    func deleteGuestAccount() async throws -> GuestAccountDeletion {
        try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.delete, path: "/auth/me"),
            body: EmptyBody()
        ))
    }
}

nonisolated private struct EmptyBody: Encodable, Sendable {}
nonisolated private struct DeleteAccountBody: Encodable, Sendable { let oauthReauth: OAuthReauth }
nonisolated private struct OAuthReauth: Encodable, Sendable {
    let provider: String
    let identityToken: String?
    let idToken: String?
}
