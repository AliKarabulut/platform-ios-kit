import Foundation

nonisolated enum TextTranslationOperation: String, Encodable, Equatable, Sendable {
    case lexical
    case plain
}

nonisolated struct TextTranslationClient: Sendable {
    let apiClient: APIClient
    /// Hosts opt in. Existing hosts keep the backend's legacy AI behavior.
    var usesExplicitOperation = false

    func translate(
        selection: AppTextSelection, sourceLanguage: String, targetLanguage: String?, readingID: String? = nil
    ) async throws -> TextTranslation {
        struct Body: Encodable, Sendable {
            let operation: TextTranslationOperation?
            let text: String
            let sourceLanguage: String
            let targetLanguage: String?
            let contextSentence: String?
            let readingID: String?
        }
        // The route accepts at most 2,000 context characters; do not truncate the selected text.
        let context = selection.contextSentence
        return try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.post, path: "/translation"),
            body: Body(
                operation: usesExplicitOperation ? selection.translationOperation : nil,
                text: selection.text, sourceLanguage: sourceLanguage, targetLanguage: targetLanguage,
                contextSentence: context.count <= 2_000 ? context : nil, readingID: readingID
            )
        ))
    }
}

/// One presentation generation owns its request. Dismissal/replacement fences late responses,
/// including transports that do not cooperate with cancellation. Hosts dismiss on identity changes.
@MainActor
final class TextTranslationStore: ObservableObject {
    @Published private(set) var selection: AppTextSelection?
    @Published private(set) var translation: TextTranslation?
    @Published private(set) var isLoading = false
    @Published private(set) var error: (any Error)?
    var activity: ActivityReporter = .disabled
    private var generation = 0
    private var request: Task<Void, Never>?

    func select(
        _ selection: AppTextSelection, client: TextTranslationClient?, sourceLanguage: String, targetLanguage: String
    ) {
        dismiss()
        self.selection = selection
        load(client: client, sourceLanguage: sourceLanguage, targetLanguage: targetLanguage)
    }

    func load(client: TextTranslationClient?, sourceLanguage: String, targetLanguage: String) {
        guard let selection, !isLoading else { return }
        let activity = activity
        if error != nil { activity(.translationRetry, ["source": .string("selection")]) }
        generation += 1
        let current = generation
        isLoading = true
        error = nil
        request = Task { [weak self] in
            do {
                guard let client else { throw APIClientError.missingAccessToken }
                let answer = try await client.translate(
                    selection: selection, sourceLanguage: sourceLanguage, targetLanguage: targetLanguage
                )
                guard !Task.isCancelled, let self, self.generation == current else { return }
                activity(.translationRequest, ["source": .string("selection")])
                self.translation = answer
                self.isLoading = false
                QuotaGuard.shared.refreshQuotas()
            } catch {
                guard !Task.isCancelled, let self, self.generation == current else { return }
                if !(error is CancellationError) { activity(.translationError, ["source": .string("selection")]) }
                self.error = error
                self.isLoading = false
                if QuotaGate.exceededKind(error) != nil { QuotaGuard.shared.refreshQuotas() }
            }
        }
    }

    /// Stop work as the panel starts closing, retaining its visible snapshot until it is hidden.
    func cancelPendingRequest() {
        generation += 1
        request?.cancel()
        request = nil
    }

    func dismiss() {
        cancelPendingRequest()
        selection = nil
        translation = nil
        error = nil
        isLoading = false
    }
}
