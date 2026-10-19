#if DEBUG
import Foundation
import Testing
@testable import AppHost

/// `DevelopmentReset`: the Debug-only "Reset install" ends the account on the server first, then
/// wipes the session, the install id, the query cache, the disk cache, the kit's files and the
/// UserDefaults domain, and runs the host's own clears last.
@Suite("Development reset", .serialized)
struct DevelopmentResetTests {
    @Test("A guest is deleted on the server before every local wipe, and the host's clears run last")
    func guestReset() async throws {
        let log = CallLog()
        let lifecycle = RecordingLifecycle(log: log)
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("development-reset-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data([1]).write(to: root.appendingPathComponent("clip.mp3"))
        let diskCache = DiskCache(directory: root)
        let kitFiles = FileManager.default.temporaryDirectory
            .appendingPathComponent("development-reset-kit-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: kitFiles) }
        try FileManager.default.createDirectory(at: kitFiles, withIntermediateDirectories: true)
        try Data([1]).write(to: kitFiles.appendingPathComponent("bundle.json"))

        let queryClient = QueryClient()
        let query = Query<String>(key: ["development-reset"]) { "fresh" }
        await queryClient.setValue("cached", for: query)

        let domain = "development-reset-tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defaults.set(true, forKey: "tour.finished")
        defer { UserDefaults.standard.removePersistentDomain(forName: domain) }

        let reset = DevelopmentReset.standard(
            sessionLifecycle: lifecycle,
            clearSession: { await log.append("session") },
            clearInstallID: { await log.append("installID") },
            queryClient: queryClient,
            userDefaultsDomain: domain,
            diskCache: diskCache,
            kitFilesDirectory: kitFiles,
            hostClears: [{ await log.append("host") }]
        )

        await reset.run(isGuest: true)

        #expect(await log.calls == ["deleteGuest", "session", "installID", "host"])
        #expect(await queryClient.cachedValue(for: query) == nil)
        #expect(!FileManager.default.fileExists(atPath: root.path))
        #expect(!FileManager.default.fileExists(atPath: kitFiles.path))
        #expect(UserDefaults(suiteName: domain)?.object(forKey: "tour.finished") == nil)
    }

    @Test("A registered account is signed out, and a failing server still wipes the device")
    func registeredResetSurvivesAFailingServer() async {
        let log = CallLog()
        let lifecycle = RecordingLifecycle(log: log, fails: true)
        let reset = DevelopmentReset.standard(
            sessionLifecycle: lifecycle,
            clearSession: { await log.append("session") },
            clearInstallID: { await log.append("installID") },
            queryClient: nil,
            userDefaultsDomain: "development-reset-tests.unused",
            diskCache: DiskCache(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("development-reset-missing-\(UUID().uuidString)")),
            kitFilesDirectory: nil
        )

        await reset.run(isGuest: false)

        #expect(await log.calls == ["logout", "session", "installID"])
    }
}

private actor CallLog {
    private(set) var calls: [String] = []

    func append(_ call: String) {
        calls.append(call)
    }
}

private struct ResetServerDown: Error {}

private struct RecordingLifecycle: SessionLifecycleClientProtocol {
    let log: CallLog
    var fails = false

    func logout() async throws {
        await log.append("logout")
        if fails { throw ResetServerDown() }
    }

    func deleteAccount(with credential: ProviderCredential) async throws -> AccountDeletionScheduled {
        await log.append("deleteAccount")
        throw ResetServerDown()
    }

    func deleteGuestAccount() async throws -> GuestAccountDeletion {
        await log.append("deleteGuest")
        if fails { throw ResetServerDown() }
        return try JSONDecoder().decode(
            GuestAccountDeletion.self,
            from: Data(#"{"deleted":true,"subscriptionActive":false}"#.utf8)
        )
    }
}
#endif
