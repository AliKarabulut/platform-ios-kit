import SwiftUI

nonisolated enum AppSpacing {
    static let half: CGFloat = 2
    static let one: CGFloat = 4
    static let two: CGFloat = 8
    static let three: CGFloat = 12
    static let four: CGFloat = 16
    static let five: CGFloat = 20
    static let six: CGFloat = 24
    static let seven: CGFloat = 32
    static let eight: CGFloat = 40
    static let nine: CGFloat = 48
    static let ten: CGFloat = 64
}

nonisolated enum AppRadius {
    static let badge: CGFloat = 6
    static let field: CGFloat = 10
    static let button: CGFloat = 13
    static let card: CGFloat = 16
    static let cardLarge: CGFloat = 20
    static let sheet: CGFloat = 20
    static let modal: CGFloat = 18
}

nonisolated enum AppLayout {
    static let maximumContentWidth: CGFloat = 800
    static let minimumTouchTarget: CGFloat = 44
    /// Bottom padding a tab screen's scroll content needs to clear the floating tab bar.
    static let tabBarClearance: CGFloat = 116
}

@MainActor
enum AppWindow {
    /// The size of the app's key window. On iPad the app can run in a resized or split window, so
    /// `UIScreen.main.bounds` overstates the space a layout has; size from this instead.
    static var size: CGSize? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .compactMap(\.keyWindow)
            .first?
            .bounds.size
    }

    /// The display scale of the app's key window (2 when there is none yet).
    static var scale: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .compactMap(\.keyWindow)
            .first?
            .traitCollection.displayScale ?? 2
    }
}
