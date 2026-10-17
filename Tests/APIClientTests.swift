import XCTest
@testable import AppHost

/// `APIClient`: the envelope, the error mapping, the headers every request carries and the one
/// replay after a refreshed token (docs: test plan § 8, `APIClient` row).
final class APIClientTests: XCTestCase {
    private struct Item: Decodable, Equatable, Sendable {
        let id: String
        let wordCount: Int
    }

    private struct Body: Encodable, Sendable {
        let termText: String
    }

    override func tearDown() {
        KitHTTPStub.reset { _ in .json(404, KitHTTPStub.notFoundBody) }
        super.tearDown()
    }

    func testSuccessEnvelopeDecodesSnakeCaseData() async throws {
        KitHTTPStub.reset { _ in .json(200, KitHTTPStub.envelope(#"{"id":"a","word_count":3}"#)) }
        let item = try await KitHTTPStub.client().send(APIRequest(endpoint: APIEndpoint<Item>(path: "/items/a")))
        XCTAssertEqual(item, Item(id: "a", wordCount: 3))
        XCTAssertEqual(KitHTTPStub.requests.first?.path, "/items/a")
    }

    func testErrorEnvelopeBecomesBackendErrorAndReachesTheObserver() async throws {
        KitHTTPStub.reset { _ in
            .json(402, KitHTTPStub.error("QUOTA_EXCEEDED", data: #"{"kind":"dictionary","used":10,"limit":10}"#))
        }
        let observed = Observed()
        let client = try KitHTTPStub.client(errorObserver: { observed.append($0.code) })
        do {
            _ = try await client.send(APIRequest(endpoint: APIEndpoint<Item>(path: "/items/a")))
            XCTFail("expected a refusal")
        } catch let error as BackendAPIError {
            XCTAssertEqual(error.statusCode, 402)
            XCTAssertEqual(error.code, "QUOTA_EXCEEDED")
            XCTAssertEqual(error.data["kind"], .string("dictionary"))
        }
        XCTAssertEqual(observed.values, ["QUOTA_EXCEEDED"])
    }

    func testEveryRequestCarriesTheContextHeadersAndTheBearer() async throws {
        KitHTTPStub.reset { _ in .json(200, KitHTTPStub.envelope(#"{"id":"a","word_count":1}"#)) }
        _ = try await KitHTTPStub.client().send(APIRequest(endpoint: APIEndpoint<Item>(path: "/items/a")))
        let headers = try XCTUnwrap(KitHTTPStub.requests.first?.headers)
        XCTAssertEqual(headers["X-App-ID"], "host-app")
        XCTAssertEqual(headers["X-App-Version"], "2.0.0")
        XCTAssertEqual(headers["X-Client-Platform"], "ios")
        XCTAssertEqual(headers["Accept-Language"], "de-DE")
        XCTAssertEqual(headers["X-Device-Id"], "install-1")
        XCTAssertEqual(headers["x-timezone"], "Europe/Berlin")
        XCTAssertEqual(headers["Authorization"], "Bearer token")
    }

    func testOnlyPostsCarryAnIdempotencyKeyAndBodiesAreSnakeCase() async throws {
        KitHTTPStub.reset { _ in .json(200, KitHTTPStub.envelope(#"{"id":"a","word_count":1}"#)) }
        let client = try KitHTTPStub.client()
        _ = try await client.send(APIRequest(endpoint: APIEndpoint<Item>(path: "/items/a")))
        _ = try await client.send(try APIRequest(endpoint: APIEndpoint<Item>(.post, path: "/items"), body: Body(termText: "x")))
        _ = try await client.send(try APIRequest(endpoint: APIEndpoint<Item>(.put, path: "/items/a"), body: Body(termText: "y")))
        _ = try await client.send(try APIRequest(
            endpoint: APIEndpoint<Item>(.post, path: "/auth/x"), body: Body(termText: "z"),
            authorization: .none, automaticallyAddsIdempotencyKey: false
        ))
        let requests = KitHTTPStub.requests
        XCTAssertNil(requests[0].headers["Idempotency-Key"])
        XCTAssertNotNil(requests[1].headers["Idempotency-Key"])
        XCTAssertEqual(requests[1].json["term_text"] as? String, "x")
        XCTAssertEqual(requests[1].headers["Content-Type"], "application/json")
        XCTAssertNil(requests[2].headers["Idempotency-Key"])
        XCTAssertNil(requests[3].headers["Idempotency-Key"])
        XCTAssertNil(requests[3].headers["Authorization"], "an unauthenticated route never sends the bearer")
    }

    func testTransportFailuresAndMalformedAnswersAreTyped() async throws {
        KitHTTPStub.reset { _ in .failure(.notConnectedToInternet) }
        let client = try KitHTTPStub.client()
        do {
            _ = try await client.send(APIRequest(endpoint: APIEndpoint<Item>(path: "/items/a")))
            XCTFail("expected a transport failure")
        } catch {
            XCTAssertEqual(error as? APIClientError, .transport(.notConnectedToInternet))
        }
        KitHTTPStub.reset { _ in .json(200, #"{"id":"a"}"#) }
        do {
            _ = try await client.send(APIRequest(endpoint: APIEndpoint<Item>(path: "/items/a")))
            XCTFail("expected an invalid response")
        } catch {
            XCTAssertEqual(error as? APIClientError, .invalidResponse(statusCode: 200))
        }
    }

    func testPathsMayNotRepeatThePrefixOrCarryAQuery() async throws {
        let client = try KitHTTPStub.client()
        for path in ["/api/v1/items", "/items?x=1", "/items/../admin"] {
            do {
                _ = try await client.send(APIRequest(endpoint: APIEndpoint<Item>(path: path)))
                XCTFail("\(path) must be refused")
            } catch {
                XCTAssertEqual(error as? APIClientError, .invalidEndpointPath(path))
            }
        }
        XCTAssertTrue(KitHTTPStub.requests.isEmpty)
        XCTAssertThrowsError(try APIClient(origin: URL(string: "https://x.test/api")!, contextProvider: {
            try APIRequestContext(appID: "a", appVersion: "1", locale: "en", timezone: nil, deviceID: "d")
        }))
    }

    func testDownloadAnswersTheBytesAndTheContentType() async throws {
        KitHTTPStub.reset { _ in .json(200, "id,term\n1,abandon\n", contentType: "text/csv") }
        let download = try await KitHTTPStub.client().download(APIRequest(endpoint: APIEndpoint<NoContent>(path: "/export")))
        XCTAssertEqual(String(decoding: download.data, as: UTF8.self), "id,term\n1,abandon\n")
        XCTAssertEqual(download.contentType, "text/csv")
    }

    func testA401IsReplayedOnceWithTheRefreshedToken() async throws {
        KitHTTPStub.reset { request in
            request.bearer == "fresh"
                ? .json(200, KitHTTPStub.envelope(#"{"id":"a","word_count":1}"#))
                : .json(401, KitHTTPStub.error("AUTH_TOKEN_EXPIRED"))
        }
        let gateway = FakeRefreshGateway(token: "fresh")
        let client = try KitHTTPStub.client(accessToken: { "stale" }, refreshGateway: gateway)
        let post = try APIRequest(endpoint: APIEndpoint<Item>(.post, path: "/items"), body: Body(termText: "x"))
        _ = try await client.send(post)
        let requests = KitHTTPStub.requests
        XCTAssertEqual(requests.map(\.bearer), ["stale", "fresh"])
        XCTAssertEqual(
            requests[0].headers["Idempotency-Key"], requests[1].headers["Idempotency-Key"],
            "the replay is the same request, under the same idempotency key"
        )
        let staleTokens = await gateway.staleTokens
        XCTAssertEqual(staleTokens, ["stale"])
    }

    func testASecond401IsNotReplayedAgain() async throws {
        KitHTTPStub.reset { _ in .json(401, KitHTTPStub.error("AUTH_TOKEN_EXPIRED")) }
        let gateway = FakeRefreshGateway(token: "fresh")
        let client = try KitHTTPStub.client(accessToken: { "stale" }, refreshGateway: gateway)
        do {
            _ = try await client.send(APIRequest(endpoint: APIEndpoint<Item>(path: "/items/a")))
            XCTFail("expected 401")
        } catch let error as BackendAPIError {
            XCTAssertEqual(error.statusCode, 401)
        }
        XCTAssertEqual(KitHTTPStub.requests.count, 2)
    }
}

nonisolated final class Observed: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []

    func append(_ value: String) {
        lock.lock(); defer { lock.unlock() }
        stored.append(value)
    }

    var values: [String] {
        lock.lock(); defer { lock.unlock() }
        return stored
    }
}

actor FakeRefreshGateway: AuthRefreshGateway {
    let token: String?
    private(set) var staleTokens: [String?] = []

    init(token: String?) {
        self.token = token
    }

    func freshAccessToken(after staleAccessToken: String?) async throws -> String? {
        staleTokens.append(staleAccessToken)
        return token
    }
}
