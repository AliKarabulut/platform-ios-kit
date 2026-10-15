import SwiftUI

struct AppCardModifier: ViewModifier {
    var cornerRadius: CGFloat = AppRadius.card
    var showsBorder = true

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        content
            .background(AppColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay {
                if showsBorder {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(AppColor.separator, lineWidth: AppLayout.hairline(displayScale: displayScale))
                }
            }
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.24 : 0.07), radius: 3, y: 1)
    }
}

struct PressableCardStyle: ButtonStyle {
    var cornerRadius: CGFloat = AppRadius.card
    var pressedOpacity: CGFloat = 0.7
    var showsBorder = true

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(AppCardModifier(cornerRadius: cornerRadius, showsBorder: showsBorder))
            .opacity(isEnabled ? (configuration.isPressed ? pressedOpacity : 1) : 0.45)
    }
}

struct FadeButtonStyle: ButtonStyle {
    var pressedOpacity: CGFloat = 0.72

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? pressedOpacity : 1)
    }
}

extension View {
    func appCard(cornerRadius: CGFloat = AppRadius.card, showsBorder: Bool = true) -> some View {
        modifier(AppCardModifier(cornerRadius: cornerRadius, showsBorder: showsBorder))
    }
}

extension AppLayout {
    nonisolated static func hairline(displayScale: CGFloat) -> CGFloat {
        1 / max(displayScale, 1)
    }
}
