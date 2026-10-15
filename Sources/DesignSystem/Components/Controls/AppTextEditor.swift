import SwiftUI

struct AppTextEditor: View {
    @Binding var text: String
    var placeholder: String?
    var minLines = 4
    var maxLines = 8
    var fill: AppFieldChrome.Fill = .surface
    var cornerRadius: CGFloat = AppRadius.card
    var showsRestingBorder = false
    var isInvalid = false
    var accessibilityLabel: String?
    var focus: FocusState<Bool>.Binding?

    @FocusState private var ownFocus: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let placeholder, text.isEmpty {
                Text(placeholder)
                    .appText(AppType.body)
                    .foregroundStyle(AppColor.textTertiary)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            TextField("", text: $text, axis: .vertical)
                .lineLimit(minLines...max(minLines, maxLines))
                .appText(AppType.body)
                .foregroundStyle(AppColor.text)
                .focused(focusBinding)
                .accessibilityLabel(Text(accessibilityLabel ?? placeholder ?? ""))
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.horizontal, AppSpacing.four)
        .padding(.vertical, AppSpacing.three)
        .appFieldChrome(
            isFocused: focusBinding.wrappedValue,
            isInvalid: isInvalid,
            fill: fill,
            cornerRadius: cornerRadius,
            showsRestingBorder: showsRestingBorder
        )
        .contentShape(Rectangle())
        .onTapGesture { focusBinding.wrappedValue = true }
    }

    private var focusBinding: FocusState<Bool>.Binding { focus ?? $ownFocus }
}
