import Foundation

/// No `DELETE /devices/:device_id` on purpose: the server refuses it for the device in use
/// (409 `DEVICE_IS_CURRENT`); sign-out and account deletion retire the registration server-side.
nonisolated protocol DevicePushClientProtocol: Sendable {
    func register(pushToken: String) async throws -> DevicePushRegistration
    /// `false` always answers 200; `true` with no stored registration is 404 `DEVICE_NOT_FOUND`.
    func setPushEnabled(_ enabled: Bool) async throws -> Bool
}

nonisolated struct DevicePushRegistration: Equatable, Sendable {
    let status: String
    /// `false` when this install was opted out earlier: a re-register never turns push back on.
    let pushEnabled: Bool
}

nonisolated final class DevicePushClient: DevicePushClientProtocol, Sendable {
    private let apiClient: APIClient
    private let deviceID: @Sendable () async throws -> String
    private let appVersion: String
    private let apnsEnvironment: String

    /// `apnsEnvironment`: `development` for a Debug build (`aps-environment = development`),
    /// `production` for TestFlight and the App Store.
    init(
        apiClient: APIClient,
        appVersion: String,
        apnsEnvironment: String,
        deviceID: @escaping @Sendable () async throws -> String
    ) {
        self.apiClient = apiClient
        self.appVersion = appVersion
        self.apnsEnvironment = apnsEnvironment
        self.deviceID = deviceID
    }

    func register(pushToken: String) async throws -> DevicePushRegistration {
        let body = RegistrationBody(
            deviceId: try await deviceID(),
            pushToken: pushToken,
            provider: "apns",
            platform: "ios",
            appVersion: appVersion,
            locale: DeviceLocale.normalized(DeviceLanguage.identifier),
            timezone: TimeZone.autoupdatingCurrent.identifier,
            apnsEnvironment: apnsEnvironment
        )
        let dto: RegistrationDTO = try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.post, path: "/devices"),
            body: body
        ))
        return DevicePushRegistration(status: dto.status, pushEnabled: dto.pushEnabled)
    }

    func setPushEnabled(_ enabled: Bool) async throws -> Bool {
        let dto: SwitchDTO = try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.patch, path: "/devices/\(try await deviceID())"),
            body: SwitchBody(pushEnabled: enabled),
            automaticallyAddsIdempotencyKey: false
        ))
        return dto.pushEnabled
    }
}

nonisolated private struct RegistrationBody: Encodable, Sendable {
    let deviceId: String
    let pushToken: String
    let provider: String
    let platform: String
    let appVersion: String
    let locale: String
    let timezone: String
    let apnsEnvironment: String
}

nonisolated private struct RegistrationDTO: Decodable, Sendable {
    let status: String
    let pushEnabled: Bool
}

nonisolated private struct SwitchBody: Encodable, Sendable { let pushEnabled: Bool }
nonisolated private struct SwitchDTO: Decodable, Sendable { let pushEnabled: Bool }
