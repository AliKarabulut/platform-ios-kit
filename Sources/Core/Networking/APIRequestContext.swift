import Foundation

nonisolated struct APIRequestContext: Equatable, Sendable {
    let appID: String
    let appVersion: String
    let locale: String
    let timezone: String?
    let deviceID: String

    init(
        appID: String,
        appVersion: String,
        locale: String,
        timezone: String?,
        deviceID: String
    ) throws {
        guard !appID.isEmpty else {
            throw APIRequestContextError.missingValue("X-App-ID")
        }
        guard Self.isCanonicalSemanticVersion(appVersion) else {
            throw APIRequestContextError.invalidAppVersion(appVersion)
        }
        guard !locale.isEmpty else {
            throw APIRequestContextError.missingValue("Accept-Language")
        }
        guard !deviceID.isEmpty else {
            throw APIRequestContextError.missingValue("X-Device-Id")
        }

        self.appID = appID
        self.appVersion = appVersion
        self.locale = locale
        self.timezone = DeviceTimezone.canonicalIdentifier(timezone)
        self.deviceID = deviceID
    }

    private static func isCanonicalSemanticVersion(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return false }
        return parts.allSatisfy { part in
            guard
                !part.isEmpty,
                part.utf8.allSatisfy({ (48 ... 57).contains($0) }),
                part.count == 1 || part.first != "0"
            else {
                return false
            }
            return true
        }
    }
}

nonisolated enum APIRequestContextError: Error, Equatable, Sendable {
    case missingValue(String)
    case invalidAppVersion(String)
}

typealias APIRequestContextProvider = @Sendable () async throws -> APIRequestContext
typealias AccessTokenProvider = @Sendable () async throws -> String?
typealias IdempotencyKeyProvider = @Sendable () -> UUID
