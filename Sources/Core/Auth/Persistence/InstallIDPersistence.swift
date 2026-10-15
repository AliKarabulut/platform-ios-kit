import Foundation

nonisolated struct InstallID: Equatable, Hashable, RawRepresentable, Sendable {
    let rawValue: String

    init?(rawValue: String) {
        guard !rawValue.isEmpty else { return nil }
        self.rawValue = rawValue
    }
}

nonisolated struct InstallIDResult: Equatable, Sendable {
    enum Outcome: Equatable, Sendable {
        case created
        case kept
    }

    let id: InstallID
    let outcome: Outcome
}

actor InstallIDPersistence {
    private let store: any KeychainStoring
    private let canonicalItem: KeychainItem
    private let generator: @Sendable () -> String

    init(
        store: any KeychainStoring,
        namespace: AuthPersistenceNamespace,
        generator: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() }
    ) {
        self.store = store
        canonicalItem = namespace.canonicalItem(
            account: AuthPersistenceKey.installID,
            accessibility: .afterFirstUnlockThisDeviceOnly
        )
        self.generator = generator
    }

    func loadOrCreate() throws -> InstallIDResult {
        try Task.checkCancellation()

        if let canonicalData = try store.data(for: canonicalItem) {
            guard let id = decode(canonicalData) else {
                throw AuthPersistenceError.corruptInstallID
            }
            return InstallIDResult(id: id, outcome: .kept)
        }

        guard let created = InstallID(rawValue: generator()) else {
            throw AuthPersistenceError.invalidGeneratedInstallID
        }
        try Task.checkCancellation()
        let data = Data(created.rawValue.utf8)
        switch try store.insertIfAbsent(data, for: canonicalItem) {
        case .inserted:
            guard try store.data(for: canonicalItem) == data else {
                throw AuthPersistenceError.verificationFailed
            }
            return InstallIDResult(id: created, outcome: .created)
        case .alreadyExists:
            try Task.checkCancellation()
            guard let winnerData = try store.data(for: canonicalItem) else {
                throw AuthPersistenceError.missingInstallIDAfterDuplicate
            }
            guard let winner = decode(winnerData) else {
                throw AuthPersistenceError.corruptInstallID
            }
            return InstallIDResult(id: winner, outcome: .kept)
        }
    }

    func replace(with id: InstallID) throws {
        try Task.checkCancellation()
        try persistAndVerify(id)
    }

    func clear() throws {
        try Task.checkCancellation()
        try store.delete(canonicalItem)
    }

    private func persistAndVerify(_ id: InstallID) throws {
        let data = Data(id.rawValue.utf8)
        try store.set(data, for: canonicalItem)
        guard try store.data(for: canonicalItem) == data else {
            throw AuthPersistenceError.verificationFailed
        }
    }

    private func decode(_ data: Data) -> InstallID? {
        String(data: data, encoding: .utf8).flatMap(InstallID.init(rawValue:))
    }
}
