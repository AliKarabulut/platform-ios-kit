import Foundation

nonisolated protocol LevelAssessmentClientProtocol: Sendable {
    func status() async throws -> LevelAssessmentStatus
    func start(claimedLevel: String?) async throws -> LevelAssessmentAttempt
    func attempt(id: String) async throws -> LevelAssessmentAttempt
    func answer(attemptID: String, position: Int, optionID: String) async throws -> LevelAssessmentAttempt
}

nonisolated final class LevelAssessmentClient: LevelAssessmentClientProtocol, Sendable {
    private let apiClient: APIClient

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func status() async throws -> LevelAssessmentStatus {
        try await apiClient.send(
            APIRequest(endpoint: APIEndpoint(path: "/level-assessment"))
        )
    }

    func start(claimedLevel: String?) async throws -> LevelAssessmentAttempt {
        let endpoint = APIEndpoint<LevelAssessmentAttempt>(.post, path: "/level-assessment/attempts")
        let normalized = claimedLevel?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let normalized, !normalized.isEmpty {
            return try await apiClient.send(
                APIRequest(endpoint: endpoint, body: StartRequest(claimedLevel: normalized))
            )
        }
        return try await apiClient.send(APIRequest(endpoint: endpoint))
    }

    func attempt(id: String) async throws -> LevelAssessmentAttempt {
        try await apiClient.send(
            APIRequest(endpoint: APIEndpoint(path: "/level-assessment/attempts/\(id)"))
        )
    }

    func answer(
        attemptID: String,
        position: Int,
        optionID: String
    ) async throws -> LevelAssessmentAttempt {
        try await apiClient.send(
            APIRequest(
                endpoint: APIEndpoint(
                    .post,
                    path: "/level-assessment/attempts/\(attemptID)/answers"
                ),
                body: AnswerRequest(position: position, optionID: optionID)
            )
        )
    }
}

private nonisolated struct StartRequest: Encodable, Sendable {
    let claimedLevel: String
}

private nonisolated struct AnswerRequest: Encodable, Sendable {
    let position: Int
    let optionID: String
}
