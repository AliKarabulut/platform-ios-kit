import SwiftUI

/// A section title, optionally with a trailing tinted action ("See all ›"). The whole row is the
/// action's press target.
struct SectionHeader: View {
    let title: String
    var actionTitle: String?
    /// The action's trailing glyph; a chevron for "see all", or e.g. `plus` for "add all".
    var actionSystemImage = "chevron.forward"
    var accessibilityHint: String?
    /// The UI-test identifier of the action (or of the title when there is no action).
    var identifier: String?
    /// Lines the title may take; a header that shares its row with another may wrap.
    var titleLineLimit = 1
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
                        Image(systemName: actionSystemImage)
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
            .sectionHeaderIdentifier(identifier)
        } else {
            titleText
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 2)
                .accessibilityAddTraits(.isHeader)
                .sectionHeaderIdentifier(identifier)
        }
    }

    private var titleText: some View {
        Text(title)
            .appText(AppType.sectionTitle, lineHeight: 24)
            .foregroundStyle(AppColor.text)
            .lineLimit(titleLineLimit)
            .truncationMode(.tail)
    }
}

private extension View {
    @ViewBuilder
    func sectionHeaderIdentifier(_ identifier: String?) -> some View {
        if let identifier { accessibilityIdentifier(identifier) } else { self }
    }
}
