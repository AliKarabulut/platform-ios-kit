#if DEBUG
import Foundation

/// The Debug-only "Reset install" every app ships under Profile: it ends the account on the server
/// first (a guest is deleted, a registered account is signed out), then wipes what this install
/// keeps on the device, so the app's next bootstrap starts a fresh guest that walks onboarding
/// again — a fresh install without deleting the app.
///
/// Debug builds only: a Preview or Release binary has neither this type nor its Profile row
/// (`DevelopmentResetSection`). The app builds it in its composition root under `#if DEBUG` and
/// passes `run(isGuest:)` to its application store; it restarts its own root (session, navigation,
/// onboarding state, a new guest) after the run.
nonisolated struct DevelopmentReset: Sendable {
    typealias Step = @Sendable () async -> Void

    /// The server side, best effort: a reset never stops because the network is down.
    let endAccount: @Sendable (_ isGuest: Bool) async -> Void
    /// Local wipes, in order, after the server side.
    let clears: [Step]

    /// Application Support's `AppKitHost.storageDirectoryName` folder, where the kit's
    /// persistences keep their files.
    static var kitFilesDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(AppKitHost.storageDirectoryName, isDirectory: true)
    }

    func run(isGuest: Bool) async {
        await endAccount(isGuest)
        for clear in clears { await clear() }
    }

    /// What every app clears: the stored session, the install id (the next guest gets a new
    /// device), the query cache, the shared disk cache (audio, images) with the decoded images in
    /// memory, the kit's own files (translation bundles, legal documents, the onboarding draft under
    /// Application Support's `AppKitHost.storageDirectoryName`; each is written again on demand) and
    /// the app's UserDefaults domain (preferences, tour and prompt counters). Clears the host keeps
    /// elsewhere — an app-group key read by a widget, a file of its own — are passed as `hostClears`
    /// and run after these.
    static func standard(
        sessionLifecycle: (any SessionLifecycleClientProtocol)?,
        clearSession: @escaping Step,
        clearInstallID: @escaping Step,
        queryClient: QueryClient?,
        userDefaultsDomain: String,
        diskCache: DiskCache = .shared,
        kitFilesDirectory: URL? = DevelopmentReset.kitFilesDirectory,
        hostClears: [Step] = []
    ) -> DevelopmentReset {
        DevelopmentReset(
            endAccount: { isGuest in
                if isGuest {
                    _ = try? await sessionLifecycle?.deleteGuestAccount()
                } else {
                    try? await sessionLifecycle?.logout()
                }
            },
            clears: [
                clearSession,
                clearInstallID,
                { await queryClient?.clear() },
                {
                    try? await diskCache.clear()
                    await RemoteImageLoader.shared.clearMemory()
                },
                {
                    guard let kitFilesDirectory else { return }
                    try? FileManager.default.removeItem(at: kitFilesDirectory)
                },
                { UserDefaults.standard.removePersistentDomain(forName: userDefaultsDomain) },
            ] + hostClears
        )
    }
}
#endif
