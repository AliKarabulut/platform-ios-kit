import Foundation

/// Engine.IO frame: a one-digit type (`0` open, `1` close, `2` ping, `3` pong, `4` message,
/// `6` noop) + data. A Socket.IO packet rides inside a `4` frame as
/// `<type>[/namespace,][ackId]<json>` (`0` connect, `1` disconnect, `2` event, `3` ack,
/// `4` connect error).
nonisolated enum SocketIOCodec {
    nonisolated struct OpenHandshake: Equatable, Sendable {
        let sid: String
        let pingInterval: Duration
        let pingTimeout: Duration
    }

    nonisolated enum Inbound: Equatable, Sendable {
        case open(OpenHandshake)
        case close
        case ping
        case noop
        case connected(namespace: String)
        case connectError(namespace: String, code: String?)
        case disconnected(namespace: String)
        case event(namespace: String, name: String, payload: JSONValue?, ackID: Int?)
        case ack(namespace: String, id: Int, payload: JSONValue?)
    }

    static let pong = "3"

    static func endpoint(origin: URL, path: String = "/socket.io/") -> URL? {
        guard var components = URLComponents(url: origin, resolvingAgainstBaseURL: false) else {
            return nil
        }
        switch components.scheme {
        case "https": components.scheme = "wss"
        case "http": components.scheme = "ws"
        default: return nil
        }
        components.path = path
        components.queryItems = [
            URLQueryItem(name: "EIO", value: "4"),
            URLQueryItem(name: "transport", value: "websocket"),
        ]
        return components.url
    }

    static func connect(namespace: String, auth: JSONValue) -> String {
        "40\(namespacePrefix(namespace))\(json(auth))"
    }

    static func disconnect(namespace: String) -> String {
        "41\(namespacePrefix(namespace))"
    }

    static func event(namespace: String, name: String, payload: JSONValue, ackID: Int? = nil) -> String {
        let ack = ackID.map(String.init) ?? ""
        return "42\(namespacePrefix(namespace))\(ack)\(json(.array([.string(name), payload])))"
    }

    static func decode(_ frame: String) -> Inbound? {
        guard let engineType = frame.first else { return nil }
        let body = String(frame.dropFirst())
        switch engineType {
        case "0": return decodeOpen(body)
        case "1": return .close
        case "2": return .ping
        case "6": return .noop
        case "4": return decodePacket(body)
        default: return nil
        }
    }

    private static func decodeOpen(_ body: String) -> Inbound? {
        guard case let .object(object)? = parse(body),
              case let .string(sid)? = object["sid"],
              let interval = milliseconds(object["pingInterval"]),
              let timeout = milliseconds(object["pingTimeout"])
        else { return nil }
        return .open(OpenHandshake(sid: sid, pingInterval: interval, pingTimeout: timeout))
    }

    private static func decodePacket(_ body: String) -> Inbound? {
        guard let typeCharacter = body.first, let type = Int(String(typeCharacter)) else { return nil }
        var rest = Substring(body.dropFirst())
        var namespace = "/"
        if rest.first == "/" {
            guard let comma = rest.firstIndex(of: ",") else {
                return packet(type: type, namespace: String(rest), ackID: nil, data: nil)
            }
            namespace = String(rest[..<comma])
            rest = rest[rest.index(after: comma)...]
        }
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        let ackID = digits.isEmpty ? nil : Int(digits)
        rest = rest.dropFirst(digits.count)
        let data = rest.isEmpty ? nil : parse(String(rest))
        return packet(type: type, namespace: namespace, ackID: ackID, data: data)
    }

    private static func packet(type: Int, namespace: String, ackID: Int?, data: JSONValue?) -> Inbound? {
        switch type {
        case 0:
            return .connected(namespace: namespace)
        case 1:
            return .disconnected(namespace: namespace)
        case 2:
            guard case let .array(items)? = data, case let .string(name)? = items.first else { return nil }
            return .event(namespace: namespace, name: name, payload: items.dropFirst().first, ackID: ackID)
        case 3:
            guard let ackID else { return nil }
            if case let .array(items)? = data { return .ack(namespace: namespace, id: ackID, payload: items.first) }
            return .ack(namespace: namespace, id: ackID, payload: nil)
        case 4:
            return .connectError(namespace: namespace, code: connectErrorCode(data))
        default:
            return nil
        }
    }

    /// The server's middleware error: `{ message, data: { code } }`, the code lower-cased.
    private static func connectErrorCode(_ data: JSONValue?) -> String? {
        guard case let .object(object)? = data else { return nil }
        if case let .object(details)? = object["data"], case let .string(code)? = details["code"] {
            return code
        }
        if case let .string(message)? = object["message"] { return message }
        return nil
    }

    private static func namespacePrefix(_ namespace: String) -> String {
        namespace == "/" ? "" : "\(namespace),"
    }

    private static func milliseconds(_ value: JSONValue?) -> Duration? {
        switch value {
        case let .integer(value)? where value > 0: return .milliseconds(value)
        case let .number(value)? where value > 0: return .milliseconds(Int64(value))
        default: return nil
        }
    }

    static func json(_ value: JSONValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return "null" }
        return String(decoding: data, as: UTF8.self)
    }

    static func parse(_ text: String) -> JSONValue? {
        try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }
}
