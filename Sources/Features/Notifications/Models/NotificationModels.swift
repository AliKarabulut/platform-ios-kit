import Foundation

nonisolated enum NotificationKind: Hashable, Sendable {
    case streak
    case staffMessage
    case system
    case reviewDue
    case readingNudge
    case comeback
    case unknown(String)

    var wireValue: String {
        switch self {
        case .streak: "streak"
        case .staffMessage: "staff_message"
        case .system: "system"
        case .reviewDue: "review_due"
        case .readingNudge: "reading_nudge"
        case .comeback: "comeback"
        case let .unknown(value): value
        }
    }

    var symbolName: String {
        switch self {
        case .streak: "flame.fill"
        case .staffMessage: "envelope.fill"
        case .system: "gearshape.fill"
        case .reviewDue: "rectangle.stack.fill"
        case .readingNudge, .comeback: "newspaper.fill"
        case .unknown: "bell.fill"
        }
    }
}

nonisolated struct AppNotification: Identifiable, Equatable, Sendable {
    let id: String
    let kind: NotificationKind
    let titleKey: String
    let bodyKey: String
    let params: [String: JSONValue]
    let imageURL: URL?
    let deepLink: String?
    var isRead: Bool
    let createdAt: Date
}

nonisolated struct NotificationPage: Equatable, Sendable {
    let items: [AppNotification]
    let nextCursor: String?
}

nonisolated struct NotificationUnreadCount: Equatable, Sendable {
    let unreadCount: Int
}

nonisolated struct QuietHours: Codable, Equatable, Sendable {
    let start: String
    let end: String

    /// The window a reader who never chose one has (backend default 23:00–07:00, local time).
    static let defaultWindow = QuietHours(uncheckedStart: "23:00", end: "07:00")

    init(start: String, end: String) throws {
        guard Self.isValid(start), Self.isValid(end), start != end else {
            throw NotificationValidationError.invalidQuietHours
        }
        self.start = start
        self.end = end
    }

    private init(uncheckedStart start: String, end: String) {
        self.start = start
        self.end = end
    }

    private static func isValid(_ value: String) -> Bool {
        value.range(of: #"^(?:[01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil
    }
}

nonisolated enum NotificationSwitch: String, CaseIterable, Sendable {
    case streakReminder = "streak_reminder"
    case reviewReminder = "review_reminder"
    case readingReminder = "reading_reminder"
}

nonisolated struct NotificationPreferences: Equatable, Sendable {
    var streakReminder: Bool
    var reviewReminder: Bool
    var readingReminder: Bool
    var quietHours: QuietHours?
    var availableSwitches: Set<String>?

    static let defaults = NotificationPreferences(
        streakReminder: true,
        reviewReminder: true,
        readingReminder: true,
        quietHours: .defaultWindow,
        availableSwitches: nil
    )

    func offers(_ option: NotificationSwitch) -> Bool {
        availableSwitches?.contains(option.rawValue) ?? true
    }
}

nonisolated enum NotificationGroup: CaseIterable, Hashable, Sendable {
    case new
    case thisWeek
    case earlier

    static func group(for date: Date, relativeTo reference: Date) -> Self {
        let age = reference.timeIntervalSince(date)
        if age < 24 * 60 * 60 { return .new }
        if age < 7 * 24 * 60 * 60 { return .thisWeek }
        return .earlier
    }
}

nonisolated enum NotificationValidationError: Error, Equatable {
    case emptyReadSelection
    case tooManyReadIDs
    case duplicateReadIDs
    case invalidQuietHours
}

nonisolated enum NotificationDeviceError: Error, Equatable {
    case deviceIdentityUnavailable
}

nonisolated enum LiveActivityPermissionState: String, Equatable, Sendable {
    case enabled, disabled, unavailable
}

nonisolated enum NotificationTarget: Equatable, Sendable {
    case path(String)
    case paywall
    case accountStanding
}

/// Historical notifications may use an older URL scheme, so only the path is considered.
nonisolated enum NotificationTargetResolver {
    private static let knownRoutes: Set<String> = [
        "reading", "reading-complete", "study", "decks", "dictionary", "authors",
        "collections", "my-readings", "discover", "profile", "library", "cards",
        "notifications", "settings", "paywall", "widgets", "requests", "support", "account-standing"
    ]

    static func target(for notification: AppNotification) -> NotificationTarget {
        target(path: resolvedPath(notification.deepLink) ?? fallback(for: notification.kind))
    }

    static func target(kind: String?, deepLink: String?) -> NotificationTarget {
        target(path: resolvedPath(deepLink) ?? fallback(forWireKind: kind))
    }

    private static func target(path: String) -> NotificationTarget {
        let first = path.dropFirst().split(separator: "/", maxSplits: 1).first.map(String.init)
        switch first {
        case "paywall": return .paywall
        case "account-standing": return .accountStanding
        default: return .path(path)
        }
    }

    static func resolvedPath(_ deepLink: String?) -> String? {
        guard var value = deepLink?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty
        else { return nil }

        if let schemeRange = value.range(of: "://") {
            value = String(value[schemeRange.upperBound...])
        } else if value.contains(":") {
            return nil
        }
        value = value.split(separator: "#", maxSplits: 1).first.map(String.init) ?? value
        // The query must survive: a reminder's `study/learn?quick=1&source=reminder` is a quick session, not the setup screen.
        var query = ""
        if let mark = value.firstIndex(of: "?") {
            query = String(value[mark...])
            value = String(value[..<mark])
        }
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if value.isEmpty { return "/" }

        let encodedSegments = value.split(separator: "/", omittingEmptySubsequences: false)
        guard !encodedSegments.isEmpty else { return nil }
        var segments: [String] = []
        for encoded in encodedSegments {
            guard !encoded.isEmpty,
                  let segment = String(encoded).removingPercentEncoding,
                  !segment.isEmpty,
                  segment != ".",
                  segment != "..",
                  !segment.contains("/")
            else { return nil }
            segments.append(segment)
        }
        guard let first = segments.first, knownRoutes.contains(first) else { return nil }
        return "/" + segments.joined(separator: "/") + query
    }

    private static func fallback(forWireKind kind: String?) -> String {
        switch kind {
        case "review_due": "/dictionary"
        case "streak", "system", "reading_nudge", "comeback": "/"
        default: "/notifications"
        }
    }

    private static func fallback(for kind: NotificationKind) -> String {
        switch kind {
        case .reviewDue: "/dictionary"
        case .staffMessage, .unknown: "/notifications"
        case .streak, .system, .readingNudge, .comeback: "/"
        }
    }
}

nonisolated struct RenderedNotificationText: Equatable, Sendable {
    let title: String
    let body: String
}

nonisolated enum NotificationTextRenderer {
    typealias Translate = (_ key: String, _ values: [String: String]) -> String
    typealias Exists = (_ key: String) -> Bool

    static func render(
        _ notification: AppNotification,
        appName: String,
        translate: Translate,
        exists: Exists
    ) -> RenderedNotificationText {
        let values = interpolationValues(notification.params, appName: appName)
        let title = text(
            key: notification.titleKey,
            params: notification.params,
            values: values,
            translate: translate,
            exists: exists
        )
        let body = text(
            key: notification.bodyKey,
            params: notification.params,
            values: values,
            translate: translate,
            exists: exists
        ) ?? ""
        return RenderedNotificationText(
            title: title ?? translate("notifications.title", [:]),
            body: body
        )
    }

    static func interpolationValues(
        _ params: [String: JSONValue],
        appName: String
    ) -> [String: String] {
        var values: [String: String] = [:]
        for (name, value) in params {
            guard let scalar = scalarString(value) else { continue }
            values[name] = scalar
            values[snakeCase(name), default: scalar] = scalar
        }
        values["appName"] = appName
        return values
    }

    private static func text(
        key: String,
        params: [String: JSONValue],
        values: [String: String],
        translate: Translate,
        exists: Exists
    ) -> String? {
        if key == "notification.staff_message.title" {
            return nonblankString(params["title"])
        }
        if key == "notification.staff_message.body" {
            return nonblankString(params["body"])
        }
        guard exists(key) else { return nil }
        let result = translate(key, values).trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty || result == key ? nil : result
    }

    private static func nonblankString(_ value: JSONValue?) -> String? {
        guard case let .string(string) = value else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func scalarString(_ value: JSONValue) -> String? {
        switch value {
        case let .string(value): value
        case let .integer(value): String(value)
        case let .number(value): String(value)
        case let .bool(value): String(value)
        case .object, .array, .null: nil
        }
    }

    private static func snakeCase(_ value: String) -> String {
        value.reduce(into: "") { result, character in
            if character.isUppercase {
                result.append("_")
                result.append(contentsOf: character.lowercased())
            } else {
                result.append(character)
            }
        }
    }
}
