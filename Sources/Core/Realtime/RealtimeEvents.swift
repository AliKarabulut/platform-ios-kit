import Foundation

nonisolated enum RealtimeServerEvent: String, CaseIterable, Sendable {
    case sessionProgressSynced = "session:progress_synced"
    case sessionConflict = "session:conflict"
    case dictionaryEntryAdded = "dictionary:entry_added"
    case dictionaryMasteryUpdated = "dictionary:mastery_updated"
    case dailyGoalUpdated = "daily_goal:updated"
    case notificationNew = "notification:new"
    case accountStandingChanged = "account:standing-changed"
}

nonisolated enum RealtimeClientEvent: Equatable, Sendable {
    nonisolated enum Presence: Equatable, Sendable {
        case idle
        case studying(sessionID: String)
        case reading(readingID: String, sessionID: String)
    }

    case presence(Presence)
    case readingHeartbeat(sessionID: String, progress: Double, paragraphIndex: Int, activeSeconds: Int)
    case activityEnter(JSONValue)
    case activityLeave(JSONValue)
    case activityAction(JSONValue)

    var name: String {
        switch self {
        case .presence: "presence:set"
        case .readingHeartbeat: "reading:heartbeat"
        case .activityEnter: "activity:enter"
        case .activityLeave: "activity:leave"
        case .activityAction: "activity:action"
        }
    }

    var payload: JSONValue {
        switch self {
        case .presence(.idle):
            return .object(["state": .string("idle")])
        case let .presence(.studying(sessionID)):
            return .object(["state": .string("studying"), "session_id": .string(sessionID)])
        case let .presence(.reading(readingID, sessionID)):
            return .object([
                "state": .string("reading"),
                "reading_id": .string(readingID),
                "session_id": .string(sessionID),
            ])
        case let .readingHeartbeat(sessionID, progress, paragraphIndex, activeSeconds):
            return .object([
                "session_id": .string(sessionID),
                "progress": .number(min(1, max(0, progress))),
                "paragraph_index": .integer(Int64(max(0, paragraphIndex))),
                "active_seconds": .integer(Int64(max(0, activeSeconds))),
            ])
        case let .activityEnter(payload), let .activityLeave(payload), let .activityAction(payload):
            return payload
        }
    }
}

nonisolated struct RealtimeAck: Equatable, Sendable {
    let accepted: Bool
    let ignored: Bool
    let error: String?

    init?(_ value: JSONValue?) {
        guard case let .object(object)? = value else { return nil }
        accepted = object["accepted"] == .bool(true)
        ignored = object["ignored"] == .bool(true)
        if case let .string(error)? = object["error"] { self.error = error } else { error = nil }
    }
}
