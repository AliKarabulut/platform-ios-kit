import SwiftUI

struct ContentState: View {
    struct Action {
        let title: String
        let action: @MainActor () -> Void
    }

    enum Tone {
        case neutral
        case accent
        case success
        case warning
        case danger
    }

    var systemImage = "tray"
    var tone: Tone = .neutral
    let title: String
    var message: String?
    var code: String?
    var primaryAction: Action?
    var secondaryAction: Action?
    var isCompact = false

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: systemImage)
                .font(.system(size: 28))
                .foregroundStyle(toneColor)
                .frame(width: 64, height: 64)
                .background(toneBackground, in: RoundedRectangle(cornerRadius: AppRadius.cardLarge))
                .padding(.bottom, AppSpacing.four)
                .accessibilityHidden(true)

            Text(title)
                .appText(AppType.sectionTitle)
                .foregroundStyle(AppColor.text)
                .multilineTextAlignment(.center)

            if let message {
                Text(message)
                    .appText(AppType.subhead, weight: .regular, lineHeight: 21)
                    .foregroundStyle(AppColor.textTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                    .padding(.top, AppSpacing.two)
            }

            if let code {
                Text(code)
                    .appText(AppType.caption)
                    .foregroundStyle(AppColor.textQuaternary)
                    .padding(.top, AppSpacing.three)
            }

            if let primaryAction {
                PrimaryButton(title: primaryAction.title, action: primaryAction.action)
                    .frame(maxWidth: 360)
                    .padding(.top, AppSpacing.four)
            }

            if let secondaryAction {
                PrimaryButton(title: secondaryAction.title, variant: .secondary, action: secondaryAction.action)
                    .frame(maxWidth: 360)
                    .padding(.top, AppSpacing.four)
            }
        }
        .frame(maxWidth: .infinity, minHeight: isCompact ? 220 : 300)
        .padding(.horizontal, AppSpacing.six)
        .padding(.vertical, isCompact ? AppSpacing.six : AppSpacing.eight)
    }

    private var toneColor: Color {
        switch tone {
        case .neutral: AppColor.textTertiary
        case .accent: AppColor.accent
        case .success: AppColor.success
        case .warning: AppColor.warning
        case .danger: AppColor.danger
        }
    }

    private var toneBackground: Color {
        switch tone {
        case .neutral: AppColor.fillSecondary
        case .accent: AppColor.accentSoft
        case .success: AppColor.successSoft
        case .warning: AppColor.warningSoft
        case .danger: AppColor.dangerSoft
        }
    }
}
