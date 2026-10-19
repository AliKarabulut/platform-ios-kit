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


/// The account's name as the server holds it (`users.full_name`): the one name every surface
/// shows — the greeting, the panel and every online game seat. There is no separate display or
/// in-game name; a profile screen reads and writes this one (`GET` / `PATCH /v1/auth/me`).
nonisolated protocol AccountNameClientProtocol: Sendable {
    func currentName() async throws -> AccountName
    /// Sets the name, or clears it with `nil`. The server trims it and collapses inner spaces;
    /// the answer is what it stored.
    func setName(_ name: String?) async throws -> AccountName
}

nonisolated struct AccountName: Equatable, Sendable {
    /// `full_name`; nil when the account has none.
    let fullName: String?
    let username: String?

    /// What the session stores as the user's name (`PersistedAuthUser.name`).
    var sessionName: String { fullName ?? username ?? "" }

    /// The longest name the server stores: 40 characters, counted as Unicode code points the way
    /// its JSON Schema `maxLength` counts them (a flag or a family emoji is several).
    static let maxLength = 40

    /// `text` cut to whole characters that fit `maxLength` code points, so a name field never
    /// holds one the server would refuse for its length (nor splits a character in two).
    static func limited(_ text: String) -> String {
        var scalars = 0
        var kept = ""
        for character in text {
            scalars += character.unicodeScalars.count
            guard scalars <= maxLength else { break }
            kept.append(character)
        }
        return kept
    }
}

nonisolated final class AccountNameClient: AccountNameClientProtocol, Sendable {
    private let apiClient: APIClient

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func currentName() async throws -> AccountName {
        let user: AccountNameResponse = try await apiClient.send(APIRequest(
            endpoint: APIEndpoint(.get, path: "/auth/me")
        ))
        return user.accountName
    }

    func setName(_ name: String?) async throws -> AccountName {
        let user: AccountNameResponse = try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.patch, path: "/auth/me"),
            body: AccountNameBody(fullName: name)
        ))
        return user.accountName
    }
}

nonisolated private struct AccountNameResponse: Decodable, Sendable {
    let fullName: String?
    let username: String?

    var accountName: AccountName { AccountName(fullName: fullName, username: username) }
}

nonisolated private struct AccountNameBody: Encodable, Sendable {
    let fullName: String?

    enum CodingKeys: String, CodingKey { case fullName }

    /// `null` clears the name, so the key is always sent.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(fullName, forKey: .fullName)
    }
}
