import Foundation

nonisolated enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

nonisolated struct APIQueryItem: Equatable, Sendable {
    let name: String
    let value: String

    init(_ name: String, _ value: String) {
        self.name = name
        self.value = value
    }
}

nonisolated struct APIEndpoint<Response: Decodable & Sendable>: Sendable {
    let method: HTTPMethod
    let path: String
    let query: [APIQueryItem]

    init(
        _ method: HTTPMethod = .get,
        path: String,
        query: [APIQueryItem] = []
    ) {
        self.method = method
        self.path = path
        self.query = query
    }
}

nonisolated enum APIAuthorization: Sendable {
    case none
    case optionalBearer
    case requiredBearer

    var allowsBearer: Bool {
        switch self {
        case .none: false
        case .optionalBearer, .requiredBearer: true
        }
    }
}

nonisolated struct APIRequest<Response: Decodable & Sendable>: Sendable {
    let endpoint: APIEndpoint<Response>
    let body: Data?
    let authorization: APIAuthorization
    let idempotencyKey: UUID?
    let automaticallyAddsIdempotencyKey: Bool

    init(
        endpoint: APIEndpoint<Response>,
        authorization: APIAuthorization = .requiredBearer,
        idempotencyKey: UUID? = nil,
        automaticallyAddsIdempotencyKey: Bool = true
    ) {
        self.endpoint = endpoint
        body = nil
        self.authorization = authorization
        self.idempotencyKey = idempotencyKey
        self.automaticallyAddsIdempotencyKey = automaticallyAddsIdempotencyKey
    }

    init<Body: Encodable & Sendable>(
        endpoint: APIEndpoint<Response>,
        body: Body,
        authorization: APIAuthorization = .requiredBearer,
        idempotencyKey: UUID? = nil,
        automaticallyAddsIdempotencyKey: Bool = true
    ) throws {
        self.endpoint = endpoint
        self.body = try APIJSON.makeEncoder().encode(body)
        self.authorization = authorization
        self.idempotencyKey = idempotencyKey
        self.automaticallyAddsIdempotencyKey = automaticallyAddsIdempotencyKey
    }
}

nonisolated struct NoContent: Codable, Equatable, Sendable {
    init() {}
}
