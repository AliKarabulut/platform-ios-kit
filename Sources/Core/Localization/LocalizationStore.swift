import Foundation

@MainActor
final class LocalizationStore: ObservableObject {
    @Published private(set) var locale: String
    @Published private(set) var bundle: TranslationBundle?

    private let client: TranslationBundleClient
    private let persistence: TranslationBundlePersistence
    private var refreshTask: Task<Void, Never>?
    private var contentBundles: [String: TranslationBundle] = [:]

    init(
        locale: String,
        client: TranslationBundleClient,
        persistence: TranslationBundlePersistence
    ) {
        self.locale = InterfaceLanguage.normalized(locale)
        self.client = client
        self.persistence = persistence
    }

    deinit {
        refreshTask?.cancel()
    }

    func text(_ key: String, fallback: String) -> String {
        bundle?.string(for: key) ?? fallback
    }

    func string(for key: String) -> String? {
        bundle?.string(for: key)
    }

    func activate(locale requestedLocale: String) async {
        let normalized = InterfaceLanguage.normalized(requestedLocale)
        locale = normalized

        let cached = try? await persistence.load(locale: normalized)
        guard !Task.isCancelled, locale == normalized else { return }
        bundle = cached

        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            await self?.refresh(locale: normalized, cached: cached)
        }

        if cached == nil {
            await waitForInitialRefresh(maximumDuration: .seconds(5))
        }
    }

    private func refresh(locale requestedLocale: String, cached: TranslationBundle?) async {
        do {
            let result = try await client.fetch(locale: requestedLocale, etag: cached?.etag)
            try Task.checkCancellation()
            switch result {
            case let .modified(fetched):
                try await persistence.save(fetched)
                guard !Task.isCancelled, locale == requestedLocale else { return }
                bundle = fetched
            case .notModified:
                break
            }
        } catch is CancellationError {
            return
        } catch {
            // Keep the bundled English fallback and any valid cached bundle.
        }
    }

    func contentBundle(for language: String) async -> TranslationBundle? {
        let normalized = InterfaceLanguage.normalized(language)
        if normalized == locale, let bundle { return bundle }
        if let cached = contentBundles[normalized] { return cached }
        let stored = try? await persistence.load(locale: normalized)
        if let stored { contentBundles[normalized] = stored }
        do {
            if case let .modified(fetched) = try await client.fetch(locale: normalized, etag: stored?.etag) {
                try? await persistence.save(fetched)
                contentBundles[normalized] = fetched
            }
        } catch {
            // The cached bundle, if any, or the caller's English fallback.
        }
        return contentBundles[normalized]
    }

    private func waitForInitialRefresh(maximumDuration: Duration) async {
        guard let refreshTask else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await refreshTask.value }
            group.addTask {
                try? await Task.sleep(for: maximumDuration)
            }
            _ = await group.next()
            group.cancelAll()
        }
    }
}
