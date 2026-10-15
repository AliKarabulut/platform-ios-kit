import Foundation

nonisolated enum JSONValue: Codable, Equatable, Sendable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case integer(Int64)
    case number(Double)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value."
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .object(value): try container.encode(value)
        case let .array(value): try container.encode(value)
        case let .string(value): try container.encode(value)
        case let .integer(value): try container.encode(value)
        case let .number(value): try container.encode(value)
        case let .bool(value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

nonisolated struct APIFieldError: Codable, Equatable, Sendable {
    let field: String
    let message: APIMessage
}

nonisolated struct APIMessage: Codable, Equatable, Sendable {
    let key: String
}

nonisolated struct BackendAPIError: Error, Equatable, Sendable {
    let statusCode: Int
    let code: String
    let messageKey: String
    let fieldErrors: [APIFieldError]
    let data: [String: JSONValue]
}

nonisolated enum APIClientError: Error, Equatable, Sendable {
    case invalidOrigin
    case invalidTimeoutInterval
    case invalidEndpointPath(String)
    case invalidResponse(statusCode: Int?)
    case missingAccessToken
    case transport(URLError.Code)
}
