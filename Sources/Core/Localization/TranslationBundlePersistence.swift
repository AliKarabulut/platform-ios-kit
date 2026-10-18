import Foundation

actor TranslationBundlePersistence {
    private nonisolated let directoryURL: URL
    private let namespace: String
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(directoryURL: URL, namespace: String = TranslationNamespace.app) {
        self.directoryURL = directoryURL
        self.namespace = namespace
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
    }

    static func live(appID: String, namespace: String = TranslationNamespace.app) throws -> TranslationBundlePersistence {
        let baseURL = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return TranslationBundlePersistence(
            directoryURL: baseURL
                .appendingPathComponent(AppKitHost.storageDirectoryName, isDirectory: true)
                .appendingPathComponent(appID, isDirectory: true)
                .appendingPathComponent("Translations", isDirectory: true),
            namespace: namespace
        )
    }

    /// The same folder, another namespace's files.
    nonisolated func namespaced(_ namespace: String) -> TranslationBundlePersistence {
        TranslationBundlePersistence(directoryURL: directoryURL, namespace: namespace)
    }

    func load(locale: String) throws -> TranslationBundle? {
        let url = fileURL(locale: locale)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try decoder.decode(TranslationBundle.self, from: Data(contentsOf: url))
    }

    func save(_ bundle: TranslationBundle) throws {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )
        let data = try encoder.encode(bundle)
        try data.write(to: fileURL(locale: bundle.requestedLocale), options: .atomic)
    }

    private func fileURL(locale: String) -> URL {
        let normalized = InterfaceLanguage.normalized(locale)
        // the app namespace keeps its original file name; another namespace names itself first
        let name = namespace == TranslationNamespace.app
            ? "\(AppKitHost.storagePrefix).i18n.bundle.v3.\(normalized).json"
            : "\(AppKitHost.storagePrefix).i18n.bundle.v3.\(namespace).\(normalized).json"
        return directoryURL.appendingPathComponent(name)
    }
}
