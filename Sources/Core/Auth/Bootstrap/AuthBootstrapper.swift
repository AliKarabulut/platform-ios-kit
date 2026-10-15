import Foundation

nonisolated enum AuthBootstrapError: Error, Equatable, Sendable {
    case guestUnavailable
    case mismatchedDeviceID
}

actor AuthBootstrapper {
    typealias SessionLoader = @Sendable () async throws -> PersistedAuthSession?
    typealias SessionSaver = @Sendable (PersistedAuthSession) async throws -> Void
    typealias InstallIDLoader = @Sendable () async throws -> InstallID
    typealias GuestStarter = @Sendable (InstallID) async throws -> PersistedAuthSession

    private let loadSession: SessionLoader
    private let saveSession: SessionSaver
    private let loadInstallID: InstallIDLoader
    private let startGuest: GuestStarter

    init(
        loadSession: @escaping SessionLoader,
        saveSession: @escaping SessionSaver,
        loadInstallID: @escaping InstallIDLoader,
        startGuest: @escaping GuestStarter
    ) {
        self.loadSession = loadSession
        self.saveSession = saveSession
        self.loadInstallID = loadInstallID
        self.startGuest = startGuest
    }

    func bootstrap() async throws -> PersistedAuthSession {
        try Task.checkCancellation()
        if let session = try await loadSession() {
            return session
        }

        return try await resumeGuest()
    }

    func resumeGuest() async throws -> PersistedAuthSession {
        try Task.checkCancellation()
        let installID = try await loadInstallID()
        let session = try await startGuest(installID)
        guard session.deviceId == installID.rawValue else {
            throw AuthBootstrapError.mismatchedDeviceID
        }

        try Task.checkCancellation()
        try await saveSession(session)
        return session
    }

    static let unavailable = AuthBootstrapper(
        loadSession: { nil },
        saveSession: { _ in },
        loadInstallID: {
            guard let id = InstallID(rawValue: "preview-install") else {
                throw AuthBootstrapError.guestUnavailable
            }
            return id
        },
        startGuest: { _ in throw AuthBootstrapError.guestUnavailable }
    )
}
