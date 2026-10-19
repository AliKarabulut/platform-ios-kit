import Foundation

/// The timezone the app sends the backend (`x-timezone`, sign-in device metadata, onboarding, push
/// registration, the account's `timezone` preference). The backend's ICU-derived schema accepts only
/// primary IANA identifiers, while older OS releases still report a few aliases (`Europe/Kiev`,
/// `Asia/Calcutta`), which it refuses; every identifier the app sends goes through
/// `canonicalIdentifier` first.
nonisolated enum DeviceTimezone {
    /// The device's current zone, canonical.
    static var current: String {
        canonicalIdentifier(TimeZone.autoupdatingCurrent.identifier) ?? "UTC"
    }

    /// `identifier` trimmed, with a known alias replaced by its primary identifier; nil when empty.
    static func canonicalIdentifier(_ identifier: String?) -> String? {
        guard let value = identifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty
        else { return nil }
        if value == "UTC" { return value }
        return aliases[value] ?? value
    }

    private static let aliases: [String: String] = [
        "Asia/Calcutta": "Asia/Kolkata",
        "Europe/Kiev": "Europe/Kyiv",
        "Turkey": "Europe/Istanbul",
        "US/Eastern": "America/New_York",
        "US/Central": "America/Chicago",
        "US/Mountain": "America/Denver",
        "US/Pacific": "America/Los_Angeles",
        "America/Argentina/Buenos_Aires": "America/Buenos_Aires",
    ]
}
