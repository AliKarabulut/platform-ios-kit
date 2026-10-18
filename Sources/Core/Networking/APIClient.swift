import Foundation

typealias APIErrorObserver = @Sendable (BackendAPIError) -> Void

nonisolated final class APIClient: Sendable {
    private static let apiPrefix = "/api/v1"

    private let origin: URL
    private let session: URLSession
    private let contextProvider: APIRequestContextProvider
    private let accessTokenProvider: AccessTokenProvider
    private let refreshGateway: (any AuthRefreshGateway)?
    private let idempotencyKeyProvider: IdempotencyKeyProvider
    private let timeoutInterval: TimeInterval
    private let errorObserver: APIErrorObserver?

    init(
        origin: URL,
        session: URLSession = .shared,
        contextProvider: @escaping APIRequestContextProvider,
        accessTokenProvider: @escaping AccessTokenProvider = { nil },
        refreshGateway: (any AuthRefreshGateway)? = nil,
        idempotencyKeyProvider: @escaping IdempotencyKeyProvider = { UUID() },
        timeoutInterval: TimeInterval = 15,
        errorObserver: APIErrorObserver? = nil
    ) throws {
        guard
            let components = URLComponents(url: origin, resolvingAgainstBaseURL: false),
            components.scheme == "http" || components.scheme == "https",
            components.host != nil,
            components.path.isEmpty,
            components.query == nil,
            components.fragment == nil,
            components.user == nil,
            components.password == nil
        else {
            throw APIClientError.invalidOrigin
        }
        guard timeoutInterval.isFinite, timeoutInterval > 0 else {
            throw APIClientError.invalidTimeoutInterval
        }

        self.origin = origin
        self.session = session
        self.contextProvider = contextProvider
        self.accessTokenProvider = accessTokenProvider
        self.refreshGateway = refreshGateway
        self.idempotencyKeyProvider = idempotencyKeyProvider
        self.timeoutInterval = timeoutInterval
        self.errorObserver = errorObserver
    }

    func send<Response: Decodable & Sendable>(
        _ request: APIRequest<Response>
    ) async throws -> Response {
        let (data, response) = try await exchangeObserving(request)
        return try decodeSuccess(Response.self, data: data, statusCode: response.statusCode)
    }

    /// A raw body — a file the route answers instead of the success envelope (a data export, a
    /// document). Sent like `send`: the same headers, one replay after a refreshed token, and an
    /// error answer decoded as `BackendAPIError` and reported to the error observer (account
    /// standing, session end). A 2xx answers its bytes and content type unchanged.
    func download(_ request: APIRequest<NoContent>) async throws -> APIDownload {
        let (data, response) = try await exchangeObserving(request)
        return APIDownload(
            data: data,
            statusCode: response.statusCode,
            contentType: response.value(forHTTPHeaderField: "Content-Type")
        )
    }

    private func exchangeObserving<Response: Decodable & Sendable>(
        _ request: APIRequest<Response>
    ) async throws -> (Data, HTTPURLResponse) {
        do {
            return try await exchange(request)
        } catch let error as BackendAPIError {
            errorObserver?(error)
            throw error
        }
    }

    /// Sends `request` and answers a 2xx response as it came; any other status is thrown as the
    /// backend's error. A 401 is replayed once with a refreshed token.
    private func exchange<Response: Decodable & Sendable>(
        _ request: APIRequest<Response>
    ) async throws -> (Data, HTTPURLResponse) {
        let url = try makeURL(for: request.endpoint)
        let accessToken = try await token(for: request.authorization)
        let idempotencyKey = request.idempotencyKey?.uuidString.lowercased()
            ?? automaticIdempotencyKey(for: request)
        do {
            return try await perform(
                request,
                url: url,
                accessToken: accessToken,
                idempotencyKey: idempotencyKey
            )
        } catch let error as BackendAPIError where error.statusCode == 401 {
            guard request.authorization.allowsBearer, let refreshGateway else { throw error }
            guard let refreshedToken = try await refreshGateway.freshAccessToken(
                after: accessToken
            ) else { throw error }
            // A request is replayed at most once. A second 401 propagates without recursion.
            return try await perform(
                request,
                url: url,
                accessToken: refreshedToken,
                idempotencyKey: idempotencyKey
            )
        }
    }

    private func token(for authorization: APIAuthorization) async throws -> String? {
        switch authorization {
        case .none:
            return nil
        case .optionalBearer:
            return try await accessTokenProvider()
        case .requiredBearer:
            guard let token = try await accessTokenProvider(), !token.isEmpty else {
                throw APIClientError.missingAccessToken
            }
            return token
        }
    }

    private func perform<Response: Decodable & Sendable>(
        _ request: APIRequest<Response>,
        url: URL,
        accessToken: String?,
        idempotencyKey: String?
    ) async throws -> (Data, HTTPURLResponse) {
        let context = try await contextProvider()
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.endpoint.method.rawValue
        urlRequest.timeoutInterval = request.timeoutInterval ?? timeoutInterval
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        urlRequest.setValue(context.appID, forHTTPHeaderField: "X-App-ID")
        urlRequest.setValue(context.appVersion, forHTTPHeaderField: "X-App-Version")
        urlRequest.setValue("ios", forHTTPHeaderField: "X-Client-Platform")
        urlRequest.setValue(context.locale, forHTTPHeaderField: "Accept-Language")
        urlRequest.setValue(context.deviceID, forHTTPHeaderField: "X-Device-Id")
        if let timezone = context.timezone, !timezone.isEmpty {
            urlRequest.setValue(timezone, forHTTPHeaderField: "x-timezone")
        }

        if let body = request.body {
            urlRequest.httpBody = body
            urlRequest.setValue(request.contentType ?? "application/json", forHTTPHeaderField: "Content-Type")
        }
        if let idempotencyKey {
            urlRequest.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }

        if let accessToken, !accessToken.isEmpty {
            urlRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw APIClientError.transport(error.code)
        } catch {
            throw APIClientError.transport(.unknown)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIClientError.invalidResponse(statusCode: nil)
        }
        // Any response, error or not, proves the network works and clears an offline banner the
        // path monitor reported wrongly.
        Task { @MainActor in NetworkMonitor.shared.serverReached() }
        if (200 ... 299).contains(httpResponse.statusCode) {
            return (data, httpResponse)
        }
        throw try decodeError(data: data, statusCode: httpResponse.statusCode)
    }

    private func automaticIdempotencyKey<Response: Decodable & Sendable>(
        for request: APIRequest<Response>
    ) -> String? {
        request.automaticallyAddsIdempotencyKey && request.endpoint.method == .post
            ? idempotencyKeyProvider().uuidString.lowercased()
            : nil
    }

    private func makeURL<Response: Decodable & Sendable>(
        for endpoint: APIEndpoint<Response>
    ) throws -> URL {
        let path = endpoint.path.hasPrefix("/") ? endpoint.path : "/\(endpoint.path)"
        guard
            path != Self.apiPrefix,
            !path.hasPrefix("\(Self.apiPrefix)/"),
            !path.contains("?"),
            !path.contains("#"),
            !path.contains("\\"),
            !path.split(separator: "/", omittingEmptySubsequences: false).contains("..")
        else {
            throw APIClientError.invalidEndpointPath(endpoint.path)
        }

        guard var components = URLComponents(url: origin, resolvingAgainstBaseURL: false) else {
            throw APIClientError.invalidOrigin
        }
        components.path = Self.apiPrefix + path
        if !endpoint.query.isEmpty {
            components.queryItems = endpoint.query.map {
                URLQueryItem(name: $0.name, value: $0.value)
            }
        }
        guard let url = components.url else {
            throw APIClientError.invalidEndpointPath(endpoint.path)
        }
        return url
    }

    private func decodeSuccess<Response: Decodable & Sendable>(
        _ type: Response.Type,
        data: Data,
        statusCode: Int
    ) throws -> Response {
        if statusCode == 204 {
            guard let response = NoContent() as? Response else {
                throw APIClientError.invalidResponse(statusCode: statusCode)
            }
            return response
        }
        guard !data.isEmpty else {
            throw APIClientError.invalidResponse(statusCode: statusCode)
        }

        let envelope: SuccessEnvelope<Response>
        do {
            envelope = try APIJSON.makeDecoder().decode(SuccessEnvelope<Response>.self, from: data)
        } catch {
            throw APIClientError.invalidResponse(statusCode: statusCode)
        }
        guard envelope.success else {
            throw APIClientError.invalidResponse(statusCode: statusCode)
        }
        return envelope.data
    }

    private func decodeError(data: Data, statusCode: Int) throws -> BackendAPIError {
        let envelope: ErrorEnvelope
        do {
            envelope = try APIJSON.makeDecoder().decode(ErrorEnvelope.self, from: data)
        } catch {
            throw APIClientError.invalidResponse(statusCode: statusCode)
        }
        guard !envelope.success else {
            throw APIClientError.invalidResponse(statusCode: statusCode)
        }
        return BackendAPIError(
            statusCode: statusCode,
            code: envelope.code,
            messageKey: envelope.message.key,
            fieldErrors: envelope.errors,
            data: envelope.data
        )
    }
}

/// A raw response body (`APIClient.download`).
nonisolated struct APIDownload: Equatable, Sendable {
    let data: Data
    let statusCode: Int
    let contentType: String?
}

private nonisolated struct SuccessEnvelope<Response: Decodable & Sendable>: Decodable, Sendable {
    let success: Bool
    let message: APIMessage
    let data: Response
}

private nonisolated struct ErrorEnvelope: Decodable, Sendable {
    let success: Bool
    let message: APIMessage
    let code: String
    let errors: [APIFieldError]
    let data: [String: JSONValue]
}
