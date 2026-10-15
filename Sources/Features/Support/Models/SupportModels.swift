import Foundation

nonisolated enum SupportTopic: String, Codable, CaseIterable, Sendable {
    case contact, bug, billing, other, request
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

nonisolated enum ReportRequestRules {
    static let messageMaximumLength = 1_000
    static let selectionMaximumLength = 5_000
    static let translationMaximumLength = 20_000

    static func makeRequest(target: ReportTarget, reason: ReportReason, message: String) throws -> CreateReportRequest {
        let normalizedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
        guard normalizedMessage.unicodeScalars.count <= messageMaximumLength,
              !reason.messageRequired || !normalizedMessage.isEmpty,
              !target.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
            message: normalizedMessage.isEmpty ? nil : normalizedMessage,
            selection: selection
        )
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
