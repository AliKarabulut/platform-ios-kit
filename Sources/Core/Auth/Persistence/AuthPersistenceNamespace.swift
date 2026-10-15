nonisolated struct AuthPersistenceNamespace: Equatable, Sendable {
    let appIdentifier: String
    let bundleIdentifier: String
    let accessGroup: String?

    init(appIdentifier: String, bundleIdentifier: String, accessGroup: String? = nil) {
        precondition(!appIdentifier.isEmpty, "An app identifier is required.")
        precondition(!bundleIdentifier.isEmpty, "A bundle identifier is required.")
        self.appIdentifier = appIdentifier
        self.bundleIdentifier = bundleIdentifier
        self.accessGroup = accessGroup
    }

    var canonicalService: String {
        "\(bundleIdentifier).\(appIdentifier).auth-persistence.v1"
    }

    func canonicalItem(
        account: String,
        accessibility: KeychainAccessibility
    ) -> KeychainItem {
        KeychainItem(
            service: canonicalService,
            account: account,
            accessibility: accessibility,
            synchronizable: false,
            accessGroup: accessGroup
        )
    }
}

nonisolated enum AuthPersistenceKey {
    static let session = "\(AppKitHost.storagePrefix).auth-session.v1"
    static let installID = "\(AppKitHost.storagePrefix).device-id.v1"
}
