import Foundation

@MainActor
final class LegalDocumentStore: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case document(LegalDocument)
        case unpublished
        case failed
    }

    @Published private(set) var state: State = .idle
    var activity: ActivityReporter = .disabled

    let kind: LegalDocumentKind
    private let requestedLocale: String
    private let client: LegalDocumentClient
    private let persistence: LegalDocumentPersistence
    private var loadTask: Task<Void, Never>?

    init(
        kind: LegalDocumentKind,
        requestedLocale: String,
        client: LegalDocumentClient,
        persistence: LegalDocumentPersistence
    ) {
        self.kind = kind
        self.requestedLocale = requestedLocale
        self.client = client
        self.persistence = persistence
    }

    deinit {
        loadTask?.cancel()
    }

    func load() {
        guard loadTask == nil else { return }
        loadTask = Task { [weak self] in
            await self?.performLoad()
        }
    }

    func retry() {
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            await self?.performLoad()
        }
    }

    func cancel() {
        loadTask?.cancel()
        loadTask = nil
    }

    private func performLoad() async {
        defer { loadTask = nil }
        let cached = try? await persistence.load(kind: kind, requestedLocale: requestedLocale)
        guard !Task.isCancelled else { return }
        state = cached.map { .document($0.document) } ?? .loading

        do {
            let result = try await client.fetch(
                kind: kind,
                requestedLocale: requestedLocale,
                etag: cached?.etag
            )
            try Task.checkCancellation()
            switch result {
            case let .modified(document, etag):
                let value = CachedLegalDocument(
                    requestedLocale: requestedLocale,
                    etag: etag,
                    document: document,
                    storedAt: Date()
                )
                try await persistence.save(value)
                try Task.checkCancellation()
                state = .document(document)
            case .notModified:
                state = cached.map { .document($0.document) } ?? .failed
            case .unpublished:
                try await persistence.remove(kind: kind, requestedLocale: requestedLocale)
                try Task.checkCancellation()
                state = .unpublished
            }
        } catch is CancellationError {
            return
        } catch {
            activity(.legalLoadError, ["doc": .string(kind.rawValue), "cached": .bool(cached != nil)])
            if cached == nil { state = .failed }
        }
    }
}
