import Foundation

nonisolated enum ActivityPayload {
    /// The server keeps `detail` only when it looks like an identifier; send nothing else.
    static func isIdentifierDetail(_ value: String) -> Bool {
        value.wholeMatch(of: /[a-z0-9][a-z0-9_.-]{0,63}/) != nil
    }

    static func isUUID(_ value: String) -> Bool {
        value.wholeMatch(of: /[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/) != nil
    }

    static func enter(_ screen: ActivityScreen, context: ActivityContext?, at: Date) -> JSONValue {
        var object = contextFields(context, includeDetail: true)
        object["screen"] = .string(screen.rawValue)
        object["at"] = .string(timestamp(at))
        return .object(object)
    }

    static func leave(
        _ screen: ActivityScreen,
        context: ActivityContext?,
        reason: ActivityLeaveReason,
        duration: TimeInterval,
        at: Date
    ) -> JSONValue {
        var object = contextFields(context, includeDetail: true)
        object["screen"] = .string(screen.rawValue)
        object["reason"] = .string(reason.rawValue)
        // The column is an `integer`; a fraction or a negative would be refused.
        object["duration_ms"] = .integer(Int64(max(0, (duration * 1000).rounded())))
        object["at"] = .string(timestamp(at))
        return .object(object)
    }

    static func action(
        _ action: ActivityAction,
        surface: ActivityScreen?,
        context: ActivityContext?,
        props: ActivityProps?,
        at: Date
    ) -> JSONValue {
        var object = contextFields(context, includeDetail: false)
        object["action"] = .string(action.rawValue)
        if let surface { object["screen"] = .string(surface.rawValue) }
        if let props, !props.isEmpty {
            object["props"] = .object(props.mapValues(\.json))
        }
        object["at"] = .string(timestamp(at))
        return .object(object)
    }

    private static func contextFields(_ context: ActivityContext?, includeDetail: Bool) -> [String: JSONValue] {
        guard let context else { return [:] }
        var fields: [String: JSONValue] = [:]
        if includeDetail, let detail = context.detail?.lowercased(), isIdentifierDetail(detail) {
            fields["detail"] = .string(detail)
        }
        if let kind = context.sourceKind, let id = context.sourceID, isUUID(id) {
            fields["source_kind"] = .string(kind.rawValue)
            fields["source_id"] = .string(id)
        }
        return fields
    }

    static func timestamp(_ date: Date) -> String {
        Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(date)
    }
}

nonisolated struct TrackedRoute: Equatable, Sendable {
    let screen: ActivityScreen
    let context: ActivityContext?

    init(_ screen: ActivityScreen, context: ActivityContext? = nil) {
        self.screen = screen
        self.context = context
    }

    var key: String {
        "\(screen.rawValue)|\(context?.detail ?? "")|\(context?.sourceID ?? "")"
    }
}

nonisolated struct ScreenClock: Sendable {
    private var startedAt: [String: Date] = [:]

    mutating func start(_ key: String, now: Date) {
        startedAt[key] = now
    }

    mutating func stop(_ key: String, now: Date) -> TimeInterval {
        guard let from = startedAt.removeValue(forKey: key) else { return 0 }
        return max(0, now.timeIntervalSince(from))
    }
}

nonisolated struct AppSessionClock: Sendable {
    private var startedAt: Date
    private var backgroundedAt: Date?

    init(now: Date) {
        startedAt = now
    }

    mutating func background(now: Date) -> TimeInterval? {
        guard backgroundedAt == nil else { return nil }
        backgroundedAt = now
        return max(0, now.timeIntervalSince(startedAt))
    }

    mutating func foreground(now: Date) -> TimeInterval? {
        guard let backgroundedAt else { return nil }
        self.backgroundedAt = nil
        startedAt = now
        return max(0, now.timeIntervalSince(backgroundedAt))
    }

    mutating func restart(now: Date) {
        startedAt = now
        backgroundedAt = nil
    }
}
