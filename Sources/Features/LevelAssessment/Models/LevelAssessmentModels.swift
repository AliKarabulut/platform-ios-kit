import Foundation

nonisolated enum LevelAssessmentItemType: String, Codable, Sendable {
    case vocabulary
    case grammar
    case reading
}

nonisolated enum LevelAssessmentAttemptStatus: String, Codable, Sendable {
    case inProgress = "in_progress"
    case completed
    case abandoned
}

nonisolated enum LevelAssessmentResultUse: String, Codable, Sendable {
    case readingLevel = "reading_level"
    case assessedLevel = "assessed_level"
}

nonisolated struct LevelAssessmentOption: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let text: String
}

nonisolated struct LevelAssessmentItem: Codable, Equatable, Sendable {
    let position: Int
    let type: LevelAssessmentItemType
    let instructionKey: String
    let passage: String?
    let stem: String
    let options: [LevelAssessmentOption]
}

nonisolated struct LevelAssessmentLevel: Codable, Equatable, Sendable {
    let key: String
    let nameKey: String
    let descriptionKey: String
}

nonisolated struct LevelAssessment: Codable, Equatable, Sendable {
    let key: String
    let contentLanguage: String?
    let resultUse: LevelAssessmentResultUse
    let startLevel: String
    let levels: [LevelAssessmentLevel]
    let minItems: Int
    let maxItems: Int
}

nonisolated struct LevelAssessmentBreakdownRow: Codable, Equatable, Sendable {
    let levelKey: String
    let nameKey: String
    let answered: Int
    let correct: Int
    let probability: Double?
}

nonisolated struct LevelAssessmentResult: Codable, Equatable, Sendable {
    let levelKey: String
    let nameKey: String
    let descriptionKey: String
    let nearLevelKey: String?
    let nearNameKey: String?
    let answered: Int
    let correct: Int
    let breakdown: [LevelAssessmentBreakdownRow]
}

nonisolated struct LevelAssessmentAttempt: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let status: LevelAssessmentAttemptStatus
    let assessmentKey: String
    let language: String?
    let answered: Int
    let maxItems: Int
    let startedAt: String
    let completedAt: String?
    let item: LevelAssessmentItem?
    let result: LevelAssessmentResult?
}

nonisolated struct LevelAssessmentLatestResult: Codable, Equatable, Sendable {
    let attemptID: String
    let completedAt: String
    let levelKey: String
    let nameKey: String
    let descriptionKey: String
    let nearLevelKey: String?
    let nearNameKey: String?
    let answered: Int
    let correct: Int
    let breakdown: [LevelAssessmentBreakdownRow]

    private enum CodingKeys: String, CodingKey {
        case attemptID = "attemptId"
        case completedAt
        case levelKey
        case nameKey
        case descriptionKey
        case nearLevelKey
        case nearNameKey
        case answered
        case correct
        case breakdown
    }

    var result: LevelAssessmentResult {
        LevelAssessmentResult(
            levelKey: levelKey,
            nameKey: nameKey,
            descriptionKey: descriptionKey,
            nearLevelKey: nearLevelKey,
            nearNameKey: nearNameKey,
            answered: answered,
            correct: correct,
            breakdown: breakdown
        )
    }
}

nonisolated struct LevelAssessmentStatus: Codable, Equatable, Sendable {
    let available: Bool
    let assessment: LevelAssessment?
    let attemptsRemaining: Int
    let current: LevelAssessmentAttempt?
    let latestResult: LevelAssessmentLatestResult?
}

nonisolated enum LevelAssessmentFailure: Error, Equatable, Sendable {
    case network
    case attemptLimit
    case unavailable
    case invalidClaimedLevel
    case invalidAnswer
    case operationInProgress
    case unexpected
}
