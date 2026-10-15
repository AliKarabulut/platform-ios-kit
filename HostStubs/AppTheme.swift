// Host contract — reference implementation (QuizRead's palette).
//
// Every semantic colour `AppColor` exposes is one `ThemeColor` here. Copy this file into the app
// and set the product's palette; components never take a raw colour.
import UIKit

nonisolated enum AppTheme {
    static let accent = ThemeColor(
        light: UIColor(red: 91 / 255, green: 91 / 255, blue: 214 / 255, alpha: 1),
        dark: UIColor(red: 123 / 255, green: 123 / 255, blue: 232 / 255, alpha: 1)
    )
    static let background = ThemeColor(light: .init(hex: 0xF2F2F7), dark: .black)
    static let surface = ThemeColor(light: .white, dark: .init(hex: 0x1C1C1E))
    static let surfaceRaised = ThemeColor(light: .white, dark: .init(hex: 0x2C2C2E))
    static let segmentThumb = ThemeColor(light: .white, dark: .init(hex: 0x3A3A3C))
    static let fillSecondary = ThemeColor(
        light: .init(white: 118 / 255, alpha: 0.12),
        dark: .init(white: 118 / 255, alpha: 0.24)
    )
    static let separator = ThemeColor(light: .init(white: 0, alpha: 0.10), dark: .init(white: 1, alpha: 0.16))
    static let text = ThemeColor(light: .black, dark: .white)
    static let textSecondary = ThemeColor(light: .init(hex: 0x3C3C43), dark: .init(hex: 0xE5E5EA))
    static let textTertiary = ThemeColor(light: .init(hex: 0x6E6E73), dark: .init(hex: 0x98989F))
    static let textQuaternary = ThemeColor(light: .init(hex: 0xC7C7CC), dark: .init(hex: 0x5A5A60))
    static let accentInk = ThemeColor(light: .white, dark: .black)
    static let accentSoft = ThemeColor(
        light: .init(hex: 0xEBEBFB),
        dark: .init(red: 123 / 255, green: 123 / 255, blue: 232 / 255, alpha: 0.20)
    )
    static let accentMuted = ThemeColor(light: .init(hex: 0xA5A5EC), dark: .init(hex: 0x4A4A8C))
    static let success = ThemeColor(light: .init(hex: 0x34C759), dark: .init(hex: 0x30D158))
    static let warning = ThemeColor(light: .init(hex: 0xFF9500), dark: .init(hex: 0xFF9F0A))
    static let successSoft = ThemeColor(
        light: .init(hex: 0xE6F7EA),
        dark: .init(red: 48 / 255, green: 209 / 255, blue: 88 / 255, alpha: 0.16)
    )
    static let successInk = ThemeColor(light: .init(hex: 0x248A3D), dark: .init(hex: 0x30D158))
    static let warningSoft = ThemeColor(
        light: .init(hex: 0xFFF1E5),
        dark: .init(red: 1, green: 159 / 255, blue: 10 / 255, alpha: 0.16)
    )
    static let danger = ThemeColor(light: .init(hex: 0xFF3B30), dark: .init(hex: 0xFF453A))
    static let dangerSoft = ThemeColor(
        light: .init(red: 1, green: 59 / 255, blue: 48 / 255, alpha: 0.10),
        dark: .init(red: 1, green: 69 / 255, blue: 58 / 255, alpha: 0.16)
    )
}
