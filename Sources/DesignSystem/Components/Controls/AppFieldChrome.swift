import SwiftUI

struct AppFieldChrome: ViewModifier {
    enum Fill {
        case secondary
        case surface
    }

    enum Style {
        case standard
        case search
    }

    let isFocused: Bool
    var isInvalid = false
    var style: Style = .standard
    var fill: Fill = .secondary
    var cornerRadius: CGFloat = AppRadius.field
    var showsRestingBorder = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let ringWidth: CGFloat = 1.5
    private static let haloWidth: CGFloat = 3.5

    func body(content: Content) -> some View {
        switch style {
        case .standard: standard(content)
        case .search: search(content)
        }
    }

    private func search(_ content: Content) -> some View {
        content
            .background(fillColor, in: Capsule())
            .overlay {
                Capsule().strokeBorder(
                    isInvalid ? AppColor.danger : (isFocused ? AppColor.accent : AppColor.separator),
                    lineWidth: isFocused || isInvalid ? 1 : 0.5
                )
            }
            .shadow(
                color: (isFocused ? AppColor.accent.opacity(0.22) : Color.black.opacity(0.06)),
                radius: isFocused ? 10 : 6,
                y: isFocused ? 4 : 2
            )
            .scaleEffect(isFocused && !reduceMotion ? 1.01 : 1)
            .animation(animation, value: isFocused)
            .animation(animation, value: isInvalid)
    }

    private func standard(_ content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return content
            .background(fillColor, in: shape)
            .overlay {
                shape.strokeBorder(ringColor, lineWidth: isRinged ? Self.ringWidth : 0.5)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius + Self.haloWidth, style: .continuous)
                    .strokeBorder(haloColor, lineWidth: Self.haloWidth)
                    .padding(-Self.haloWidth)
                    .scaleEffect(isRinged || reduceMotion ? 1 : 0.97)
                    .opacity(isRinged ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .animation(animation, value: isFocused)
            .animation(animation, value: isInvalid)
    }

    private var isRinged: Bool { isFocused || isInvalid }

    private var animation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.32, dampingFraction: 0.78)
    }

    private var fillColor: Color {
        switch fill {
        case .secondary: AppColor.fillSecondary
        case .surface: AppColor.surface
        }
    }

    private var ringColor: Color {
        if isInvalid { return AppColor.danger }
        if isFocused { return AppColor.accent }
        return showsRestingBorder ? AppColor.separator : .clear
    }

    private var haloColor: Color {
        (isInvalid ? AppColor.danger : AppColor.accent).opacity(0.18)
    }
}

extension View {
    func appFieldChrome(
        isFocused: Bool,
        isInvalid: Bool = false,
        style: AppFieldChrome.Style = .standard,
        fill: AppFieldChrome.Fill = .secondary,
        cornerRadius: CGFloat = AppRadius.field,
        showsRestingBorder: Bool = false
    ) -> some View {
        modifier(AppFieldChrome(
            isFocused: isFocused,
            isInvalid: isInvalid,
            style: style,
            fill: fill,
            cornerRadius: cornerRadius,
            showsRestingBorder: showsRestingBorder
        ))
    }
}
