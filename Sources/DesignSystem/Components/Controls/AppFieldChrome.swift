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

    // Mirrors isFocused/isInvalid in a transaction of its own. Animating the
    // inputs directly also springs any layout change of the same update (the
    // keyboard lifting the field, an error line pushing it down), so the ring
    // trailed behind the field instead of moving with it.
    @State private var shownFocus = false
    @State private var shownInvalid = false

    private static let ringWidth: CGFloat = 1.5
    private static let haloWidth: CGFloat = 3.5

    func body(content: Content) -> some View {
        Group {
            switch style {
            case .standard: standard(content)
            case .search: search(content)
            }
        }
        .onAppear {
            shownFocus = isFocused
            shownInvalid = isInvalid
        }
        .onChange(of: isFocused) { focused in
            withAnimation(animation) { shownFocus = focused }
        }
        .onChange(of: isInvalid) { invalid in
            withAnimation(animation) { shownInvalid = invalid }
        }
    }

    private func search(_ content: Content) -> some View {
        content
            .background(fillColor, in: Capsule())
            .overlay {
                Capsule().strokeBorder(
                    shownInvalid ? AppColor.danger : (shownFocus ? AppColor.accent : AppColor.separator),
                    lineWidth: shownFocus || shownInvalid ? 1 : 0.5
                )
            }
            .shadow(
                color: (shownFocus ? AppColor.accent.opacity(0.22) : Color.black.opacity(0.06)),
                radius: shownFocus ? 10 : 6,
                y: shownFocus ? 4 : 2
            )
            .scaleEffect(shownFocus && !reduceMotion ? 1.01 : 1)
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
    }

    private var isRinged: Bool { shownFocus || shownInvalid }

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
        if shownInvalid { return AppColor.danger }
        if shownFocus { return AppColor.accent }
        return showsRestingBorder ? AppColor.separator : .clear
    }

    private var haloColor: Color {
        (shownInvalid ? AppColor.danger : AppColor.accent).opacity(0.18)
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
