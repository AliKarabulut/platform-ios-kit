import Foundation

nonisolated enum AuthPersistenceError: Error, Equatable, Sendable {
    case verificationFailed
    case corruptSession
    case corruptInstallID
    case invalidGeneratedInstallID
    case missingInstallIDAfterDuplicate
}

actor AuthSessionPersistence {
    private let store: any KeychainStoring
    private let canonicalItem: KeychainItem
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(store: any KeychainStoring, namespace: AuthPersistenceNamespace) {
        self.store = store
        canonicalItem = namespace.canonicalItem(
            account: AuthPersistenceKey.session,
            accessibility: .whenUnlockedThisDeviceOnly
        )
        encoder = JSONEncoder()
        decoder = JSONDecoder()
    }

    func load() throws -> PersistedAuthSession? {
        try Task.checkCancellation()

        guard let data = try store.data(for: canonicalItem) else { return nil }
        guard let session = try? decoder.decode(PersistedAuthSession.self, from: data) else {
            throw AuthPersistenceError.corruptSession
        }
        return session
    }

    func save(_ session: PersistedAuthSession) throws {
        try Task.checkCancellation()
        let data = try encoder.encode(session)
        try store.set(data, for: canonicalItem)
        guard try store.data(for: canonicalItem) == data else {
            throw AuthPersistenceError.verificationFailed
        }
    }

    /// One actor turn reads, merges and saves; another account or token refresh cannot interleave.
    func updateUser(
        userID: String,
        transform: @Sendable (PersistedAuthUser) -> PersistedAuthUser
    ) throws {
        guard let session = try load(), session.user.id == userID else { return }
        try save(session.replacingUser(transform(session.user)))
    }

    func clear() throws {
        try Task.checkCancellation()
        try store.delete(canonicalItem)
    }
}
