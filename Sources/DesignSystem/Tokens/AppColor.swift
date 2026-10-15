import SwiftUI
import UIKit

/// One light/dark pair of a semantic colour. The host app defines every pair in its `AppTheme`.
nonisolated struct ThemeColor: Sendable {
    let light: UIColor
    let dark: UIColor

    init(light: UIColor, dark: UIColor) {
        self.light = light
        self.dark = dark
    }

    init(_ both: UIColor) {
        self.init(light: both, dark: both)
    }
}

/// Semantic colours. The values come from the host app's `AppTheme` (see `HostStubs/AppTheme.swift`
/// for the contract); components use only these names.
nonisolated enum AppColor {
    static let accentLight = Color(uiColor: AppTheme.accent.light)
    static let accentDark = Color(uiColor: AppTheme.accent.dark)
    static let accent = adaptive(AppTheme.accent)
    static let background = adaptive(AppTheme.background)
    static let surface = adaptive(AppTheme.surface)
    static let surfaceRaised = adaptive(AppTheme.surfaceRaised)
    static let segmentThumb = adaptive(AppTheme.segmentThumb)
    static let fillSecondary = adaptive(AppTheme.fillSecondary)
    static let separator = adaptive(AppTheme.separator)
    static let text = adaptive(AppTheme.text)
    static let textSecondary = adaptive(AppTheme.textSecondary)
    static let textTertiary = adaptive(AppTheme.textTertiary)
    static let textQuaternary = adaptive(AppTheme.textQuaternary)
    static let accentInk = adaptive(AppTheme.accentInk)
    static let accentSoft = adaptive(AppTheme.accentSoft)
    static let accentMuted = adaptive(AppTheme.accentMuted)
    static let success = adaptive(AppTheme.success)
    static let warning = adaptive(AppTheme.warning)
    static let successSoft = adaptive(AppTheme.successSoft)
    static let successInk = adaptive(AppTheme.successInk)
    static let warningSoft = adaptive(AppTheme.warningSoft)
    static let danger = adaptive(AppTheme.danger)
    static let dangerSoft = adaptive(AppTheme.dangerSoft)

    static func adaptive(_ color: ThemeColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? color.dark : color.light
        })
    }
}

extension UIColor {
    nonisolated convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: alpha
        )
    }
}
