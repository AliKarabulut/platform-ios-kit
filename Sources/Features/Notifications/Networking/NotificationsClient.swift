import Foundation

nonisolated protocol NotificationsClientProtocol: Sendable {
    func list(cursor: String?, limit: Int) async throws -> NotificationPage
    func unreadCount() async throws -> NotificationUnreadCount
    func markRead(ids: [String]) async throws -> Int
    func markAllRead() async throws -> Int
    func preferences() async throws -> NotificationPreferences
    func updatePreferences(_ preferences: NotificationPreferences) async throws -> NotificationPreferences
    func setDevicePushEnabled(_ enabled: Bool) async throws -> Bool
}

extension NotificationsClientProtocol {
    func setDevicePushEnabled(_ enabled: Bool) async throws -> Bool {
        throw NotificationDeviceError.deviceIdentityUnavailable
    }
}

nonisolated final class NotificationsClient: NotificationsClientProtocol, Sendable {
    private let apiClient: APIClient
    private let deviceID: @Sendable () async throws -> String

    init(
        apiClient: APIClient,
        deviceID: @escaping @Sendable () async throws -> String = {
            throw NotificationDeviceError.deviceIdentityUnavailable
        }
    ) {
        self.apiClient = apiClient
        self.deviceID = deviceID
    }

    func list(cursor: String? = nil, limit: Int = 20) async throws -> NotificationPage {
        var query = [APIQueryItem("limit", String(min(100, max(1, limit))))]
        if let cursor { query.append(APIQueryItem("cursor", cursor)) }
        let dto: NotificationPageDTO = try await apiClient.send(APIRequest(
            endpoint: APIEndpoint(path: "/notifications", query: query)
        ))
        return try dto.domain
    }

    func unreadCount() async throws -> NotificationUnreadCount {
        let dto: UnreadCountDTO = try await apiClient.send(APIRequest(
            endpoint: APIEndpoint(path: "/notifications/unread-count")
        ))
        return .init(unreadCount: dto.unreadCount)
    }

    func markRead(ids: [String]) async throws -> Int {
        guard !ids.isEmpty else { throw NotificationValidationError.emptyReadSelection }
        guard ids.count <= 100 else { throw NotificationValidationError.tooManyReadIDs }
        guard Set(ids).count == ids.count else { throw NotificationValidationError.duplicateReadIDs }
        return try await markRead(body: ReadBody(ids: ids, all: nil))
    }

    func markAllRead() async throws -> Int {
        try await markRead(body: ReadBody(ids: nil, all: true))
    }

    func preferences() async throws -> NotificationPreferences {
        let dto: PreferencesDTO = try await apiClient.send(APIRequest(
            endpoint: APIEndpoint(path: "/notifications/preferences")
        ))
        return try dto.domain
    }

    func updatePreferences(_ preferences: NotificationPreferences) async throws -> NotificationPreferences {
        let body = PreferencesBody(
            streakReminder: preferences.streakReminder,
            reviewReminder: preferences.reviewReminder,
            readingReminder: preferences.readingReminder,
            quietHours: preferences.quietHours
        )
        let dto: PreferencesDTO = try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.put, path: "/notifications/preferences"),
            body: body,
            automaticallyAddsIdempotencyKey: false
        ))
        return try dto.domain
    }

    func setDevicePushEnabled(_ enabled: Bool) async throws -> Bool {
        let result: DevicePushDTO = try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.patch, path: "/devices/\(try await deviceID())"),
            body: DevicePushBody(pushEnabled: enabled),
            automaticallyAddsIdempotencyKey: false
        ))
        return result.pushEnabled
    }

    private func markRead(body: ReadBody) async throws -> Int {
        let dto: ReadResultDTO = try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.post, path: "/notifications/read"),
            body: body
        ))
        return dto.updatedCount
    }
}

nonisolated private struct NotificationPageDTO: Decodable, Sendable {
    let items: [NotificationDTO]
    let pagination: PaginationDTO
    var domain: NotificationPage {
        get throws { try .init(items: items.map { try $0.domain }, nextCursor: pagination.nextCursor) }
    }
}

nonisolated private struct PaginationDTO: Decodable, Sendable {
    let nextCursor: String?
}

nonisolated private struct NotificationDTO: Decodable, Sendable {
    let id: String
    let kind: String
    let titleKey: String
    let bodyKey: String
    let params: [String: JSONValue]
    let imageURL: URL?
    let deepLink: String?
    let isRead: Bool
    let createdAt: String

    private enum CodingKeys: String, CodingKey {
        case id, kind, titleKey, bodyKey, params, deepLink, isRead, createdAt
        case imageURL = "imageUrl"
    }

    var domain: AppNotification {
        get throws {
            guard let date = ServerInstant.date(from: createdAt) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid notification created_at"))
            }
            return .init(
            id: id,
            kind: NotificationKind(wireValue: kind),
            titleKey: titleKey,
            bodyKey: bodyKey,
            params: params,
            imageURL: imageURL,
            deepLink: deepLink,
            isRead: isRead,
                createdAt: date
            )
        }
    }
}

nonisolated private extension NotificationKind {
    init(wireValue: String) {
        switch wireValue {
        case "streak": self = .streak
        case "staff_message": self = .staffMessage
        case "system": self = .system
        case "review_due": self = .reviewDue
        case "reading_nudge": self = .readingNudge
        case "comeback": self = .comeback
        default: self = .unknown(wireValue)
        }
    }
}

nonisolated private struct UnreadCountDTO: Decodable, Sendable { let unreadCount: Int }
nonisolated private struct ReadResultDTO: Decodable, Sendable { let updatedCount: Int }

nonisolated private struct ReadBody: Encodable, Sendable {
    let ids: [String]?
    let all: Bool?
}

nonisolated private struct PreferencesDTO: Decodable, Sendable {
    let streakReminder: Bool
    let reviewReminder: Bool
    let readingReminder: Bool
    let quietHours: QuietHoursDTO?
    let availableSwitches: [String]?

    var domain: NotificationPreferences {
        get throws {
            .init(
                streakReminder: streakReminder,
                reviewReminder: reviewReminder,
                readingReminder: readingReminder,
                quietHours: try quietHours.map { try QuietHours(start: $0.start, end: $0.end) },
                availableSwitches: availableSwitches.map(Set.init)
            )
        }
    }
}

nonisolated private struct QuietHoursDTO: Codable, Sendable { let start: String; let end: String }

nonisolated private struct PreferencesBody: Encodable, Sendable {
    let streakReminder: Bool
    let reviewReminder: Bool
    let readingReminder: Bool
    let quietHours: QuietHours?

    private enum CodingKeys: String, CodingKey {
        case streakReminder
        case reviewReminder
        case readingReminder
        case quietHours
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(streakReminder, forKey: .streakReminder)
        try container.encode(reviewReminder, forKey: .reviewReminder)
        try container.encode(readingReminder, forKey: .readingReminder)
        if let quietHours {
            try container.encode(quietHours, forKey: .quietHours)
        } else {
            // The backend contract requires the nullable field to be present.
            try container.encodeNil(forKey: .quietHours)
        }
    }
}

nonisolated private struct DevicePushBody: Encodable, Sendable { let pushEnabled: Bool }
nonisolated private struct DevicePushDTO: Decodable, Sendable {
    let pushEnabled: Bool
}
