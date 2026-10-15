import SwiftUI
import UIKit

struct FilterMenuButton: View {
    let title: String
    let value: String
    let isActive: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            AppHaptics.play()
            action()
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .appText(AppType.subhead, size: 14, weight: .regular, lineHeight: 18, tracking: 0)
                    .foregroundStyle(isActive ? AppColor.accent.opacity(0.8) : AppColor.textTertiary)
                Text(value)
                    .appText(AppType.subhead, size: 14, weight: .semibold, lineHeight: 18, tracking: 0)
                    .foregroundStyle(isActive ? AppColor.accent : AppColor.text)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(isActive ? AppColor.accent : AppColor.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 38)
            .background(isActive ? AppColor.accentSoft : AppColor.surface, in: Capsule())
            .overlay {
                Capsule().strokeBorder(isActive ? AppColor.accent.opacity(0.35) : AppColor.separator, lineWidth: 0.5)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(FadeButtonStyle(pressedOpacity: 0.7))
        .accessibilityLabel("\(title), \(value)")
    }
}

struct FilterOptionList: View {
    struct Option: Identifiable {
        let id: String
        let title: String
        var detail: String?
        var dimmed = false
    }

    let options: [Option]
    let selection: String
    let onSelect: @MainActor (String) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    if index > 0 {
                        Rectangle().fill(AppColor.separator).frame(height: 0.5)
                    }
                    row(option)
                }
            }
            .padding(.horizontal, AppSpacing.four)
            .padding(.bottom, AppSpacing.seven)
        }
        .scrollIndicators(.hidden)
    }

    private func row(_ option: Option) -> some View {
        let selected = option.id == selection
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            onSelect(option.id)
        } label: {
            HStack(spacing: AppSpacing.three) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title)
                        .appText(AppType.body, size: 16, weight: selected ? .semibold : .regular, lineHeight: 21)
                        .foregroundStyle(selected ? AppColor.accent : AppColor.text)
                    if let detail = option.detail {
                        Text(detail)
                            .appText(AppType.caption, lineHeight: 16)
                            .foregroundStyle(AppColor.textTertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(AppColor.accent)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 50)
            .contentShape(Rectangle())
            .opacity(option.dimmed && !selected ? 0.45 : 1)
        }
        .buttonStyle(FadeButtonStyle(pressedOpacity: 0.6))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
