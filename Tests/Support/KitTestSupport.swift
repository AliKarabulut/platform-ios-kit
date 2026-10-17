import Foundation
import XCTest
@testable import AppHost

/// A product-free HTTP fake for the kit's tests: one handler answers every request (status +
/// body, or a transport failure), and every request is recorded with its headers and JSON body.
/// The app's own `StubRouter` is not used here, so these files never depend on an app's debug code.
nonisolated final class KitHTTPStub: URLProtocol, @unchecked Sendable {
    nonisolated struct Request: @unchecked Sendable {
        let method: String
        let path: String
        let query: [String: String]
        let headers: [String: String]
        let body: Any?

        var json: [String: Any] { body as? [String: Any] ?? [:] }
        var bearer: String? {
            headers["Authorization"].map { $0.replacingOccurrences(of: "Bearer ", with: "") }
        }
    }

    nonisolated enum Answer: Sendable {
        case json(Int, String, contentType: String = "application/json", delayMilliseconds: Int = 0)
        case failure(URLError.Code)
    }

    typealias Handler = @Sendable (Request) -> Answer

    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: Handler = { _ in .json(404, notFoundBody) }
    nonisolated(unsafe) private static var recorded: [Request] = []

    static let notFoundBody = #"{"success":false,"message":{"key":"error"},"code":"NOT_FOUND","errors":[],"data":{}}"#

    static func reset(_ handler: @escaping Handler) {
        lock.lock(); defer { lock.unlock() }
        self.handler = handler
        recorded = []
    }

    static var requests: [Request] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    static func requests(_ method: String, _ path: String) -> [Request] {
        requests.filter { $0.method == method && $0.path == path }
    }

    /// `{"success":true,…,"data":<data>}`.
    static func envelope(_ data: String) -> String {
        #"{"success":true,"message":{"key":"ok"},"data":\#(data)}"#
    }

    static func error(_ code: String, data: String = "{}") -> String {
        #"{"success":false,"message":{"key":"error"},"code":"\#(code)","errors":[],"data":\#(data)}"#
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [KitHTTPStub.self]
        return URLSession(configuration: configuration)
    }

    static func client(
        accessToken: @escaping AccessTokenProvider = { "token" },
        refreshGateway: (any AuthRefreshGateway)? = nil,
        errorObserver: APIErrorObserver? = nil
    ) throws -> APIClient {
        try APIClient(
            origin: URL(string: "http://kit.test")!,
            session: session(),
            contextProvider: {
                try APIRequestContext(
                    appID: "host-app", appVersion: "2.0.0", locale: "de-DE",
                    timezone: "Europe/Berlin", deviceID: "install-1"
                )
            },
            accessTokenProvider: accessToken,
            refreshGateway: refreshGateway,
            errorObserver: errorObserver
        )
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        var path = url.path
        if path.hasPrefix("/api/v1") { path = String(path.dropFirst("/api/v1".count)) }
        var query: [String: String] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            query[item.name] = item.value ?? ""
        }
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream { data = Self.read(stream) }
        let entry = Request(
            method: request.httpMethod ?? "GET",
            path: path,
            query: query,
            headers: request.allHTTPHeaderFields ?? [:],
            body: data.flatMap { try? JSONSerialization.jsonObject(with: $0, options: [.fragmentsAllowed]) }
        )
        Self.lock.lock()
        Self.recorded.append(entry)
        let handler = Self.handler
        Self.lock.unlock()
        switch handler(entry) {
        case let .failure(code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case let .json(status, body, contentType, delay):
            let deliver: @Sendable () -> Void = { [self] in
                let response = HTTPURLResponse(
                    url: url, statusCode: status, httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": contentType]
                )!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            if delay > 0 {
                DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(delay), execute: deliver)
            } else {
                deliver()
            }
        }
    }

    override func stopLoading() {}

    private static func read(_ stream: InputStream) -> Data {
        stream.open(); defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

/// A Keychain in memory, for the persistence actors.
nonisolated final class InMemoryKeychain: KeychainStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]

    private func key(_ item: KeychainItem) -> String { "\(item.service)|\(item.account)" }

    func data(for item: KeychainItem) throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        return items[key(item)]
    }

    func insertIfAbsent(_ data: Data, for item: KeychainItem) throws -> KeychainInsertResult {
        lock.lock(); defer { lock.unlock() }
        if items[key(item)] != nil { return .alreadyExists }
        items[key(item)] = data
        return .inserted
    }

    func set(_ data: Data, for item: KeychainItem) throws {
        lock.lock(); defer { lock.unlock() }
        items[key(item)] = data
    }

    func delete(_ item: KeychainItem) throws {
        lock.lock(); defer { lock.unlock() }
        items[key(item)] = nil
    }
}

nonisolated enum KitSessions {
    static func user(id: String = "user-1", kind: PersistedAccountKind = .guest, onboarded: Bool = true) -> PersistedAuthUser {
        PersistedAuthUser(
            id: id, kind: kind, registeredAt: nil, name: "", username: nil, email: nil, avatarUrl: nil,
            providers: kind == .registered ? [.apple] : [], locale: "en", timezone: nil,
            onboardingCompleted: onboarded, onboardingCompletedAt: nil, preferences: nil
        )
    }

    static func session(
        access: String = "old", refresh: String = "refresh-1", device: String = "install-1",
        user: PersistedAuthUser = user(), standing: PersistedAccountStanding? = nil
    ) -> PersistedAuthSession {
        PersistedAuthSession(
            accessToken: access, accessTokenExpiresAt: nil, refreshToken: refresh,
            refreshTokenExpiresAt: nil, deviceId: device, user: user, standing: standing
        )
    }

    /// The `user` object of an auth answer (guest start, refresh), snake case.
    static func userJSON(id: String = "user-1", kind: String = "guest", onboarded: Bool = true) -> String {
        """
        {"id":"\(id)","kind":"\(kind)","registered_at":null,"full_name":null,"username":null,"email":null,
         "avatar_url":null,"providers":[],"locale":"en","timezone":null,
         "onboarding_completed":\(onboarded),"onboarding_completed_at":null,"preferences":null}
        """
    }

    static func authJSON(access: String, refresh: String, userID: String = "user-1", resumed: Bool? = nil) -> String {
        let resumedField = resumed.map { #","resumed":\#($0)"# } ?? ""
        return """
        {"access_token":"\(access)","access_token_expires_at":null,"refresh_token":"\(refresh)",
         "refresh_token_expires_at":null,"user":\(userJSON(id: userID)),"standing":null\(resumedField)}
        """
    }

    static let namespace = AuthPersistenceNamespace(appIdentifier: "host-app", bundleIdentifier: "test.kit")
}
