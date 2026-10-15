import Foundation

/// Never `Locale.current`: iOS narrows that to the languages the app bundle declares, so an
/// Arabic or Japanese device would read as English although the backend serves its strings.
nonisolated enum DeviceLanguage {
    static var identifier: String {
        Locale.preferredLanguages.first ?? Locale.autoupdatingCurrent.identifier
    }
}
