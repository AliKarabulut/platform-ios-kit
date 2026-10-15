import Foundation
import Security

nonisolated protocol KeychainStoring: Sendable {
    func data(for item: KeychainItem) throws -> Data?
    func insertIfAbsent(_ data: Data, for item: KeychainItem) throws -> KeychainInsertResult
    func set(_ data: Data, for item: KeychainItem) throws
    func delete(_ item: KeychainItem) throws
}

nonisolated enum KeychainInsertResult: Equatable, Sendable {
    case inserted
    case alreadyExists
}

nonisolated enum KeychainStoreError: Error, Equatable, CustomStringConvertible, Sendable {
    case unexpectedStatus(operation: String, status: OSStatus)
    case invalidResult

    var description: String {
        switch self {
        case let .unexpectedStatus(operation, status):
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
            return "Keychain \(operation) failed (\(status)): \(message)."
        case .invalidResult:
            return "Keychain returned a value with an unexpected type."
        }
    }
}

nonisolated struct SecurityKeychainStore: KeychainStoring {
    init() {}

    func data(for item: KeychainItem) throws -> Data? {
        var query = lookupQuery(for: item)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = kCFBooleanTrue

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else {
                throw KeychainStoreError.invalidResult
            }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainStoreError.unexpectedStatus(operation: "read", status: status)
        }
    }

    func set(_ data: Data, for item: KeychainItem) throws {
        switch try insertIfAbsent(data, for: item) {
        case .inserted:
            return
        case .alreadyExists:
            let updates: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: item.accessibility.securityValue,
            ]
            let updateStatus = SecItemUpdate(
                lookupQuery(for: item) as CFDictionary,
                updates as CFDictionary
            )
            guard updateStatus == errSecSuccess else {
                throw KeychainStoreError.unexpectedStatus(
                    operation: "update",
                    status: updateStatus
                )
            }
        }
    }

    func insertIfAbsent(_ data: Data, for item: KeychainItem) throws -> KeychainInsertResult {
        var attributes = lookupQuery(for: item)
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = item.accessibility.securityValue

        switch SecItemAdd(attributes as CFDictionary, nil) {
        case errSecSuccess:
            return .inserted
        case errSecDuplicateItem:
            return .alreadyExists
        case let status:
            throw KeychainStoreError.unexpectedStatus(operation: "add", status: status)
        }
    }

    func delete(_ item: KeychainItem) throws {
        let status = SecItemDelete(lookupQuery(for: item) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainStoreError.unexpectedStatus(operation: "delete", status: status)
        }
    }

    private func lookupQuery(for item: KeychainItem) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: item.service,
            kSecAttrAccount as String: item.account,
            kSecAttrSynchronizable as String: item.synchronizable ? kCFBooleanTrue! : kCFBooleanFalse!,
        ]
        if let accessGroup = item.accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }
}
