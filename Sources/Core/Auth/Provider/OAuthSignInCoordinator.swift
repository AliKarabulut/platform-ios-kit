import Foundation

nonisolated enum ProviderCredential: Equatable, Sendable {
    case apple(identityToken: String, fullName: String?)
    case google(idToken: String)
}

nonisolated enum ProviderSignInError: Error, Equatable, Sendable {
    case cancelled
    case tokenMissing
    case mismatchedDeviceID
    case unavailable
}

nonisolated enum GuestLinkOutcome: Equatable, Sendable {
    case upgraded(guestUserID: String)
    case merged(
        guestUserID: String,
        subscriptionMoved: Bool,
        duplicateSubscription: Bool
    )
}

nonisolated struct OAuthSignInResult: Equatable, Sendable {
    let session: PersistedAuthSession
    let link: GuestLinkOutcome?
}

actor OAuthSignInCoordinator {
    private let apiClient: APIClient
    private let sessionPersistence: AuthSessionPersistence
    private let installIDPersistence: InstallIDPersistence
    private let appVersion: String
    private let buildNumber: String?

    init(
        apiClient: APIClient,
        sessionPersistence: AuthSessionPersistence,
        installIDPersistence: InstallIDPersistence,
        appVersion: String,
        buildNumber: String?
    ) {
        self.apiClient = apiClient
        self.sessionPersistence = sessionPersistence
        self.installIDPersistence = installIDPersistence
        self.appVersion = appVersion
        self.buildNumber = buildNumber
    }

    func signIn(with credential: ProviderCredential) async throws -> OAuthSignInResult {
        let installID = try await installIDPersistence.loadOrCreate().id
        let metadata = await DeviceMetadata.current(
            installID: installID,
            appVersion: appVersion,
            buildNumber: buildNumber
        )
        let response: OAuthSessionResponse

        switch credential {
        case let .apple(identityToken, fullName):
            let token = identityToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { throw ProviderSignInError.tokenMissing }
            response = try await apiClient.send(
                APIRequest(
                    endpoint: APIEndpoint<OAuthSessionResponse>(
                        .post,
                        path: "/auth/oauth/apple"
                    ),
                    body: AppleOAuthBody(
                        identityToken: token,
                        fullName: fullName?.nilIfBlank,
                        device: metadata.device,
                        vendorID: metadata.vendorID
                    ),
                    authorization: .optionalBearer,
                    automaticallyAddsIdempotencyKey: false
                )
            )
        case let .google(idToken):
            let token = idToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { throw ProviderSignInError.tokenMissing }
            response = try await apiClient.send(
                APIRequest(
                    endpoint: APIEndpoint<OAuthSessionResponse>(
                        .post,
                        path: "/auth/oauth/google"
                    ),
                    body: GoogleOAuthBody(
                        idToken: token,
                        device: metadata.device,
                        vendorID: metadata.vendorID
                    ),
                    authorization: .optionalBearer,
                    automaticallyAddsIdempotencyKey: false
                )
            )
        }

        let session = response.persistedSession(deviceID: installID.rawValue)
        guard session.deviceId == installID.rawValue else {
            throw ProviderSignInError.mismatchedDeviceID
        }
        try Task.checkCancellation()
        try await sessionPersistence.save(session)
        return OAuthSignInResult(session: session, link: response.link?.outcome)
    }

}

private nonisolated struct AppleOAuthBody: Encodable, Sendable {
    let identityToken: String
    let fullName: String?
    let device: DeviceRegistration
    let vendorID: String?
}

private nonisolated struct GoogleOAuthBody: Encodable, Sendable {
    let idToken: String
    let device: DeviceRegistration
    let vendorID: String?
}

private nonisolated struct OAuthSessionResponse: Decodable, Sendable {
    let accessToken: String
    let accessTokenExpiresAt: String?
    let refreshToken: String
    let refreshTokenExpiresAt: String?
    let user: GuestUserResponse
    let standing: PersistedAccountStanding?
    let link: GuestLinkResponse?

    func persistedSession(deviceID: String) -> PersistedAuthSession {
        PersistedAuthSession(
            accessToken: accessToken,
            accessTokenExpiresAt: accessTokenExpiresAt,
            refreshToken: refreshToken,
            refreshTokenExpiresAt: refreshTokenExpiresAt,
            deviceId: deviceID,
            user: user.persistedUser,
            standing: standing
        )
    }
}

private nonisolated enum GuestLinkResponse: Decodable, Sendable {
    case upgraded(guestUserID: String)
    case merged(
        guestUserID: String,
        subscriptionMoved: Bool,
        duplicateSubscription: Bool
    )

    private enum CodingKeys: String, CodingKey {
        case outcome
        case guestUserId
        case subscriptionMoved
        case duplicateSubscription
    }

    private enum Outcome: String, Decodable {
        case upgraded
        case merged
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Outcome.self, forKey: .outcome) {
        case .upgraded:
            self = .upgraded(
                guestUserID: try container.decode(String.self, forKey: .guestUserId)
            )
        case .merged:
            self = .merged(
                guestUserID: try container.decode(String.self, forKey: .guestUserId),
                subscriptionMoved: try container.decode(
                    Bool.self,
                    forKey: .subscriptionMoved
                ),
                duplicateSubscription: try container.decode(
                    Bool.self,
                    forKey: .duplicateSubscription
                )
            )
        }
    }

    var outcome: GuestLinkOutcome {
        switch self {
        case let .upgraded(guestUserID):
            .upgraded(guestUserID: guestUserID)
        case let .merged(guestUserID, subscriptionMoved, duplicateSubscription):
            .merged(
                guestUserID: guestUserID,
                subscriptionMoved: subscriptionMoved,
                duplicateSubscription: duplicateSubscription
            )
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
