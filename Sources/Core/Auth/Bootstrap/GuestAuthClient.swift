import Foundation
import UIKit

nonisolated struct GuestAuthClient: Sendable {
    private let apiClient: APIClient
    private let appVersion: String
    private let buildNumber: String?
    private let guestStarts: GuestStartRelay?

    init(apiClient: APIClient, appVersion: String, buildNumber: String?, guestStarts: GuestStartRelay? = nil) {
        self.apiClient = apiClient
        self.guestStarts = guestStarts
        self.appVersion = appVersion
        self.buildNumber = buildNumber
    }

    func startGuest(installID: InstallID) async throws -> PersistedAuthSession {
        let metadata = await DeviceMetadata.current(
            installID: installID,
            appVersion: appVersion,
            buildNumber: buildNumber
        )
        let body = GuestSignInBody(device: metadata.device, vendorID: metadata.vendorID)
        let request = try APIRequest(
            endpoint: APIEndpoint<GuestSessionResponse>(.post, path: "/auth/guest"),
            body: body,
            authorization: .none,
            automaticallyAddsIdempotencyKey: false
        )
        let response = try await apiClient.send(request)
        await guestStarts?.record(resumed: response.resumed)
        return response.persistedSession(deviceID: installID.rawValue)
    }
}

nonisolated struct GuestSignInBody: Encodable, Sendable {
    let device: DeviceRegistration
    let vendorID: String?
}

nonisolated struct DeviceRegistration: Encodable, Sendable {
    let deviceID: String
    let platform: String
    let model: String?
    let osVersion: String?
    let appVersion: String
    let locale: String
    let timezone: String?
    let brand: String?
    let buildNumber: String?
    let isPhysicalDevice: Bool?
    let screen: ScreenSize?
}

nonisolated struct ScreenSize: Encodable, Sendable {
    let width: Int
    let height: Int
}

nonisolated struct DeviceMetadata: Sendable {
    let device: DeviceRegistration
    let vendorID: String?

    @MainActor
    static func current(
        installID: InstallID,
        appVersion: String,
        buildNumber: String?
    ) -> DeviceMetadata {
        let device = UIDevice.current
        return DeviceMetadata(
            device: DeviceRegistration(
                deviceID: installID.rawValue,
                platform: "ios",
                model: device.model,
                osVersion: device.systemVersion,
                appVersion: appVersion,
                locale: DeviceLocale.normalized(DeviceLanguage.identifier),
                timezone: TimeZone.autoupdatingCurrent.identifier,
                brand: "Apple",
                buildNumber: buildNumber,
                isPhysicalDevice: isPhysicalDevice,
                screen: nil
            ),
            vendorID: device.identifierForVendor?.uuidString
        )
    }

    private static var isPhysicalDevice: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        true
        #endif
    }
}

nonisolated enum DeviceLocale {
    static func normalized(_ identifier: String?) -> String {
        guard let identifier, !identifier.isEmpty else { return "en" }
        let components = identifier.replacingOccurrences(of: "_", with: "-").split(separator: "-")
        guard let languageComponent = components.first else { return "en" }
        let language = languageComponent.lowercased()
        guard language.count == 2, language.allSatisfy(\.isLetter) else { return "en" }

        guard components.count > 1 else { return language }
        let region = components[1].uppercased()
        guard region.count == 2, region.allSatisfy(\.isLetter) else { return language }
        return "\(language)-\(region)"
    }
}

private nonisolated struct GuestSessionResponse: Decodable, Sendable {
    let accessToken: String
    let accessTokenExpiresAt: String?
    let refreshToken: String
    let refreshTokenExpiresAt: String?
    let user: GuestUserResponse
    let standing: PersistedAccountStanding?
    let resumed: Bool

    func persistedSession(deviceID: String) -> PersistedAuthSession {
        PersistedAuthSession(
            accessToken: accessToken,
            accessTokenExpiresAt: accessTokenExpiresAt,
            refreshToken: refreshToken,
            refreshTokenExpiresAt: refreshTokenExpiresAt,
            deviceId: deviceID,
            user: user.persistedUser,
            standing: standing
        )
    }
}

nonisolated struct GuestUserResponse: Decodable, Sendable {
    let id: String
    let kind: PersistedAccountKind
    let registeredAt: String?
    let fullName: String?
    let username: String?
    let email: String?
    let avatarUrl: String?
    let providers: [PersistedAuthProvider]
    let locale: String
    let timezone: String?
    let onboardingCompleted: Bool
    let onboardingCompletedAt: String?
    let preferences: GuestPreferencesResponse?

    var persistedUser: PersistedAuthUser {
        PersistedAuthUser(
            id: id,
            kind: kind,
            registeredAt: registeredAt,
            name: fullName ?? username ?? "",
            username: username,
            email: email,
            avatarUrl: avatarUrl,
            providers: providers,
            locale: locale,
            timezone: timezone,
            onboardingCompleted: onboardingCompleted,
            onboardingCompletedAt: onboardingCompletedAt,
            preferences: preferences?.persisted(completedAt: onboardingCompletedAt)
        )
    }
}

nonisolated struct GuestPreferencesResponse: Decodable, Sendable {
    let schemaVersion: Int?
    let readingLevel: String?
    let readingLevelSource: String?
    let dailyGoalMinutes: Int?
    let levelAssessmentAttemptId: String?
    let appLocale: String?
    let deviceLocale: String?
    let timezone: String?

    func persisted(completedAt: String?) -> PersistedOnboardingPreferences? {
        guard
            let dailyGoalMinutes,
            dailyGoalMinutes > 0,
            let completedAt
        else { return nil }

        return PersistedOnboardingPreferences(
            schemaVersion: schemaVersion ?? 1,
            readingLevel: readingLevel,
            readingLevelSource: PersistedReadingLevelSource(rawValue: readingLevelSource ?? "")
                ?? .selfAssessment,
            dailyGoalMinutes: dailyGoalMinutes,
            levelAssessmentAttemptId: levelAssessmentAttemptId,
            translationLanguage: nil,
            narrationVoice: nil,
            appLocale: appLocale ?? "en",
            deviceLocale: deviceLocale ?? appLocale ?? "en",
            timezone: timezone,
            completedAt: completedAt
        )
    }
}

actor GuestStartRelay {
    private var resumed: Bool?

    func record(resumed: Bool) {
        self.resumed = resumed
    }

    func take() -> Bool? {
        defer { resumed = nil }
        return resumed
    }
}
