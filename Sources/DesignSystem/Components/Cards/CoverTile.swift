import SwiftUI

struct CoverTile: View {
    let url: URL?
    let width: CGFloat
    let title: String
    let meta: String
    var isLocked = false
    var lockedLabel = ""
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            AppHaptics.play()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                CoverImage(url: url, width: width, isLocked: isLocked)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .appText(AppType.subhead, size: 14.5, lineHeight: 18)
                        .foregroundStyle(AppColor.text)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        // A rail offers no height; without this the title stays on one line.
                        .fixedSize(horizontal: false, vertical: true)
                    Text(meta)
                        .appText(AppType.caption, lineHeight: 16)
                        .foregroundStyle(AppColor.textTertiary)
                        .lineLimit(1)
                        .padding(.top, AppSpacing.one)
                }
                .padding(.top, AppSpacing.two)
                .padding(.horizontal, 2)
            }
            .frame(width: width, alignment: .topLeading)
        }
        .buttonStyle(FadeButtonStyle(pressedOpacity: 0.72))
        .accessibilityLabel(isLocked && !lockedLabel.isEmpty ? "\(title), \(lockedLabel)" : title)
        .accessibilityHint(isLocked ? "" : meta)
    }
}
