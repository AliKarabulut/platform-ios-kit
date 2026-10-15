import Foundation

nonisolated protocol AccountStandingClientProtocol: Sendable {
    func standing() async throws -> PersistedAccountStanding?
    func acknowledgeWarning(sanctionID: String) async throws -> PersistedAccountStanding?
    func contactSupport(sanctionID: String, message: String) async throws
    func contactSupportPublicly(sanctionID: String, email: String, message: String) async throws
}

nonisolated extension AccountStandingClientProtocol {
    func acknowledgeWarning(sanctionID: String) async throws -> PersistedAccountStanding? {
        throw AccountLifecycleError.unavailable
    }

    func contactSupport(sanctionID: String, message: String) async throws {
        throw AccountLifecycleError.unavailable
    }

    func contactSupportPublicly(sanctionID: String, email: String, message: String) async throws {
        throw AccountLifecycleError.unavailable
    }
}

nonisolated final class AccountStandingClient: AccountStandingClientProtocol, Sendable {
    static let supportTopic = "account_standing"

    private struct StandingResponse: Decodable, Sendable {
        let standing: PersistedAccountStanding?
    }

    private struct TicketBody: Encodable, Sendable {
        struct Diagnostics: Encodable, Sendable { let surface: String }
        let topic = AccountStandingClient.supportTopic
        let sanctionId: String
        let message: String
        let appVersion: String
        let platform = "ios"
        let diagnostics = Diagnostics(surface: "account-standing")
    }

    private struct PublicBody: Encodable, Sendable {
        let email: String
        let topic = AccountStandingClient.supportTopic
        let sanctionId: String
        let message: String
    }

    /// Decodes any `data`, `null` included: the public form answers `202` with `data: null`.
    private struct Ignored: Decodable, Sendable {
        init(from decoder: Decoder) throws {}
    }

    private let apiClient: APIClient
    private let appVersion: String

    init(apiClient: APIClient, appVersion: String) {
        self.apiClient = apiClient
        self.appVersion = appVersion
    }

    func standing() async throws -> PersistedAccountStanding? {
        let response: StandingResponse = try await apiClient.send(APIRequest(
            endpoint: APIEndpoint(path: "/users/me/standing")
        ))
        return response.standing
    }

    func acknowledgeWarning(sanctionID: String) async throws -> PersistedAccountStanding? {
        let id = sanctionID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sanctionID
        let response: StandingResponse = try await apiClient.send(APIRequest(
            endpoint: APIEndpoint(.post, path: "/users/me/warnings/\(id)/acknowledge")
        ))
        return response.standing
    }

    func contactSupport(sanctionID: String, message: String) async throws {
        let _: Ignored = try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.post, path: "/support/tickets"),
            body: TicketBody(
                sanctionId: sanctionID,
                message: message.normalizedWrittenText,
                appVersion: appVersion
            )
        ))
    }

    func contactSupportPublicly(sanctionID: String, email: String, message: String) async throws {
        let _: Ignored = try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.post, path: "/public/support-requests"),
            body: PublicBody(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                sanctionId: sanctionID,
                message: message.normalizedWrittenText
            ),
            authorization: .none
        ))
    }
}
