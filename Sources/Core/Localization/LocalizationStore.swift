import Foundation

@MainActor
final class LocalizationStore: ObservableObject {
    @Published private(set) var locale: String
    @Published private(set) var bundle: TranslationBundle?
    /// The `notification` namespace: inbox titles and bodies, kept beside the app's strings.
    @Published private(set) var notificationBundle: TranslationBundle?

    private let client: TranslationBundleClient
    private let persistence: TranslationBundlePersistence
    private let notificationClient: TranslationBundleClient
    private let notificationPersistence: TranslationBundlePersistence
    private var activationGeneration = 0
    private var refreshTask: Task<Void, Never>?
    private var notificationRefreshTask: Task<Void, Never>?
    private var contentBundles: [String: TranslationBundle] = [:]

    init(
        locale: String,
        client: TranslationBundleClient,
        persistence: TranslationBundlePersistence
    ) {
        self.locale = InterfaceLanguage.normalized(locale)
        self.client = client
        self.persistence = persistence
        notificationClient = client.namespaced(TranslationNamespace.notification)
        notificationPersistence = persistence.namespaced(TranslationNamespace.notification)
    }

    deinit {
        refreshTask?.cancel()
        notificationRefreshTask?.cancel()
    }

    func text(_ key: String, fallback: String) -> String {
        bundle?.string(for: key) ?? fallback
    }

    func string(for key: String) -> String? {
        bundle?.string(for: key)
    }

    func notificationString(for key: String) -> String? {
        notificationBundle?.string(for: key)
    }

    func activate(locale requestedLocale: String) async {
        let normalized = InterfaceLanguage.normalized(requestedLocale)
        activationGeneration += 1
        let generation = activationGeneration
        let cached = try? await persistence.load(locale: normalized)
        guard !Task.isCancelled, activationGeneration == generation else { return }
        // Publish the requested locale and its cache together. A language change must not show
        // the previous language's bundle under the new language's layout direction.
        if locale != normalized { notificationBundle = nil }
        locale = normalized
        bundle = cached

        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            await self?.refresh(locale: normalized, cached: cached)
        }
        await activateNotificationTexts(locale: normalized)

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

    /// Nothing waits on these: the inbox shows its fallback title until they arrive.
    private func activateNotificationTexts(locale normalized: String) async {
        let cached = try? await notificationPersistence.load(locale: normalized)
        guard !Task.isCancelled, locale == normalized else { return }
        notificationBundle = cached
        notificationRefreshTask?.cancel()
        notificationRefreshTask = Task { [weak self] in
            await self?.refreshNotificationTexts(locale: normalized, cached: cached)
        }
    }

    private func refreshNotificationTexts(locale requestedLocale: String, cached: TranslationBundle?) async {
        do {
            let result = try await notificationClient.fetch(locale: requestedLocale, etag: cached?.etag)
            try Task.checkCancellation()
            if case let .modified(fetched) = result {
                try await notificationPersistence.save(fetched)
                guard !Task.isCancelled, locale == requestedLocale else { return }
                notificationBundle = fetched
            }
        } catch {
            // Keep any cached bundle; without one the inbox shows its fallback title.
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
