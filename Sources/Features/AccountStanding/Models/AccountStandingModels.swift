import Foundation

nonisolated struct RegistrationBlock: Equatable, Sendable {
    let kind: PersistedStandingKind
    let sanctionID: String
    let reason: String
    let endsAt: String?
    let actions: [PersistedStandingAction]

    func hasLapsed(now: Date) -> Bool {
        guard kind == .suspended, let endsAt, let end = AccountStandingParsing.date(endsAt) else { return false }
        return end <= now
    }
}

nonisolated enum AccountStandingSignal: Equatable, Sendable {
    case standing(PersistedAccountStanding?)
    case block(RegistrationBlock)

    static let standingCode = "ACCOUNT_STANDING"
    static let registrationBlockedCode = "ACCOUNT_REGISTRATION_BLOCKED"

    init?(_ error: BackendAPIError) {
        switch error.code {
        case Self.standingCode:
            self = .standing(AccountStandingParsing.standing(.object(error.data)))
        case Self.registrationBlockedCode:
            guard let block = AccountStandingParsing.registrationBlock(.object(error.data)) else { return nil }
            self = .block(block)
        default:
            return nil
        }
    }
}

nonisolated enum AccountStandingParsing {
    /// The 403's fallback payload names only `kind` and `sanction_id`; a standing missing its
    /// reason is still a standing, and `isComplete` tells the caller to fetch `GET /users/me/standing`.
    static func standing(_ raw: JSONValue) -> PersistedAccountStanding? {
        guard case let .object(object) = raw,
              let kind = string(object, "kind").flatMap(PersistedStandingKind.init(rawValue:)),
              let sanctionID = string(object, "sanction_id", "sanctionId")
        else { return nil }
        return PersistedAccountStanding(
            kind: kind,
            sanctionId: sanctionID,
            reason: string(object, "reason") ?? "",
            userNote: string(object, "user_note", "userNote") ?? "",
            issuedAt: string(object, "issued_at", "issuedAt"),
            endsAt: string(object, "ends_at", "endsAt"),
            strike: strike(value(object, "strike")),
            nextStep: nextStep(value(object, "next_step", "nextStep")),
            actions: actions(value(object, "actions"))
        )
    }

    static func registrationBlock(_ raw: JSONValue) -> RegistrationBlock? {
        guard case let .object(object) = raw,
              let kind = string(object, "kind").flatMap(PersistedStandingKind.init(rawValue:)),
              kind != .warning,
              let sanctionID = string(object, "sanction_id", "sanctionId")
        else { return nil }
        let actions = actions(value(object, "actions"))
        return RegistrationBlock(
            kind: kind,
            sanctionID: sanctionID,
            reason: string(object, "reason") ?? "other",
            endsAt: string(object, "ends_at", "endsAt"),
            actions: actions.isEmpty ? [.support] : actions
        )
    }

    static func isComplete(_ standing: PersistedAccountStanding) -> Bool {
        !standing.reason.isEmpty && !standing.actions.isEmpty
    }

    static func date(_ iso: String) -> Date? {
        if let date = try? Date(iso, strategy: .iso8601) { return date }
        return try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(iso)
    }

    private static func value(_ object: [String: JSONValue], _ keys: String...) -> JSONValue? {
        for key in keys { if let value = object[key] { return value } }
        return nil
    }

    private static func string(_ object: [String: JSONValue], _ keys: String...) -> String? {
        for key in keys {
            if case let .string(value)? = object[key], !value.isEmpty { return value }
        }
        return nil
    }

    private static func actions(_ value: JSONValue?) -> [PersistedStandingAction] {
        guard case let .array(items)? = value else { return [] }
        return items.compactMap { item in
            guard case let .string(name) = item else { return nil }
            return PersistedStandingAction(rawValue: name)
        }
    }

    private static func strike(_ value: JSONValue?) -> PersistedStandingStrike? {
        guard case let .object(object)? = value,
              let number = integer(object["number"]),
              let ofReason = string(object, "of_reason", "ofReason")
        else { return nil }
        return PersistedStandingStrike(number: number, ofReason: ofReason)
    }

    private static func nextStep(_ value: JSONValue?) -> PersistedStandingNextStep? {
        guard case let .object(object)? = value,
              let action = string(object, "action").flatMap(PersistedStandingNextAction.init(rawValue:))
        else { return nil }
        let days = integer(object["days"]).flatMap { $0 > 0 ? $0 : nil }
        return PersistedStandingNextStep(action: action, days: days)
    }

    private static func integer(_ value: JSONValue?) -> Int? {
        switch value {
        case let .integer(number)?: Int(number)
        case let .number(number)? where number.rounded() == number: Int(number)
        default: nil
        }
    }
}

nonisolated struct StandingScreenModel: Equatable, Sendable {
    enum Form: Equatable, Sendable {
        case account
        case device
    }

    let form: Form
    let kind: PersistedStandingKind
    let sanctionID: String
    let titleKey: String
    let bodyKey: String
    let reasonKey: String
    let userNote: String?
    let endsAt: String?
    let nextStep: PersistedStandingNextStep?
    let nextStepKey: String?
    let actions: [PersistedStandingAction]

    init?(standing: PersistedAccountStanding?, block: RegistrationBlock?) {
        if let standing {
            let note = standing.userNote.trimmingCharacters(in: .whitespacesAndNewlines)
            form = .account
            kind = standing.kind
            sanctionID = standing.sanctionId
            titleKey = "accountStanding.account.\(standing.kind.rawValue).title"
            bodyKey = "accountStanding.account.\(standing.kind.rawValue).body"
            reasonKey = "account.reason.\(standing.reason.isEmpty ? "other" : standing.reason)"
            userNote = note.isEmpty ? nil : note
            endsAt = standing.endsAt
            nextStep = standing.nextStep
            nextStepKey = standing.nextStep.map { "accountStanding.nextStep.\($0.action.rawValue)" }
            actions = standing.actions
        } else if let block {
            form = .device
            kind = block.kind
            sanctionID = block.sanctionID
            titleKey = "accountStanding.device.\(block.kind.rawValue).title"
            bodyKey = "accountStanding.device.\(block.kind.rawValue).body"
            reasonKey = "account.reason.\(block.reason.isEmpty ? "other" : block.reason)"
            userNote = nil
            endsAt = block.endsAt
            nextStep = nil
            nextStepKey = nil
            actions = block.actions
        } else {
            return nil
        }
    }

    static let supportMessageMinimum = 10
    static let supportMessageMaximum = 2_000

    static func isValidSupportMessage(_ message: String) -> Bool {
        (supportMessageMinimum ... supportMessageMaximum).contains(message.normalizedWrittenText.count)
    }

    static func isPlausibleEmail(_ value: String) -> Bool {
        let email = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return (3 ... 254).contains(email.count) && email.wholeMatch(of: /[^\s@]+@[^\s@]+\.[^\s@]+/) != nil
    }
}

nonisolated final class AccountStandingSignals: Sendable {
    let stream: AsyncStream<AccountStandingSignal>
    private let continuation: AsyncStream<AccountStandingSignal>.Continuation

    init() {
        (stream, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(8))
    }

    func observe(_ error: BackendAPIError) {
        guard let signal = AccountStandingSignal(error) else { return }
        continuation.yield(signal)
    }
}
