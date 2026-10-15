import SwiftUI

struct Pill: View {
    enum Tone {
        case accent
        case success
        case warning
        case danger
        case neutral
    }

    enum Size {
        case compact
        case regular
    }

    let text: String
    var tone: Tone = .accent
    var size: Size = .regular

    init(_ text: String, tone: Tone = .accent, size: Size = .regular) {
        self.text = text
        self.tone = tone
        self.size = size
    }

    var body: some View {
        Text(text)
            .appText(AppType.label, tracking: size == .compact ? 0 : nil)
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, size == .compact ? 8 : 9)
            .padding(.vertical, size == .compact ? 5 : 6)
            .background(background, in: RoundedRectangle(cornerRadius: AppRadius.badge))
    }

    private var background: Color {
        switch tone {
        case .accent: AppColor.accentSoft
        case .success: AppColor.successSoft
        case .warning: AppColor.warningSoft
        case .danger: AppColor.dangerSoft
        case .neutral: AppColor.fillSecondary
        }
    }

    private var foreground: Color {
        switch tone {
        case .accent: AppColor.accent
        case .success: AppColor.success
        case .warning: AppColor.warning
        case .danger: AppColor.danger
        case .neutral: AppColor.textTertiary
        }
    }
}
