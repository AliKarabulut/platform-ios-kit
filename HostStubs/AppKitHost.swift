// Host contract — reference implementation (QuizRead's values).
//
// The kit's sources compile inside each app target. The app supplies these names; copy this file
// into the app and change the values. Changing a storage value after a release orphans what the
// previous build stored.
import Foundation

nonisolated enum AppKitHost {
    /// Prefix of UserDefaults keys, Keychain account names and cache file names.
    static let storagePrefix = "quizread"
    /// Folder under Application Support / Caches for the kit's files.
    static let storageDirectoryName = "QuizRead"
    /// `Logger` subsystem prefix.
    static let logSubsystem = "com.quizread"
    /// Store product ids are `<prefix>.<language>.plus.<period>`.
    static let storeProductPrefix = "com.quizread"
}
