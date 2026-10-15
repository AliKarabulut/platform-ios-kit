import SwiftUI
import UIKit

nonisolated enum AppType {
    struct Role: Equatable, Sendable {
        let size: CGFloat
        let weight: Font.Weight
        let tracking: CGFloat
        let lineHeight: CGFloat
        let textStyle: Font.TextStyle
    }

    static let largeTitle = Role(size: 34, weight: .bold, tracking: -0.9, lineHeight: 41, textStyle: .largeTitle)
    static let title = Role(size: 28, weight: .bold, tracking: -0.8, lineHeight: 34, textStyle: .title)
    static let sectionTitle = Role(size: 20, weight: .bold, tracking: -0.4, lineHeight: 24, textStyle: .title3)
    static let headline = Role(size: 17, weight: .semibold, tracking: -0.2, lineHeight: 22, textStyle: .headline)
    static let body = Role(size: 17, weight: .regular, tracking: 0, lineHeight: 23, textStyle: .body)
    static let subhead = Role(size: 15, weight: .semibold, tracking: 0, lineHeight: 20, textStyle: .subheadline)
    static let footnote = Role(size: 13, weight: .regular, tracking: 0, lineHeight: 18, textStyle: .footnote)
    static let caption = Role(size: 12, weight: .regular, tracking: 0, lineHeight: 17, textStyle: .caption)
    static let label = Role(size: 11, weight: .semibold, tracking: 0.66, lineHeight: 14, textStyle: .caption2)

    static let maximumScale: CGFloat = 1.6

    @MainActor
    static func scale(for dynamicTypeSize: DynamicTypeSize, textStyle: Font.TextStyle) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: dynamicTypeSize.contentSizeCategory)
        let metrics = UIFontMetrics(forTextStyle: textStyle.uiTextStyle)
        let scaled = metrics.scaledValue(for: 100, compatibleWith: traits) / 100
        return min(max(scaled, 0.5), maximumScale)
    }
}

struct AppTextModifier: ViewModifier {
    let role: AppType.Role
    var size: CGFloat?
    var weight: Font.Weight?
    var lineHeight: CGFloat?
    var tracking: CGFloat?
    var design: Font.Design = .default

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        let scale = AppType.scale(for: dynamicTypeSize, textStyle: role.textStyle)
        let fontSize = (size ?? role.size) * scale
        let targetLineHeight = (lineHeight ?? role.lineHeight) * scale
        let naturalLineHeight = UIFont.systemFont(ofSize: fontSize).lineHeight
        let leading = targetLineHeight - naturalLineHeight
        content
            .font(.system(size: fontSize, weight: weight ?? role.weight, design: design))
            .tracking(tracking ?? role.tracking)
            .lineSpacing(max(0, leading))
            .padding(.vertical, leading / 2)
    }
}

extension View {
    func appText(
        _ role: AppType.Role,
        size: CGFloat? = nil,
        weight: Font.Weight? = nil,
        lineHeight: CGFloat? = nil,
        tracking: CGFloat? = nil,
        design: Font.Design = .default
    ) -> some View {
        modifier(AppTextModifier(role: role, size: size, weight: weight, lineHeight: lineHeight, tracking: tracking, design: design))
    }
}

private extension DynamicTypeSize {
    var contentSizeCategory: UIContentSizeCategory {
        switch self {
        case .xSmall: .extraSmall
        case .small: .small
        case .medium: .medium
        case .large: .large
        case .xLarge: .extraLarge
        case .xxLarge: .extraExtraLarge
        case .xxxLarge: .extraExtraExtraLarge
        case .accessibility1: .accessibilityMedium
        case .accessibility2: .accessibilityLarge
        case .accessibility3: .accessibilityExtraLarge
        case .accessibility4: .accessibilityExtraExtraLarge
        case .accessibility5: .accessibilityExtraExtraExtraLarge
        @unknown default: .large
        }
    }
}

private extension Font.TextStyle {
    var uiTextStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        @unknown default: .body
        }
    }
}
