import Foundation

actor LegalDocumentPersistence {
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

    static func live(appID: String) throws -> LegalDocumentPersistence {
        let baseURL = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return LegalDocumentPersistence(
            directoryURL: baseURL
                .appendingPathComponent(AppKitHost.storageDirectoryName, isDirectory: true)
                .appendingPathComponent(appID, isDirectory: true)
                .appendingPathComponent("Legal", isDirectory: true)
        )
    }

    func load(kind: LegalDocumentKind, requestedLocale: String) throws -> CachedLegalDocument? {
        let url = fileURL(kind: kind, requestedLocale: requestedLocale)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let cached = try decoder.decode(CachedLegalDocument.self, from: Data(contentsOf: url))
        guard cached.requestedLocale == requestedLocale, cached.document.kind == kind else {
            return nil
        }
        return cached
    }

    func save(_ cached: CachedLegalDocument) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try encoder.encode(cached).write(
            to: fileURL(kind: cached.document.kind, requestedLocale: cached.requestedLocale),
            options: .atomic
        )
    }

    func remove(kind: LegalDocumentKind, requestedLocale: String) throws {
        let url = fileURL(kind: kind, requestedLocale: requestedLocale)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    private func fileURL(kind: LegalDocumentKind, requestedLocale: String) -> URL {
        let localeKey = Data(requestedLocale.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "=", with: "")
        return directoryURL.appendingPathComponent("\(AppKitHost.storagePrefix).legal.v1.\(kind.rawValue).\(localeKey).json")
    }
}
