import Foundation

@MainActor
final class LevelAssessmentStore: ObservableObject {
    enum Phase: Equatable {
        case idle
        case loading
        case unavailable
        case start
        case resume(LevelAssessmentAttempt)
        case question(LevelAssessmentAttempt)
        case result(attemptID: String, LevelAssessmentResult)
        case failed(LevelAssessmentFailure)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var status: LevelAssessmentStatus?
    @Published private(set) var selectedOptionID: String?
    @Published private(set) var answerFailure: LevelAssessmentFailure?
    @Published private(set) var isStarting = false
    @Published private(set) var isAnswering = false

    private let client: any LevelAssessmentClientProtocol
    var activity: ActivityReporter = .disabled
    var activitySource = "settings"
    private var operationTask: Task<Void, Never>?

    init(client: any LevelAssessmentClientProtocol) {
        self.client = client
    }

    deinit {
        operationTask?.cancel()
    }

    func load() async {
        guard operationTask == nil else { return }
        phase = .loading
        await perform { store in
            let status = try await store.client.status()
            try Task.checkCancellation()
            store.apply(status)
        }
    }

    func start(claimedLevel: String? = nil) async throws {
        guard operationTask == nil, !isStarting, !isAnswering else {
            throw LevelAssessmentFailure.operationInProgress
        }
        isStarting = true
        defer { isStarting = false }

        let claim = validClaim(claimedLevel)
        let resumed: Bool
        if case .resume = phase { resumed = true } else { resumed = false }
        let retake = !resumed && status?.latestResult != nil
        do {
            let attempt = try await runMutation { client in
                do {
                    return try await client.start(claimedLevel: claim)
                } catch let error as BackendAPIError
                    where error.code == "LEVEL_ASSESSMENT_CLAIMED_LEVEL_INVALID" && claim != nil
                {
                    return try await client.start(claimedLevel: nil)
                }
            }
            activity(.levelTestStart, [
                "source": .string(activitySource),
                "resumed": .bool(resumed),
                "retake": .bool(retake),
            ])
            apply(attempt)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let failure = Self.mapStart(error)
            phase = .failed(failure)
            reportError(failure, stage: "start")
            throw failure
        }
    }

    func selectOption(_ optionID: String) {
        guard case let .question(attempt) = phase,
              attempt.item?.options.contains(where: { $0.id == optionID }) == true,
              !isAnswering
        else { return }
        selectedOptionID = optionID
        answerFailure = nil
    }

    func submitAnswer() async throws {
        guard operationTask == nil, !isStarting, !isAnswering else {
            throw LevelAssessmentFailure.operationInProgress
        }
        guard case let .question(attempt) = phase,
              let item = attempt.item,
              let selectedOptionID
        else {
            throw LevelAssessmentFailure.invalidAnswer
        }

        isAnswering = true
        answerFailure = nil
        defer { isAnswering = false }
        do {
            let updated = try await runMutation { client in
                try await client.answer(
                    attemptID: attempt.id,
                    position: item.position,
                    optionID: selectedOptionID
                )
            }
            self.selectedOptionID = nil
            activity(.levelTestAnswer, ["position": .int(item.position), "max": .int(attempt.maxItems)])
            if updated.status == .completed, let result = updated.result {
                activity(.levelTestCompleted, [
                    "level": .string(result.levelKey),
                    "items": .int(updated.answered),
                    "correct": .int(result.correct),
                    "source": .string(activitySource),
                ])
            }
            apply(updated)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try await recoverAnswer(error, attemptID: attempt.id)
        }
    }

    func cancel() {
        operationTask?.cancel()
    }

    func reportAbandonIfInProgress() {
        guard case let .question(attempt) = phase else { return }
        activity(.levelTestAbandon, [
            "source": .string(activitySource),
            "answered": .int(attempt.answered),
            "max": .int(attempt.maxItems),
        ])
    }

    func reportResultApply(level: String) {
        activity(.levelTestResultApply, ["level": .string(level), "source": .string(activitySource)])
    }

    func reportResultDismiss() {
        activity(.levelTestResultDismiss, ["source": .string(activitySource)])
    }

    private func reportError(_ failure: LevelAssessmentFailure, stage: String) {
        let reason = switch failure {
        case .network: "network"
        case .attemptLimit: "attempt_limit"
        case .unavailable: "unavailable"
        case .invalidClaimedLevel: "invalid_claimed_level"
        case .invalidAnswer: "invalid_answer"
        case .operationInProgress: "operation_in_progress"
        case .unexpected: "unexpected"
        }
        activity(.levelTestError, ["stage": .string(stage), "reason": .string(reason)])
    }

    private func perform(
        _ work: @escaping @MainActor (LevelAssessmentStore) async throws -> Void
    ) async {
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                try await work(self)
            } catch is CancellationError {
                return
            } catch {
                let failure = Self.mapGeneral(error)
                phase = .failed(failure)
                reportError(failure, stage: "load")
            }
        }
        operationTask = task
        await task.value
        operationTask = nil
    }

    private func runMutation<Value: Sendable>(
        _ work: @escaping @Sendable (any LevelAssessmentClientProtocol) async throws -> Value
    ) async throws -> Value {
        let task = Task { [client] in
            try await work(client)
        }
        operationTask = Task {
            await withTaskCancellationHandler {
                _ = try? await task.value
            } onCancel: {
                task.cancel()
            }
        }
        defer { operationTask = nil }
        do {
            let value = try await task.value
            try Task.checkCancellation()
            return value
        } catch is CancellationError {
            task.cancel()
            throw CancellationError()
        }
    }

    private func recoverAnswer(_ error: Error, attemptID: String) async throws {
        if let backend = error as? BackendAPIError {
            let refetchCodes = [
                "LEVEL_ASSESSMENT_ITEM_NOT_CURRENT",
                "LEVEL_ASSESSMENT_ANSWER_LOCKED",
                "LEVEL_ASSESSMENT_ATTEMPT_CLOSED",
                "LEVEL_ASSESSMENT_OPTION_INVALID"
            ]
            if refetchCodes.contains(backend.code) {
                let attempt = try await client.attempt(id: attemptID)
                try Task.checkCancellation()
                selectedOptionID = nil
                apply(attempt)
                return
            }
            if backend.code == "LEVEL_ASSESSMENT_NOT_FOUND" {
                let status = try await client.status()
                try Task.checkCancellation()
                selectedOptionID = nil
                apply(status)
                return
            }
        }

        let failure = Self.mapGeneral(error)
        answerFailure = failure
        reportError(failure, stage: "answer")
        throw failure
    }

    private func validClaim(_ claimedLevel: String?) -> String? {
        guard let claimed = claimedLevel?.trimmingCharacters(in: .whitespacesAndNewlines),
              !claimed.isEmpty
        else { return nil }
        guard let assessment = status?.assessment else { return claimed }
        return assessment.levels.contains(where: { $0.key == claimed }) ? claimed : nil
    }

    private func apply(_ status: LevelAssessmentStatus) {
        self.status = status
        if !status.available {
            phase = .unavailable
        } else if let current = status.current,
                  current.status == .inProgress,
                  current.item != nil
        {
            phase = .resume(current)
        } else if status.attemptsRemaining <= 0, let latest = status.latestResult {
            phase = .result(attemptID: latest.attemptID, latest.result)
        } else {
            phase = .start
        }
    }

    private func apply(_ attempt: LevelAssessmentAttempt) {
        if attempt.status == .inProgress, attempt.item != nil {
            phase = .question(attempt)
        } else if attempt.status == .completed, let result = attempt.result {
            phase = .result(attemptID: attempt.id, result)
        } else {
            phase = .loading
            Task { [weak self] in await self?.load() }
        }
    }

    nonisolated private static func mapStart(_ error: Error) -> LevelAssessmentFailure {
        guard let backend = error as? BackendAPIError else { return mapGeneral(error) }
        switch backend.code {
        case "LEVEL_ASSESSMENT_ATTEMPT_LIMIT": return .attemptLimit
        case "LEVEL_ASSESSMENT_UNAVAILABLE": return .unavailable
        case "LEVEL_ASSESSMENT_CLAIMED_LEVEL_INVALID": return .invalidClaimedLevel
        default: return mapGeneral(error)
        }
    }

    nonisolated private static func mapGeneral(_ error: Error) -> LevelAssessmentFailure {
        if let failure = error as? LevelAssessmentFailure { return failure }
        if error is APIClientError || error is URLError { return .network }
        return .unexpected
    }
}
