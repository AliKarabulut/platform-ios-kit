import Foundation
import UserNotifications

nonisolated enum PushPermissionState: String, Equatable, Sendable {
    case granted, denied, undetermined, unavailable
}

nonisolated protocol NotificationPermissionProviding: Sendable {
    func status() async -> PushPermissionState
    func requestAuthorization() async -> PushPermissionState
}

nonisolated struct SystemNotificationPermissionProvider: NotificationPermissionProviding {
    func status() async -> PushPermissionState {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .granted
        case .denied: return .denied
        case .notDetermined: return .undetermined
        @unknown default: return .unavailable
        }
    }

    func requestAuthorization() async -> PushPermissionState {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
        return await status()
    }
}

nonisolated protocol NotificationLocalPreferenceProviding: Sendable {
    func pushEnabled() async -> Bool
    func setPushEnabled(_ enabled: Bool) async
    func liveActivityEnabled() async -> Bool
    func setLiveActivityEnabled(_ enabled: Bool) async
}

/// The device's own push and Live Activity switches, kept under the host app's storage prefix.
actor NotificationLocalPreferences: NotificationLocalPreferenceProviding {
    private let defaults: UserDefaults
    private let pushKey = "\(AppKitHost.storagePrefix).notifications.push-enabled.v1"
    private let liveActivityKey = "\(AppKitHost.storagePrefix).reading-live-activity.enabled.v1"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func pushEnabled() -> Bool { defaults.object(forKey: pushKey) == nil ? true : defaults.bool(forKey: pushKey) }
    func setPushEnabled(_ enabled: Bool) { defaults.set(enabled, forKey: pushKey) }
    func liveActivityEnabled() -> Bool {
        defaults.object(forKey: liveActivityKey) == nil ? true : defaults.bool(forKey: liveActivityKey)
    }
    func setLiveActivityEnabled(_ enabled: Bool) { defaults.set(enabled, forKey: liveActivityKey) }
}
