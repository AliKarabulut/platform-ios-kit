import SwiftUI
import UIKit

struct PrimaryButton: View {
    enum Variant {
        case primary
        case secondary
        case danger
        case success
    }

    let title: String
    var systemImage: String?
    var variant: Variant = .primary
    var isLoading = false
    var isDisabled = false
    var font: Font = .headline
    var action: @MainActor () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            HStack(spacing: AppSpacing.two) {
                if isLoading {
                    ProgressView()
                        .tint(foregroundColor)
                } else if let systemImage {
                    AppIcon(systemName: systemImage, size: 18, weight: .semibold)
                }

                Text(title)
                    .font(font)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(foregroundColor)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, AppSpacing.four)
            .background(backgroundColor, in: RoundedRectangle(cornerRadius: AppRadius.button))
            .overlay {
                if variant == .secondary {
                    RoundedRectangle(cornerRadius: AppRadius.button)
                        .stroke(AppColor.separator, lineWidth: 0.5)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: AppRadius.button))
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(isDisabled || isLoading)
        .opacity(isDisabled ? 0.45 : 1)
        .accessibilityLabel(isLoading ? "\(title), loading" : title)
        .accessibilityValue(isLoading ? "Loading" : "")
    }

    private var backgroundColor: Color {
        switch variant {
        case .primary: AppColor.accent
        case .secondary: AppColor.surface
        case .danger: AppColor.dangerSoft
        case .success: AppColor.successSoft
        }
    }

    private var foregroundColor: Color {
        switch variant {
        case .primary: AppColor.accentInk
        case .secondary: AppColor.text
        case .danger: AppColor.danger
        case .success: AppColor.successInk
        }
    }
}

struct ScaleButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(
                reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 1),
                value: configuration.isPressed
            )
    }
}
