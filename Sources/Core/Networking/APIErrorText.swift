import Foundation

nonisolated enum APIErrorText {
    static func code(of error: Error) -> String? {
        switch error {
        case let backend as BackendAPIError:
            return backend.code
        case let client as APIClientError:
            switch client {
            case let .transport(code):
                switch code {
                case .timedOut: return "TIMEOUT"
                case .cancelled: return "REQUEST_CANCELLED"
                default: return "NETWORK_ERROR"
                }
            case .missingAccessToken: return "SESSION_EXPIRED"
            default: return nil
            }
        default:
            return nil
        }
    }

    static func messageKeyCandidates(for error: Error) -> [String] {
        var keys: [String] = []
        if case let APIClientError.transport(code) = error, let reason = networkReason(code) {
            keys.append("api.network.\(reason)")
        }
        if let backend = error as? BackendAPIError, backend.messageKey.hasPrefix("network.") {
            keys.append("api.\(backend.messageKey)")
        }
        guard let code = code(of: error) else { return keys }
        keys.append("error.\(code.lowercased())")
        if let client = clientMessageKeys[code] { keys.append(client) }
        return keys
    }

    static func message(
        for error: Error,
        lookup: (_ key: String) -> String?,
        generic: String
    ) -> String {
        for key in messageKeyCandidates(for: error) {
            if let text = lookup(key), !text.isEmpty { return text }
        }
        return lookup("errors.generic") ?? generic
    }

    static func fieldMessageKey(_ messageKey: String) -> String {
        "error.\(messageKey)"
    }

    private static let clientMessageKeys: [String: String] = [
        "NETWORK_ERROR": "api.network.offline",
        "TIMEOUT": "api.network.timeout",
        "REQUEST_CANCELLED": "api.network.cancelled",
        "SESSION_EXPIRED": "api.auth.error.session_expired"
    ]

    private static func networkReason(_ code: URLError.Code) -> String? {
        switch code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
             .internationalRoamingOff:
            "offline"
        case .timedOut:
            "timeout"
        case .cancelled:
            "cancelled"
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .secureConnectionFailed:
            "unreachable"
        default:
            nil
        }
    }
}
