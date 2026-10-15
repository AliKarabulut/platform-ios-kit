import SwiftUI

nonisolated enum TextDirection {
    static func isRightToLeft(_ languageCode: String) -> Bool {
        Locale.Language(identifier: languageCode).characterDirection == .rightToLeft
    }

    static func layoutDirection(of languageCode: String) -> LayoutDirection {
        isRightToLeft(languageCode) ? .rightToLeft : .leftToRight
    }
}
