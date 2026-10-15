import Foundation

nonisolated protocol OnboardingClientProtocol: Sendable {
    func options() async throws -> OnboardingOptions
    func levelScale() async throws -> [LevelScaleItem]
    func translationLanguages(page: Int, query: String?) async throws -> TranslationLanguagesPage
    func complete(draft: OnboardingDraft, context: OnboardingSubmissionContext) async throws -> OnboardingCompletion
}

nonisolated final class OnboardingClient: OnboardingClientProtocol, Sendable {
    private let apiClient: APIClient

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func options() async throws -> OnboardingOptions {
        try await apiClient.send(
            APIRequest(endpoint: APIEndpoint(path: "/onboarding/options"))
        )
    }

    func levelScale() async throws -> [LevelScaleItem] {
        let response: LevelScaleResponse = try await apiClient.send(
            APIRequest(endpoint: APIEndpoint(path: "/levels"))
        )
        return response.items.sorted {
            if $0.rank == $1.rank { return $0.key < $1.key }
            return $0.rank < $1.rank
        }
    }

    func translationLanguages(
        page: Int,
        query: String?
    ) async throws -> TranslationLanguagesPage {
        let normalizedQuery = query?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(64)
        var queryItems = [
            APIQueryItem("page", String(max(1, page))),
            APIQueryItem("limit", "50")
        ]
        if let normalizedQuery, !normalizedQuery.isEmpty {
            queryItems.append(APIQueryItem("q", String(normalizedQuery)))
        }
        return try await apiClient.send(
            APIRequest(
                endpoint: APIEndpoint(
                    path: "/translation/languages",
                    query: queryItems
                )
            )
        )
    }

    func complete(
        draft: OnboardingDraft,
        context: OnboardingSubmissionContext
    ) async throws -> OnboardingCompletion {
        guard let readingLevel = draft.readingLevel, !readingLevel.isEmpty else {
            throw OnboardingFailure.readingLevelRequired
        }
        guard (1 ... 240).contains(draft.dailyGoalMinutes) else {
            throw OnboardingFailure.invalidDailyGoal
        }
        if draft.readingLevelSource == .levelAssessment,
           draft.levelAssessmentAttemptID?.isEmpty != false
        {
            throw OnboardingFailure.levelAssessmentAttemptRequired
        }

        let body = CompleteOnboardingRequest(
            schemaVersion: OnboardingDraft.schemaVersion,
            readingLevel: readingLevel,
            readingLevelSource: draft.readingLevelSource,
            dailyGoalMinutes: draft.dailyGoalMinutes,
            appLocale: context.appLocale,
            deviceLocale: context.deviceLocale,
            timezone: context.timezone,
            levelAssessmentAttemptID: draft.readingLevelSource == .levelAssessment
                ? draft.levelAssessmentAttemptID
                : nil,
            translationLanguage: draft.translationLanguage,
            narrationVoice: draft.narrationVoice
        )

        do {
            return try await apiClient.send(
                APIRequest(
                    endpoint: APIEndpoint(.post, path: "/users/me/onboarding"),
                    body: body
                )
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as BackendAPIError {
            throw Self.map(error)
        } catch is APIClientError {
            throw OnboardingFailure.network
        } catch let failure as OnboardingFailure {
            throw failure
        } catch {
            throw OnboardingFailure.unexpected
        }
    }

    private static func map(_ error: BackendAPIError) -> OnboardingFailure {
        switch error.code {
        case "TRANSLATION_LANGUAGE_UNAVAILABLE":
            return .translationLanguageUnavailable
        case "TRANSLATION_LANGUAGE_IS_READING_LANGUAGE":
            return .translationLanguageIsReadingLanguage
        case "LEVEL_SCALE_MISSING", "ONBOARDING_STEP_UNAVAILABLE":
            return .levelUnavailable
        case "LEVEL_ASSESSMENT_REQUIRED":
            return .levelAssessmentAttemptRequired
        case "LEVEL_ASSESSMENT_INCOMPLETE",
             "LEVEL_ASSESSMENT_LANGUAGE_MISMATCH",
             "LEVEL_ASSESSMENT_LEVEL_MISMATCH",
             "LEVEL_ASSESSMENT_NOT_ALLOWED",
             "LEVEL_ASSESSMENT_NOT_FOUND",
             "LEVEL_ASSESSMENT_NOT_READING_LEVEL":
            return .assessmentInvalid
        case "ONBOARDING_ALREADY_COMPLETED",
             "ONBOARDING_ALREADY_COMPLETED_DIFFERENTLY":
            return .alreadyCompleted
        case "VALIDATION_ERROR", "ONBOARDING_STEP_REQUIRED":
            return .validation
        default:
            return .unexpected
        }
    }
}

private nonisolated struct LevelScaleResponse: Decodable, Sendable {
    let items: [LevelScaleItem]
}

private nonisolated struct CompleteOnboardingRequest: Encodable, Sendable {
    let schemaVersion: Int
    let readingLevel: String
    let readingLevelSource: ReadingLevelSource
    let dailyGoalMinutes: Int
    let appLocale: String
    let deviceLocale: String
    let timezone: String?
    let levelAssessmentAttemptID: String?
    let translationLanguage: String?
    let narrationVoice: NarrationVoice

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
    }
}
