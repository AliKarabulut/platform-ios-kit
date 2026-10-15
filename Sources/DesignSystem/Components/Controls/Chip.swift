import SwiftUI

struct Chip: View {
    enum Size {
        case compact
        case regular
    }

    let label: String
    var accessibilityLabel: String?
    var isSelected = false
    var size: Size = .regular
    var onPress: (@MainActor () -> Void)?

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let onPress {
            Button {
                AppHaptics.play(.selection)
                onPress()
            } label: {
                surface
            }
            .buttonStyle(FadeButtonStyle(pressedOpacity: 0.68))
            .accessibilityLabel(accessibilityLabel ?? label)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            surface
                .accessibilityLabel(accessibilityLabel ?? label)
        }
    }

    private var surface: some View {
        Text(label)
            .appText(
                AppType.subhead,
                size: size == .compact ? 13 : nil,
                lineHeight: size == .compact ? 18 : nil,
                tracking: size == .compact ? 0 : nil
            )
            .foregroundStyle(isSelected ? AppColor.accentInk : AppColor.text)
            .lineLimit(1)
            .padding(.horizontal, size == .compact ? 13 : AppSpacing.four)
            .frame(minHeight: size == .compact ? 27 : 44)
            .background(isSelected ? AppColor.accent : AppColor.surface, in: Capsule())
            .overlay {
                Capsule().strokeBorder(
                    isSelected ? AppColor.accent : AppColor.separator,
                    lineWidth: AppLayout.hairline(displayScale: displayScale)
                )
            }
    }
}
