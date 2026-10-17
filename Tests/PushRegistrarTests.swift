import XCTest
@testable import AppHost

/// `PushRegistrar` over the real device client: the permission prompt, the APNs token sent once
/// (again when it rotates), and push turned off with `PATCH`, never `DELETE` (test plan PUSH-U1,
/// PUSH-U2).
@MainActor
final class PushRegistrarTests: XCTestCase {
    override func tearDown() async throws {
        KitHTTPStub.reset { _ in .json(404, KitHTTPStub.notFoundBody) }
        try await super.tearDown()
    }

    private func serveDevices(pushEnabled: Bool = true) {
        KitHTTPStub.reset { request in
            switch (request.method, request.path) {
            case ("POST", "/devices"):
                .json(200, KitHTTPStub.envelope(#"{"status":"registered","push_enabled":\#(pushEnabled)}"#))
            case ("PATCH", "/devices/install-1"):
                .json(200, KitHTTPStub.envelope(#"{"push_enabled":\#((request.json["push_enabled"] as? Bool) ?? false)}"#))
            default:
                .json(404, KitHTTPStub.notFoundBody)
            }
        }
    }

    private func makeRegistrar(permission: KitPermission, preferences: KitPushPreferences = KitPushPreferences(), token: Data? = Data([0xAB, 0x01])) throws -> PushRegistrar {
        let registrar = PushRegistrar()
        let devices = DevicePushClient(
            apiClient: try KitHTTPStub.client(), appVersion: "2.0.0", apnsEnvironment: "development",
            deviceID: { "install-1" }
        )
        registrar.configure(PushRegistrar.Dependencies(
            devices: devices, permission: permission, preferences: preferences,
            requestDeviceToken: { [weak registrar] in
                if let token { registrar?.didRegister(deviceToken: token) } else { registrar?.didFailToRegister() }
            }
        ))
        return registrar
    }

    func testAPromptedGrantRegistersTheAPNsTokenOnce() async throws {
        serveDevices()
        let permission = KitPermission(.undetermined, answer: .granted)
        let registrar = try makeRegistrar(permission: permission)

        let outcome = await registrar.register(prompt: true)
        let again = await registrar.register()

        XCTAssertEqual(outcome, .registered("ab01"))
        XCTAssertEqual(again, .registered("ab01"))
        XCTAssertEqual(permission.prompts, 1)
        let posts = KitHTTPStub.requests("POST", "/devices")
        XCTAssertEqual(posts.count, 1, "an unchanged token is not sent again")
        XCTAssertEqual(posts.first?.json["push_token"] as? String, "ab01")
        XCTAssertEqual(posts.first?.json["apns_environment"] as? String, "development")
        XCTAssertEqual(posts.first?.json["provider"] as? String, "apns")
        XCTAssertTrue(KitHTTPStub.requests.allSatisfy { $0.method != "DELETE" })
    }

    func testWithoutAPromptOrPermissionNothingIsRegistered() async throws {
        serveDevices()
        let unasked = try makeRegistrar(permission: KitPermission(.undetermined, answer: .granted))
        let notAsked = await unasked.register()
        XCTAssertEqual(notAsked, .skipped(.notAsked))
        XCTAssertTrue(KitHTTPStub.requests.isEmpty, "the start-up chain never prompts")

        let denied = try makeRegistrar(permission: KitPermission(.denied))
        let refused = await denied.register(prompt: true)
        XCTAssertEqual(refused, .skipped(.permission))
        XCTAssertTrue(KitHTTPStub.requests("POST", "/devices").isEmpty)
        XCTAssertEqual(KitHTTPStub.requests("PATCH", "/devices/install-1").first?.json["push_enabled"] as? Bool, false)
        XCTAssertTrue(KitHTTPStub.requests.allSatisfy { $0.method != "DELETE" })

        let unconfigured = await PushRegistrar().register(prompt: true)
        XCTAssertEqual(unconfigured, .skipped(.notConfigured))
    }

    func testARotatedTokenIsRegisteredAgain() async throws {
        serveDevices()
        let registrar = try makeRegistrar(permission: KitPermission(.granted))
        _ = await registrar.register()

        registrar.didRegister(deviceToken: Data([0xCD, 0x02]))

        let deadline = Date().addingTimeInterval(2)
        while KitHTTPStub.requests("POST", "/devices").count < 2, Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(KitHTTPStub.requests("POST", "/devices").map { $0.json["push_token"] as? String }, ["ab01", "cd02"])
    }

    func testTheSwitchTurnsPushOffWithPatchAndOnAgainWithoutDelete() async throws {
        serveDevices()
        let preferences = KitPushPreferences()
        let registrar = try makeRegistrar(permission: KitPermission(.granted), preferences: preferences)
        _ = await registrar.register()

        let off = try await registrar.setEnabled(false)
        XCTAssertEqual(off, .disabled)
        let storedOff = await preferences.pushEnabled()
        XCTAssertFalse(storedOff)
        XCTAssertEqual(KitHTTPStub.requests("PATCH", "/devices/install-1").last?.json["push_enabled"] as? Bool, false)

        let on = try await registrar.setEnabled(true)
        XCTAssertEqual(on, .enabled)
        XCTAssertEqual(KitHTTPStub.requests("PATCH", "/devices/install-1").last?.json["push_enabled"] as? Bool, true)
        XCTAssertTrue(KitHTTPStub.requests.allSatisfy { $0.method != "DELETE" }, "the own install is never deleted")

        let denied = try makeRegistrar(permission: KitPermission(.denied))
        let blocked = try await denied.setEnabled(true)
        XCTAssertEqual(blocked, .permissionDenied)
    }

    func testForgettingSendsNothingAndResetsTheSwitch() async throws {
        serveDevices()
        let preferences = KitPushPreferences()
        await preferences.setPushEnabled(false)
        let registrar = try makeRegistrar(permission: KitPermission(.granted), preferences: preferences)
        _ = await registrar.register()
        let before = KitHTTPStub.requests.count

        await registrar.forget()

        XCTAssertEqual(KitHTTPStub.requests.count, before, "the server retires the install when the session ends")
        let stored = await preferences.pushEnabled()
        XCTAssertTrue(stored)
    }
}

nonisolated final class KitPermission: NotificationPermissionProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var state: PushPermissionState
    private let answer: PushPermissionState
    private var count = 0

    init(_ state: PushPermissionState, answer: PushPermissionState? = nil) {
        self.state = state
        self.answer = answer ?? state
    }

    var prompts: Int { lock.withLock { count } }

    func status() async -> PushPermissionState { lock.withLock { state } }

    func requestAuthorization() async -> PushPermissionState {
        lock.withLock {
            count += 1
            state = answer
            return answer
        }
    }
}

nonisolated final class KitPushPreferences: NotificationLocalPreferenceProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var push = true
    private var live = true
    func pushEnabled() async -> Bool { lock.withLock { push } }
    func setPushEnabled(_ enabled: Bool) async { lock.withLock { push = enabled } }
    func liveActivityEnabled() async -> Bool { lock.withLock { live } }
    func setLiveActivityEnabled(_ enabled: Bool) async { lock.withLock { live = enabled } }
}
