import Foundation

nonisolated enum SupportTopic: String, Codable, CaseIterable, Sendable {
    case contact, bug, billing, other, request
    case accountStanding = "account_standing"
}

nonisolated enum SupportRequestKind: String, Codable, CaseIterable, Sendable {
    case readingTopic = "reading_topic"
    case book, feature, other
}

nonisolated enum SupportRequestState: String, Codable, Sendable {
    case received
    case inReview = "in_review"
    case added, closed
}

nonisolated struct SupportFAQItem: Codable, Equatable, Identifiable, Sendable {
    var id: String { slug }
    let slug: String
    let locale: String
    let position: Int
    let question: String
    let answer: String
}

nonisolated struct SupportRequestItem: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let requestKind: SupportRequestKind
    let message: String
    let state: SupportRequestState
    let reply: String?
    let createdAt: String
    let updatedAt: String
}

nonisolated struct SupportRequestPage: Equatable, Sendable {
    let items: [SupportRequestItem]
    let nextCursor: String?
    let hasMore: Bool
}

nonisolated struct SupportTicketDraft: Equatable, Sendable {
    static let requestMinimumLength = 3
    static let ticketMinimumLength = 10
    static let maximumLength = 2_000

    let topic: SupportTopic
    let requestKind: SupportRequestKind?
    let message: String
    let appVersion: String
    let diagnosticsSurface: String?

    var normalizedMessage: String { message.normalizedWrittenText }
    var isValid: Bool {
        let length = normalizedMessage.unicodeScalars.count
        let minimum = topic == .request ? Self.requestMinimumLength : Self.ticketMinimumLength
        return (minimum ... Self.maximumLength).contains(length)
            && ((topic == .request) == (requestKind != nil))
    }
}

nonisolated struct SupportTicketReceipt: Codable, Equatable, Sendable {
    let ticketID: String
    let status: String
    let createdAt: String

    private enum CodingKeys: String, CodingKey {
        case status, createdAt
        case ticketID = "ticketId"
    }
}

nonisolated enum SupportAttachmentKind: String, Codable, Sendable {
    case image, video, document
}

nonisolated enum SupportMessageAuthor: String, Codable, Sendable {
    case user, agent, requester, system
}

nonisolated struct SupportAttachment: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let kind: SupportAttachmentKind
    let url: URL
    let fileName: String
    let contentType: String
    let sizeBytes: Int
    let width: Int?
    let height: Int?
    let durationMs: Int?
    let createdAt: String
}

nonisolated struct SupportMessage: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let authorType: SupportMessageAuthor
    let body: String?
    let createdAt: String
    let attachments: [SupportAttachment]
}

nonisolated struct SupportConversationSummary: Codable, Equatable, Identifiable, Sendable {
    struct LastMessage: Codable, Equatable, Sendable {
        let body: String?
        let authorType: SupportMessageAuthor
    }

    let id: String
    let topic: SupportTopic
    let requestKind: SupportRequestKind?
    let status: String
    let resolution: String?
    let lastMessageAt: String
    let createdAt: String
    let updatedAt: String
    let messageCount: Int
    let unreadCount: Int
    let lastMessage: LastMessage?
}

nonisolated struct SupportConversationPage: Equatable, Sendable {
    let items: [SupportConversationSummary]
    let nextCursor: String?
    let hasMore: Bool
}

nonisolated struct SupportConversationDetail: Codable, Equatable, Sendable {
    struct Ticket: Codable, Equatable, Sendable {
        let id: String
        let topic: SupportTopic
        let requestKind: SupportRequestKind?
        let status: String
        let resolution: String?
        let lastMessageAt: String
        let createdAt: String
        let updatedAt: String
    }

    struct Pagination: Codable, Equatable, Sendable {
        let hasMore: Bool
        let beforeMessageID: String?

        private enum CodingKeys: String, CodingKey {
            case hasMore
            case beforeMessageID = "beforeMessageId"
        }
    }

    let ticket: Ticket
    let messages: [SupportMessage]
    let pagination: Pagination
}

nonisolated struct SupportMessagePage: Codable, Equatable, Sendable {
    let items: [SupportMessage]
    let pagination: SupportConversationDetail.Pagination
}

nonisolated struct SupportUnreadState: Codable, Equatable, Sendable {
    let unreadCount: Int
}

nonisolated struct SupportUploadedAttachment: Codable, Equatable, Sendable {
    let attachment: SupportAttachment
}

nonisolated struct SupportMessageReceipt: Codable, Equatable, Sendable {
    let ticketID: String
    let message: SupportMessage

    private enum CodingKeys: String, CodingKey {
        case message
        case ticketID = "ticketId"
    }
}

nonisolated struct RequestBoxState: Codable, Equatable, Sendable {
    let showCard: Bool
}

nonisolated enum SupportValidationError: Error, Equatable, Sendable {
    case invalidTicket
}

nonisolated enum ReportTargetType: String, Codable, CaseIterable, Sendable {
    case reading, book
    case quizQuestion = "quiz_question"
    case translation
    case dictionaryEntry = "dictionary_entry"
    case user
    /// A published vocabulary item (no location, no selection).
    case vocabularyItem = "vocabulary_item"
}

nonisolated struct ReportLocation: Codable, Equatable, Sendable {
    let page: Int?
    let paragraphIndex: Int?
    let questionID: String?

    init(page: Int? = nil, paragraphIndex: Int? = nil, questionID: String? = nil) {
        self.page = page
        self.paragraphIndex = paragraphIndex
        self.questionID = questionID
    }
}

nonisolated struct ReportSelection: Codable, Equatable, Sendable {
    let text: String
    let translation: String?
    let sourceLanguage: String?
    let targetLanguage: String?
}

nonisolated struct ReportTarget: Equatable, Sendable {
    let type: ReportTargetType
    let id: String
    let location: ReportLocation?
    let selection: ReportSelection?

    init(type: ReportTargetType, id: String, location: ReportLocation? = nil, selection: ReportSelection? = nil) {
        self.type = type
        self.id = id
        self.location = location
        self.selection = selection
    }
}

nonisolated struct ReportReason: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String { key }
    let key: String
    let messageRequired: Bool
}

nonisolated struct ReportReasons: Codable, Equatable, Sendable {
    let targetType: ReportTargetType
    let reasons: [ReportReason]
}

nonisolated struct CreateReportReceipt: Codable, Equatable, Sendable {
    let reportID: String
    let status: String
    let duplicate: Bool
    let createdAt: String

    private enum CodingKeys: String, CodingKey {
        case status, duplicate, createdAt
        case reportID = "reportId"
    }
}

nonisolated struct CreateReportRequest: Codable, Equatable, Sendable {
    let targetType: ReportTargetType
    let targetID: String
    let location: ReportLocation?
    let reason: String
    let message: String?
    let selection: ReportSelection?
}

/// A game seat is public within a match; the player's private account ID stays on the server.
nonisolated struct GameParticipantReportTarget: Equatable, Sendable {
    let matchID: String
    let seat: Int
}

nonisolated struct CreateGameParticipantReportRequest: Codable, Equatable, Sendable {
    let matchID: String
    let seat: Int
    let reason: String
    let message: String?

    private enum CodingKeys: String, CodingKey {
        case matchID = "matchId"
        case seat, reason, message
    }
}

nonisolated enum ReportRequestRules {
    static let messageMaximumLength = 1_000
    static let selectionMaximumLength = 5_000
    static let translationMaximumLength = 20_000

    static func makeRequest(target: ReportTarget, reason: ReportReason, message: String) throws -> CreateReportRequest {
        let normalizedMessage = try normalizeMessage(message, reason: reason)
        guard !target.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw SupportValidationError.invalidTicket }

        let location = validLocation(target.location, for: target.type)
        let selection = validSelection(target.selection, for: target.type)
        guard target.type != .translation || selection != nil else {
            throw SupportValidationError.invalidTicket
        }
        return CreateReportRequest(
            targetType: target.type,
            targetID: target.id,
            location: location,
            reason: reason.key,
            message: normalizedMessage,
            selection: selection
        )
    }

    static func makeGameParticipantRequest(
        target: GameParticipantReportTarget, reason: ReportReason, message: String
    ) throws -> CreateGameParticipantReportRequest {
        guard UUID(uuidString: target.matchID) != nil, (0...7).contains(target.seat) else {
            throw SupportValidationError.invalidTicket
        }
        return CreateGameParticipantReportRequest(
            matchID: target.matchID, seat: target.seat, reason: reason.key,
            message: try normalizeMessage(message, reason: reason)
        )
    }

    private static func normalizeMessage(_ message: String, reason: ReportReason) throws -> String? {
        let normalized = message.trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
        guard normalized.unicodeScalars.count <= messageMaximumLength,
              !reason.messageRequired || !normalized.isEmpty
        else { throw SupportValidationError.invalidTicket }
        return normalized.isEmpty ? nil : normalized
    }

    private static func validLocation(_ input: ReportLocation?, for type: ReportTargetType) -> ReportLocation? {
        guard let input else { return nil }
        let page = [.book, .translation].contains(type) && (input.page ?? 0) >= 1 ? input.page : nil
        let paragraph = [.reading, .book, .translation].contains(type) && (input.paragraphIndex ?? -1) >= 0
            ? input.paragraphIndex : nil
        let question = type == .quizQuestion && input.questionID?.isEmpty == false ? input.questionID : nil
        guard page != nil || paragraph != nil || question != nil else { return nil }
        return ReportLocation(page: page, paragraphIndex: paragraph, questionID: question)
    }

    private static func validSelection(_ input: ReportSelection?, for type: ReportTargetType) -> ReportSelection? {
        guard type == .translation, let input else { return nil }
        let text = truncate(input.text.normalizedWrittenText, at: selectionMaximumLength)
        guard !text.isEmpty else { return nil }
        let shown = truncate(input.translation?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", at: translationMaximumLength)
        return ReportSelection(
            text: text,
            translation: shown.isEmpty ? nil : shown,
            sourceLanguage: input.sourceLanguage?.nilIfBlank,
            targetLanguage: input.targetLanguage?.nilIfBlank
        )
    }

    private static func truncate(_ value: String, at limit: Int) -> String {
        String(String.UnicodeScalarView(value.unicodeScalars.prefix(limit)))
    }
}

private nonisolated extension String {
    var nilIfBlank: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

nonisolated struct AppVersionStatus: Decodable, Equatable, Sendable {
    let latestVersion: String
    let forceUpdate: Bool
}
