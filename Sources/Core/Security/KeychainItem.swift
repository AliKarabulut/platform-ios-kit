import Foundation
import Security

nonisolated enum KeychainAccessibility: Equatable, Hashable, Sendable {
    case whenUnlockedThisDeviceOnly
    case afterFirstUnlockThisDeviceOnly

    var securityValue: CFString {
        switch self {
        case .whenUnlockedThisDeviceOnly:
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        case .afterFirstUnlockThisDeviceOnly:
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }
    }
}

nonisolated struct KeychainItem: Equatable, Hashable, Sendable {
    let service: String
    let account: String
    let accessibility: KeychainAccessibility
    let synchronizable: Bool
    let accessGroup: String?

    init(
        service: String,
        account: String,
        accessibility: KeychainAccessibility,
        synchronizable: Bool,
        accessGroup: String?
    ) {
        precondition(!service.isEmpty, "A Keychain service is required.")
        precondition(!account.isEmpty, "A Keychain account is required.")
        precondition(!synchronizable, "This-device-only Keychain items cannot be synchronizable.")

        self.service = service
        self.account = account
        self.accessibility = accessibility
        self.synchronizable = synchronizable
        self.accessGroup = accessGroup
    }
}
