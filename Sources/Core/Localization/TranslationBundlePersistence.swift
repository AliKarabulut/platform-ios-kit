import Foundation

actor TranslationBundlePersistence {
    private let directoryURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(directoryURL: URL) {
        self.directoryURL = directoryURL
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
    }

    static func live(appID: String) throws -> TranslationBundlePersistence {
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
                .appendingPathComponent("Translations", isDirectory: true)
        )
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
        return directoryURL.appendingPathComponent("\(AppKitHost.storagePrefix).i18n.bundle.v3.\(normalized).json")
    }
}
