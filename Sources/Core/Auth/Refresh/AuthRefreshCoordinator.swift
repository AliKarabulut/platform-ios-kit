import Foundation

nonisolated protocol AuthRefreshGateway: Sendable {
    func freshAccessToken(after staleAccessToken: String?) async throws -> String?
}

/// Serializes the backend's single-use refresh-token rotation across every API request.
actor AuthRefreshCoordinator: AuthRefreshGateway {
    private struct RefreshBody: Encodable, Sendable {
        let refreshToken: String
        let deviceId: String
    }

    private struct RefreshResponse: Decodable, Sendable {
        let accessToken: String
        let accessTokenExpiresAt: String?
        let refreshToken: String
        let refreshTokenExpiresAt: String?
        let user: GuestUserResponse
        let standing: PersistedAccountStanding?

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

    private let apiClient: APIClient
    private let persistence: AuthSessionPersistence
    private let onSessionInvalidated: @Sendable (PersistedAccountKind) async -> Void
    private var inFlight: Task<String?, Error>?

    init(
        apiClient: APIClient,
        persistence: AuthSessionPersistence,
        onSessionInvalidated: @escaping @Sendable (PersistedAccountKind) async -> Void = { _ in }
    ) {
        self.apiClient = apiClient
        self.persistence = persistence
        self.onSessionInvalidated = onSessionInvalidated
    }

    func freshAccessToken(after staleAccessToken: String?) async throws -> String? {
        guard let current = try await persistence.load() else { return nil }

        // A different request already rotated while this request was in flight.
        guard current.accessToken == staleAccessToken else { return current.accessToken }

        if let inFlight {
            let token = try await inFlight.value
            try Task.checkCancellation()
            return token
        }

        let apiClient = self.apiClient
        let persistence = self.persistence
        let task = Task<String?, Error> {
            do {
                let body = RefreshBody(
                    refreshToken: current.refreshToken,
                    deviceId: current.deviceId
                )
                let response: RefreshResponse = try await apiClient.send(
                    APIRequest(
                        endpoint: APIEndpoint(.post, path: "/auth/refresh"),
                        body: body,
                        authorization: .none,
                        automaticallyAddsIdempotencyKey: false
                    )
                )
                let rotated = response.persistedSession(deviceID: current.deviceId)
                try await persistence.save(rotated)
                return rotated.accessToken
            } catch {
                // Transport and server failures do not prove the refresh credential is lost.
                // Only the backend's terminal refresh errors are safe to treat as sign-out.
                if Self.isTerminalRefreshFailure(error) {
                    try? await persistence.clear()
                    await onSessionInvalidated(current.user.kind)
                }
                throw error
            }
        }
        inFlight = task
        do {
            let token = try await task.value
            inFlight = nil
            try Task.checkCancellation()
            return token
        } catch {
            inFlight = nil
            throw error
        }
    }

    private static func isTerminalRefreshFailure(_ error: Error) -> Bool {
        guard let backendError = error as? BackendAPIError else { return false }
        return backendError.code == "REFRESH_TOKEN_INVALID"
            || backendError.code == "REFRESH_TOKEN_REUSED"
    }
}
