import Foundation

nonisolated enum OnboardingStep: String, Codable, CaseIterable, Sendable {
    case level = "reading_level"
    case dailyGoal = "daily_goal"
    case translationLanguage = "translation_language"
    case narrationVoice = "narration_voice"
}

nonisolated struct OnboardingStepConfiguration: Codable, Equatable, Sendable {
    let step: OnboardingStep
    let isRequired: Bool

    private enum CodingKeys: String, CodingKey {
        case key
        case required
    }

    init(step: OnboardingStep, isRequired: Bool) {
        self.step = step
        self.isRequired = isRequired
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        step = try container.decode(OnboardingStep.self, forKey: .key)
        isRequired = try container.decode(Bool.self, forKey: .required)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(step, forKey: .key)
        try container.encode(isRequired, forKey: .required)
    }
}

nonisolated enum ReadingLevelSource: String, Codable, Sendable {
    case selfAssessment = "self_assessment"
    case levelAssessment = "level_assessment"
}

nonisolated enum NarrationVoice: String, Codable, CaseIterable, Sendable {
    case female
    case male
}

nonisolated struct OnboardingDraft: Codable, Equatable, Sendable {
    static let schemaVersion = 1

    var readingLevel: String?
    var readingLevelSource: ReadingLevelSource
    var dailyGoalMinutes: Int
    var levelAssessmentAttemptID: String?
    var translationLanguage: String?
    var hasInitializedTranslationLanguage: Bool
    var narrationVoice: NarrationVoice

    init(
        readingLevel: String? = nil,
        readingLevelSource: ReadingLevelSource = .selfAssessment,
        dailyGoalMinutes: Int = 10,
        levelAssessmentAttemptID: String? = nil,
        translationLanguage: String? = nil,
        hasInitializedTranslationLanguage: Bool? = nil,
        narrationVoice: NarrationVoice = .female
    ) {
        self.readingLevel = readingLevel
        self.readingLevelSource = readingLevelSource
        self.dailyGoalMinutes = dailyGoalMinutes
        self.levelAssessmentAttemptID = levelAssessmentAttemptID
        self.translationLanguage = translationLanguage
        self.hasInitializedTranslationLanguage = hasInitializedTranslationLanguage
            ?? (translationLanguage != nil)
        self.narrationVoice = narrationVoice
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case readingLevel
        case readingLevelSource
        case dailyGoalMinutes
        case levelAssessmentAttemptID = "levelAssessmentAttemptId"
        case translationLanguage
        case narrationVoice
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(Int.self, forKey: .schemaVersion) == Self.schemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Unsupported onboarding draft schema."
            )
        }
        readingLevel = try container.decodeIfPresent(String.self, forKey: .readingLevel)
        readingLevelSource = try container.decode(ReadingLevelSource.self, forKey: .readingLevelSource)
        dailyGoalMinutes = try container.decode(Int.self, forKey: .dailyGoalMinutes)
        levelAssessmentAttemptID = try container.decodeIfPresent(String.self, forKey: .levelAssessmentAttemptID)
        hasInitializedTranslationLanguage = container.contains(.translationLanguage)
        translationLanguage = try container.decodeIfPresent(String.self, forKey: .translationLanguage)
        narrationVoice = try container.decodeIfPresent(NarrationVoice.self, forKey: .narrationVoice) ?? .female
        guard isValid else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Invalid onboarding draft."
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.schemaVersion, forKey: .schemaVersion)
        try container.encodeIfPresent(readingLevel, forKey: .readingLevel)
        try container.encode(readingLevelSource, forKey: .readingLevelSource)
        try container.encode(dailyGoalMinutes, forKey: .dailyGoalMinutes)
        try container.encodeIfPresent(levelAssessmentAttemptID, forKey: .levelAssessmentAttemptID)
        if hasInitializedTranslationLanguage {
            try container.encode(translationLanguage, forKey: .translationLanguage)
        }
        try container.encode(narrationVoice, forKey: .narrationVoice)
    }

    var isValid: Bool {
        (readingLevel == nil || !(readingLevel?.isEmpty ?? true))
            && (1 ... 240).contains(dailyGoalMinutes)
            && (translationLanguage == nil || Self.isTranslationLanguageCode(translationLanguage))
            && (readingLevelSource == .levelAssessment || levelAssessmentAttemptID == nil)
    }

    static func isTranslationLanguageCode(_ value: String?) -> Bool {
        guard let value else { return false }
        return value.range(of: "^[a-z]{2}$", options: .regularExpression) != nil
    }
}

nonisolated struct OnboardingOptions: Decodable, Equatable, Sendable {
    let steps: [OnboardingStepConfiguration]
    let levels: [String]
    let dailyGoalMinutes: [Int]

    init(steps: [OnboardingStepConfiguration], levels: [String], dailyGoalMinutes: [Int]) {
        self.steps = steps
        self.levels = levels
        self.dailyGoalMinutes = dailyGoalMinutes
    }
}

nonisolated struct LevelScaleItem: Decodable, Equatable, Identifiable, Sendable {
    let key: String
    let rank: Int
    let nameKey: String
    let descriptionKey: String

    var id: String { key }
}

nonisolated struct TranslationLanguage: Decodable, Equatable, Identifiable, Sendable {
    let code: String
    let name: String
    let nativeName: String
    let popular: Bool

    var id: String { code }
}

nonisolated struct OffsetPagination: Decodable, Equatable, Sendable {
    let page: Int
    let limit: Int
    let total: Int
    let pages: Int
    let hasNext: Bool
    let hasPrev: Bool
}

nonisolated struct TranslationLanguagesPage: Decodable, Equatable, Sendable {
    let items: [TranslationLanguage]
    let pagination: OffsetPagination
}

nonisolated struct OnboardingPreferences: Decodable, Equatable, Sendable {
    let schemaVersion: Int
    let readingLevel: String?
    let readingLevelSource: ReadingLevelSource
    let dailyGoalMinutes: Int
    let appLocale: String
    let deviceLocale: String
    let timezone: String?
    let levelAssessmentAttemptID: String?
    let translationLanguage: String?
    let narrationVoice: NarrationVoice
    let updatedAt: String

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case readingLevel
        case readingLevelSource
        case dailyGoalMinutes
        case appLocale
        case deviceLocale
        case timezone
        case levelAssessmentAttemptID = "levelAssessmentAttemptId"
        case translationLanguage
        case narrationVoice
        case updatedAt
    }
}

nonisolated struct OnboardingCompletion: Decodable, Equatable, Sendable {
    let onboardingCompleted: Bool
    let onboardingCompletedAt: String
    let preferences: OnboardingPreferences
}

nonisolated struct OnboardingSubmissionContext: Equatable, Sendable {
    let appLocale: String
    let deviceLocale: String
    let timezone: String?

    init(
        appLocale: String,
        deviceLocale: String = DeviceLanguage.identifier.replacingOccurrences(of: "_", with: "-"),
        timezone: String? = DeviceTimezone.current
    ) {
        self.appLocale = Locale(identifier: appLocale).language.languageCode?.identifier.lowercased() ?? "en"
        self.deviceLocale = deviceLocale
        self.timezone = DeviceTimezone.canonicalIdentifier(timezone)
    }
}

nonisolated enum OnboardingFailure: Error, Equatable, Sendable {
    case readingLevelRequired
    case levelAssessmentAttemptRequired
    case invalidDailyGoal
    case translationLanguageRequired
    case translationLanguageUnavailable
    case translationLanguageIsReadingLanguage
    case levelUnavailable
    case assessmentInvalid
    case alreadyCompleted
    case validation
    case network
    case unexpected
}
