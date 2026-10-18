import Foundation

nonisolated protocol OnboardingDraftPersistenceProtocol: Sendable {
    func load() async -> OnboardingDraft?
    func save(_ draft: OnboardingDraft) async throws
    func clear() async throws
}

actor OnboardingDraftPersistence: OnboardingDraftPersistenceProtocol {
    static let fileName = "\(AppKitHost.storagePrefix).onboarding-draft.v2.json"

    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(fileURL: URL) {
        self.fileURL = fileURL
        encoder = JSONEncoder()
        decoder = JSONDecoder()
    }

    static func live(appID: String) throws -> OnboardingDraftPersistence {
        let directory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        .appendingPathComponent(AppKitHost.storageDirectoryName, isDirectory: true)
        .appendingPathComponent(appID, isDirectory: true)
        return OnboardingDraftPersistence(
            fileURL: directory.appendingPathComponent(fileName)
        )
    }

    func load() async -> OnboardingDraft? {
        do {
            guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
            return try decoder.decode(OnboardingDraft.self, from: Data(contentsOf: fileURL))
        } catch {
            return nil
        }
    }

    func save(_ draft: OnboardingDraft) async throws {
        guard draft.isValid else { throw OnboardingDraftPersistenceError.invalidDraft }
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try encoder.encode(draft).write(to: fileURL, options: [.atomic, .completeFileProtection])
    }

    func clear() async throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}

nonisolated enum OnboardingDraftPersistenceError: Error, Equatable, Sendable {
    case invalidDraft
}
