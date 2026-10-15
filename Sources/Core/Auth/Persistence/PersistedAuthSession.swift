import Foundation

nonisolated enum PersistedAuthProvider: String, Codable, Equatable, Sendable {
    case apple
    case google
}

nonisolated enum PersistedAccountKind: String, Codable, Equatable, Sendable {
    case guest
    case registered
}

nonisolated enum PersistedReadingLevelSource: String, Codable, Equatable, Sendable {
    case selfAssessment = "self_assessment"
    case levelAssessment = "level_assessment"
}

nonisolated enum PersistedNarrationVoice: String, Codable, Equatable, Sendable {
    case female
    case male
}

nonisolated struct PersistedOnboardingPreferences: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let readingLevel: String?
    let readingLevelSource: PersistedReadingLevelSource
    let dailyGoalMinutes: Int
    let levelAssessmentAttemptId: String?
    let translationLanguage: String?
    let narrationVoice: PersistedNarrationVoice?
    let appLocale: String
    let deviceLocale: String
    let timezone: String?
    let completedAt: String
}

nonisolated enum PersistedStandingKind: String, Codable, Equatable, Sendable {
    case warning
    case suspended
    case banned
}

nonisolated enum PersistedStandingAction: String, Codable, Equatable, Sendable {
    case acknowledge
    case support
    case deleteAccount = "delete_account"
    case manageSubscription = "manage_subscription"
    case signOut = "sign_out"
}

nonisolated enum PersistedStandingNextAction: String, Codable, Equatable, Sendable {
    case warning
    case suspension
    case ban
}

nonisolated struct PersistedStandingStrike: Codable, Equatable, Sendable {
    let number: Int
    let ofReason: String
}

nonisolated struct PersistedStandingNextStep: Codable, Equatable, Sendable {
    let action: PersistedStandingNextAction
    let days: Int?
}

nonisolated struct PersistedAccountStanding: Codable, Equatable, Sendable {
    let kind: PersistedStandingKind
    let sanctionId: String
    let reason: String
    let userNote: String
    let issuedAt: String?
    let endsAt: String?
    let strike: PersistedStandingStrike?
    let nextStep: PersistedStandingNextStep?
    let actions: [PersistedStandingAction]
}

nonisolated extension PersistedAccountStanding {
    private enum CodingKeys: String, CodingKey {
        case kind, sanctionId, reason, userNote, issuedAt, endsAt, strike, nextStep, actions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            kind: try container.decode(PersistedStandingKind.self, forKey: .kind),
            sanctionId: try container.decode(String.self, forKey: .sanctionId),
            reason: try container.decodeIfPresent(String.self, forKey: .reason) ?? "",
            userNote: try container.decodeIfPresent(String.self, forKey: .userNote) ?? "",
            issuedAt: try container.decodeIfPresent(String.self, forKey: .issuedAt),
            endsAt: try container.decodeIfPresent(String.self, forKey: .endsAt),
            strike: try container.decodeIfPresent(PersistedStandingStrike.self, forKey: .strike),
            nextStep: try container.decodeIfPresent(PersistedStandingNextStep.self, forKey: .nextStep),
            actions: (try container.decodeIfPresent([String].self, forKey: .actions) ?? [])
                .compactMap(PersistedStandingAction.init(rawValue:))
        )
    }
}

nonisolated struct PersistedAuthUser: Codable, Equatable, Sendable {
    let id: String
    let kind: PersistedAccountKind
    let registeredAt: String?
    let name: String
    let username: String?
    let email: String?
    let avatarUrl: String?
    let providers: [PersistedAuthProvider]
    let locale: String
    let timezone: String?
    let onboardingCompleted: Bool
    let onboardingCompletedAt: String?
    let preferences: PersistedOnboardingPreferences?

    init(
        id: String,
        kind: PersistedAccountKind,
        registeredAt: String?,
        name: String,
        username: String?,
        email: String?,
        avatarUrl: String?,
        providers: [PersistedAuthProvider],
        locale: String,
        timezone: String?,
        onboardingCompleted: Bool,
        onboardingCompletedAt: String?,
        preferences: PersistedOnboardingPreferences?
    ) {
        self.id = id
        self.kind = kind
        self.registeredAt = registeredAt
        self.name = name
        self.username = username
        self.email = email
        self.avatarUrl = avatarUrl
        self.providers = providers
        self.locale = locale
        self.timezone = timezone
        self.onboardingCompleted = onboardingCompleted
        self.onboardingCompletedAt = onboardingCompletedAt
        self.preferences = preferences
    }
}

nonisolated struct PersistedAuthSession: Codable, Equatable, Sendable {
    let accessToken: String
    let accessTokenExpiresAt: String?
    let refreshToken: String
    let refreshTokenExpiresAt: String?
    let deviceId: String
    let user: PersistedAuthUser
    let standing: PersistedAccountStanding?

    init(
        accessToken: String,
        accessTokenExpiresAt: String?,
        refreshToken: String,
        refreshTokenExpiresAt: String?,
        deviceId: String,
        user: PersistedAuthUser,
        standing: PersistedAccountStanding?
    ) {
        self.accessToken = accessToken
        self.accessTokenExpiresAt = accessTokenExpiresAt
        self.refreshToken = refreshToken
        self.refreshTokenExpiresAt = refreshTokenExpiresAt
        self.deviceId = deviceId
        self.user = user
        self.standing = standing
    }
}
