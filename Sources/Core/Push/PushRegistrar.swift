import Foundation
import UIKit

/// Turning push off (revoked permission or the reader's switch) goes through
/// `PATCH /devices/:device_id`, never `DELETE`: the device registration must survive.
@MainActor
final class PushRegistrar {
    static let shared = PushRegistrar()

    nonisolated enum Outcome: Equatable, Sendable {
        case registered(String)
        case skipped(SkipReason)
        case failed
    }

    nonisolated enum SkipReason: Equatable, Sendable {
        case notConfigured, notAsked, permission
    }

    nonisolated enum SwitchOutcome: Equatable, Sendable {
        case enabled, disabled, permissionDenied, unavailable
    }

    struct Dependencies: Sendable {
        let devices: any DevicePushClientProtocol
        let permission: any NotificationPermissionProviding
        let preferences: any NotificationLocalPreferenceProviding
        var requestDeviceToken: @MainActor @Sendable () -> Void = {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    var activity: ActivityReporter = .disabled
    private var dependencies: Dependencies?
    private var lastRegisteredToken: String?
    private var serverPushEnabled: Bool?
    private var deviceTokenWaiters: [CheckedContinuation<Data?, Never>] = []
    private var deviceToken: Data?
    private var inFlight: Task<Outcome, Never>?

    func configure(_ dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var isConfigured: Bool { dependencies != nil }

    // MARK: - App delegate

    func didRegister(deviceToken: Data) {
        let rotated = self.deviceToken != nil && self.deviceToken != deviceToken
        self.deviceToken = deviceToken
        resume(with: deviceToken)
        if rotated { Task { _ = await self.register(force: true) } }
    }

    func didFailToRegister() {
        resume(with: nil)
    }

    // MARK: - Registration

    @discardableResult
    func register(prompt: Bool = false, force: Bool = false) async -> Outcome {
        if let inFlight, !prompt, !force { return await inFlight.value }
        let task = Task { await self.run(prompt: prompt, force: force) }
        inFlight = task
        let outcome = await task.value
        if inFlight == task { inFlight = nil }
        return outcome
    }

    func setEnabled(_ enabled: Bool) async throws -> SwitchOutcome {
        guard let dependencies else { return .unavailable }
        await dependencies.preferences.setPushEnabled(enabled)
        if !enabled {
            _ = try await reconcile(false)
            return .disabled
        }
        switch await dependencies.permission.status() {
        case .unavailable: return .unavailable
        case .denied: return .permissionDenied
        default: break
        }
        switch await register(prompt: true) {
        case .registered: return .enabled
        case .skipped(.notConfigured): return .unavailable
        case .skipped: return .permissionDenied
        case .failed: throw PushRegistrationError.failed
        }
    }

    /// No request: the server retires this install's registration itself when the session ends.
    func forget() async {
        lastRegisteredToken = nil
        serverPushEnabled = nil
        await dependencies?.preferences.setPushEnabled(true)
    }

    private func run(prompt: Bool, force: Bool) async -> Outcome {
        guard let dependencies else { return .skipped(.notConfigured) }
        var permission = await dependencies.permission.status()
        let prompted = permission == .undetermined
        if prompted {
            guard prompt else { return .skipped(.notAsked) }
            permission = await dependencies.permission.requestAuthorization()
        }
        if prompt {
            activity(.pushPermissionResult, ["status": .string(permission.rawValue), "prompted": .bool(prompted)])
        }
        guard permission == .granted else {
            _ = try? await reconcile(false)
            return .skipped(.permission)
        }
        do {
            guard let deviceToken = await awaitDeviceToken(dependencies) else {
                activity(.pushRegisterError, ["stage": .string("device_token")])
                return .failed
            }
            let token = APNsDeviceToken.hex(deviceToken)
            if force || token != lastRegisteredToken {
                try await send(token, dependencies)
            }
            try await applyReaderSwitch(token, dependencies)
            return .registered(token)
        } catch {
            activity(.pushRegisterError, ["stage": .string("server")])
            return .failed
        }
    }

    private func send(_ token: String, _ dependencies: Dependencies) async throws {
        let result = try await dependencies.devices.register(pushToken: token)
        lastRegisteredToken = token
        serverPushEnabled = result.pushEnabled
    }

    private func applyReaderSwitch(_ token: String, _ dependencies: Dependencies) async throws {
        let wanted = PushSwitchRules.wantedServerPush(
            userEnabled: await dependencies.preferences.pushEnabled(),
            permission: .granted
        )
        if try await reconcile(wanted) == .notRegistered {
            try await send(token, dependencies)
            _ = try await reconcile(wanted)
        }
    }

    private func reconcile(_ wanted: Bool) async throws -> PushSwitchRules.Reconcile {
        guard let dependencies else { return .unchanged }
        if serverPushEnabled == wanted { return .unchanged }
        do {
            serverPushEnabled = try await dependencies.devices.setPushEnabled(wanted)
            return .updated
        } catch {
            serverPushEnabled = nil
            if wanted, (error as? BackendAPIError)?.statusCode == 404 { return .notRegistered }
            throw error
        }
    }

    private func awaitDeviceToken(_ dependencies: Dependencies) async -> Data? {
        if let deviceToken { return deviceToken }
        return await withCheckedContinuation { continuation in
            deviceTokenWaiters.append(continuation)
            if deviceTokenWaiters.count == 1 {
                dependencies.requestDeviceToken()
                // APNs never answering (no network at launch) must not hang the chain.
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(30))
                    self?.resume(with: nil)
                }
            }
        }
    }

    private func resume(with token: Data?) {
        let waiters = deviceTokenWaiters
        deviceTokenWaiters = []
        waiters.forEach { $0.resume(returning: token) }
    }
}

nonisolated enum PushRegistrationError: Error { case failed }

nonisolated enum APNsDeviceToken {
    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}

nonisolated enum PushSwitchRules {
    enum Reconcile: Equatable { case unchanged, updated, notRegistered }

    static func wantedServerPush(userEnabled: Bool, permission: PushPermissionState) -> Bool {
        userEnabled && permission == .granted
    }
}
