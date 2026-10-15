import Foundation

nonisolated extension String {
    /// NFC, with every run of whitespace collapsed to one space.
    var normalizedWrittenText: String {
        precomposedStringWithCanonicalMapping
            .split(whereSeparator: \Character.isWhitespace)
            .joined(separator: " ")
    }
}
