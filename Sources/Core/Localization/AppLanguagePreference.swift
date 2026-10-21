import Foundation

/// An explicit interface language or the device-language choice. Commit only after the backend
/// accepts it; the notification lets the host activate text, locale and layout direction together.
enum AppLanguagePreference {
    static let storageKey = "\(AppKitHost.storagePrefix).locale-preference.v1"
    static let system = "system"
    static let didChange = Notification.Name("\(AppKitHost.storagePrefix).interface-language.changed")

    static var stored: String {
        UserDefaults.standard.string(forKey: storageKey) ?? system
    }

    /// Never `Locale.current`, which iOS narrows to the bundle's declared languages.
    static var activeLocale: String {
        let choice = stored
        return choice == system ? DeviceLanguage.identifier : choice
    }

    static func store(_ code: String) {
        UserDefaults.standard.set(code, forKey: storageKey)
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
