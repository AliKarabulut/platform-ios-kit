import SwiftUI

struct SectionHeader: View {
    let title: String
    var actionTitle: String?
    var accessibilityHint: String?
    var action: (@MainActor () -> Void)?

    var body: some View {
        if let actionTitle, let action {
            Button {
                AppHaptics.play()
                action()
            } label: {
                HStack(spacing: AppSpacing.two) {
                    titleText
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 2) {
                        Text(actionTitle)
                            .appText(AppType.subhead, size: 15, weight: .medium, lineHeight: 18)
                        Image(systemName: "chevron.forward")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.top, 1)
                    }
                    .foregroundStyle(AppColor.accent)
                    .lineLimit(1)
                    .fixedSize()
                }
                .frame(minHeight: 44)
                .padding(.horizontal, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(FadeButtonStyle(pressedOpacity: 0.6))
            .accessibilityLabel("\(title), \(actionTitle)")
            .accessibilityHint(accessibilityHint ?? "")
            .accessibilityAddTraits(.isHeader)
        } else {
            titleText
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 2)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var titleText: some View {
        Text(title)
            .appText(AppType.sectionTitle, lineHeight: 24)
            .foregroundStyle(AppColor.text)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}
