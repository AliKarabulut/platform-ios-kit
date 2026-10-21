import SwiftUI
import UIKit

struct AuthButton<Icon: View>: View {
    let title: String
    let backgroundColor: Color
    let foregroundColor: Color
    var borderColor: Color
    var loadingLabel = ""
    var isLoading = false
    var isDisabled = false
    @ViewBuilder var icon: () -> Icon
    var action: @MainActor () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            action()
        } label: {
            HStack(spacing: AppSpacing.three) {
                icon()
                Text(title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
            }
            .opacity(isLoading ? 0 : 1)
            .overlay {
                if isLoading {
                    ProgressView()
                        .tint(foregroundColor)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, AppSpacing.four)
            .padding(.vertical, AppSpacing.two)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(backgroundColor, in: RoundedRectangle(cornerRadius: AppRadius.button))
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.button)
                    .stroke(borderColor, lineWidth: 0.5)
            }
            .contentShape(RoundedRectangle(cornerRadius: AppRadius.button))
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(isDisabled || isLoading)
        .opacity(isDisabled && !isLoading ? 0.6 : 1)
        .accessibilityLabel(title)
        .accessibilityValue(isLoading ? loadingLabel : "")
    }
}

extension AuthButton where Icon == GoogleLogo {
    static func google(
        title: String,
        loadingLabel: String = "",
        isLoading: Bool = false,
        isDisabled: Bool = false,
        action: @escaping @MainActor () -> Void
    ) -> AuthButton<GoogleLogo> {
        AuthButton(
            title: title,
            backgroundColor: AppColor.surface,
            foregroundColor: AppColor.text,
            borderColor: AppColor.separator,
            loadingLabel: loadingLabel,
            isLoading: isLoading,
            isDisabled: isDisabled,
            icon: { GoogleLogo() },
            action: action
        )
    }
}

extension AuthButton where Icon == AppleLogo {
    static func apple(
        title: String,
        colorScheme: ColorScheme,
        loadingLabel: String = "",
        isLoading: Bool = false,
        isDisabled: Bool = false,
        action: @escaping @MainActor () -> Void
    ) -> AuthButton<AppleLogo> {
        let isDark = colorScheme == .dark
        return AuthButton(
            title: title,
            backgroundColor: isDark ? .white : .black,
            foregroundColor: isDark ? .black : .white,
            borderColor: .clear,
            loadingLabel: loadingLabel,
            isLoading: isLoading,
            isDisabled: isDisabled,
            icon: { AppleLogo() },
            action: action
        )
    }
}

struct AppleLogo: View {
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: "apple.logo")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .offset(y: -1)
            .accessibilityHidden(true)
    }
}

struct GoogleLogo: View {
    var size: CGFloat = 20

    var body: some View {
        Canvas { context, canvasSize in
            let transform = CGAffineTransform(
                scaleX: canvasSize.width / 48,
                y: canvasSize.height / 48
            )
            context.fill(redPath.applying(transform), with: .color(Color(red: 234 / 255, green: 67 / 255, blue: 53 / 255)))
            context.fill(bluePath.applying(transform), with: .color(Color(red: 66 / 255, green: 133 / 255, blue: 244 / 255)))
            context.fill(yellowPath.applying(transform), with: .color(Color(red: 251 / 255, green: 188 / 255, blue: 5 / 255)))
            context.fill(greenPath.applying(transform), with: .color(Color(red: 52 / 255, green: 168 / 255, blue: 83 / 255)))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var redPath: Path {
        var path = Path()
        path.move(to: CGPoint(x: 24, y: 9.5))
        path.addCurve(to: CGPoint(x: 33.21, y: 13.1), control1: CGPoint(x: 27.54, y: 9.5), control2: CGPoint(x: 30.71, y: 10.72))
        path.addLine(to: CGPoint(x: 40.06, y: 6.25))
        path.addCurve(to: CGPoint(x: 24, y: 0), control1: CGPoint(x: 35.9, y: 2.38), control2: CGPoint(x: 30.47, y: 0))
        path.addCurve(to: CGPoint(x: 2.56, y: 13.22), control1: CGPoint(x: 14.62, y: 0), control2: CGPoint(x: 6.51, y: 5.38))
        path.addLine(to: CGPoint(x: 10.54, y: 19.41))
        path.addCurve(to: CGPoint(x: 24, y: 9.5), control1: CGPoint(x: 12.43, y: 13.72), control2: CGPoint(x: 17.74, y: 9.5))
        path.closeSubpath()
        return path
    }

    private var bluePath: Path {
        var path = Path()
        path.move(to: CGPoint(x: 46.98, y: 24.55))
        path.addCurve(to: CGPoint(x: 46.6, y: 20), control1: CGPoint(x: 46.98, y: 22.98), control2: CGPoint(x: 46.83, y: 21.46))
        path.addLine(to: CGPoint(x: 24, y: 20))
        path.addLine(to: CGPoint(x: 24, y: 29.02))
        path.addLine(to: CGPoint(x: 36.94, y: 29.02))
        path.addCurve(to: CGPoint(x: 32.16, y: 36.2), control1: CGPoint(x: 36.36, y: 31.98), control2: CGPoint(x: 34.68, y: 34.5))
        path.addLine(to: CGPoint(x: 39.89, y: 42.2))
        path.addCurve(to: CGPoint(x: 46.98, y: 24.55), control1: CGPoint(x: 44.4, y: 38.02), control2: CGPoint(x: 46.98, y: 31.84))
        path.closeSubpath()
        return path
    }

    private var yellowPath: Path {
        var path = Path()
        path.move(to: CGPoint(x: 10.53, y: 28.59))
        path.addCurve(to: CGPoint(x: 10.53, y: 19.41), control1: CGPoint(x: 9.57, y: 25.69), control2: CGPoint(x: 9.57, y: 22.31))
        path.addLine(to: CGPoint(x: 2.55, y: 13.22))
        path.addCurve(to: CGPoint(x: 2.56, y: 34.78), control1: CGPoint(x: -0.85, y: 19.98), control2: CGPoint(x: -0.85, y: 28.02))
        path.addLine(to: CGPoint(x: 10.53, y: 28.59))
        path.closeSubpath()
        return path
    }

    private var greenPath: Path {
        var path = Path()
        path.move(to: CGPoint(x: 24, y: 48))
        path.addCurve(to: CGPoint(x: 39.89, y: 42.19), control1: CGPoint(x: 30.48, y: 48), control2: CGPoint(x: 35.93, y: 45.87))
        path.addLine(to: CGPoint(x: 32.16, y: 36.19))
        path.addCurve(to: CGPoint(x: 10.53, y: 28.58), control1: CGPoint(x: 24.19, y: 41.57), control2: CGPoint(x: 13.69, y: 37.98))
        path.addLine(to: CGPoint(x: 2.55, y: 34.77))
        path.addCurve(to: CGPoint(x: 24, y: 48), control1: CGPoint(x: 6.51, y: 42.62), control2: CGPoint(x: 14.62, y: 48))
        path.closeSubpath()
        return path
    }
}
