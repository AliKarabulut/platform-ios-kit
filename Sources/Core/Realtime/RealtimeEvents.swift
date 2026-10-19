import Foundation

nonisolated enum RealtimeServerEvent: String, CaseIterable, Sendable {
    case sessionProgressSynced = "session:progress_synced"
    case sessionConflict = "session:conflict"
    case dictionaryEntryAdded = "dictionary:entry_added"
    case dictionaryMasteryUpdated = "dictionary:mastery_updated"
    case dailyGoalUpdated = "daily_goal:updated"
    /// `stats`' daily plan of an app that asks more than one goal metric: `day_date`, `all_met`,
    /// `streak_days`, `metrics [{ key, value, target, is_met }]`. A one-metric app never gets it.
    case dailyPlanUpdated = "daily_plan:updated"
    case notificationNew = "notification:new"
    case accountStandingChanged = "account:standing-changed"
    case supportMessageCreated = "support:message_created"
    // The `games` capability's match room (`games-gateway.service.ts`).
    case gameLobby = "game:lobby"
    case gameRound = "game:round"
    case gameReveal = "game:reveal"
    case gameTurn = "game:turn"
    case gameChainWord = "game:chain_word"
    case gameEliminated = "game:eliminated"
    case gameFinished = "game:finished"
    /// A picture word refused (the turn stays open); never carries the word.
    case gameRejected = "game:rejected"
    /// A finished match's rematch: who offered, until when, and the new match once all accepted.
    case gameRematch = "game:rematch"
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
    /// The `games` capability: `game:area { inside }` presence, and the acked match actions.
    case gameArea(inside: Bool)
    case gameJoin(matchID: String)
    case gameReady(matchID: String, ready: Bool)
    case gameAnswer(matchID: String, index: Int, optionIndex: Int?, text: String?)
    case gameLeave(matchID: String)
    /// Offers a rematch of a finished match, or accepts the other players' offer.
    case gameRematch(matchID: String)

    var name: String {
        switch self {
        case .presence: "presence:set"
        case .readingHeartbeat: "reading:heartbeat"
        case .activityEnter: "activity:enter"
        case .activityLeave: "activity:leave"
        case .activityAction: "activity:action"
        case .gameArea: "game:area"
        case .gameJoin: "game:join"
        case .gameReady: "game:ready"
        case .gameAnswer: "game:answer"
        case .gameLeave: "game:leave"
        case .gameRematch: "game:rematch"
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
        case let .gameArea(inside):
            return .object(["inside": .bool(inside)])
        case let .gameJoin(matchID), let .gameLeave(matchID), let .gameRematch(matchID):
            return .object(["match_id": .string(matchID)])
        case let .gameReady(matchID, ready):
            return .object(["match_id": .string(matchID), "ready": .bool(ready)])
        case let .gameAnswer(matchID, index, optionIndex, text):
            var object: [String: JSONValue] = ["match_id": .string(matchID), "index": .integer(Int64(index))]
            if let optionIndex { object["option_index"] = .integer(Int64(optionIndex)) }
            if let text { object["text"] = .string(text) }
            return .object(object)
        }
    }
}

nonisolated struct RealtimeAck: Equatable, Sendable {
    let accepted: Bool
    let ignored: Bool
    let error: String?
    /// The whole acknowledgement, for an ack that answers more than its outcome (a game action's
    /// `snapshot` or `result`).
    let fields: [String: JSONValue]

    init?(_ value: JSONValue?) {
        guard case let .object(object)? = value else { return nil }
        fields = object
        accepted = object["accepted"] == .bool(true)
        ignored = object["ignored"] == .bool(true)
        if case let .string(error)? = object["error"] { self.error = error } else { error = nil }
    }
}
