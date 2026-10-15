import SwiftUI

struct SearchField: View {
    enum Size {
        case compact
        case regular
    }

    @Binding var text: String
    let placeholder: String
    var size: Size = .regular
    var fill: AppFieldChrome.Fill = .secondary
    var accessibilityLabel: String?
    var clearAccessibilityLabel = "Clear"
    var focus: FocusState<Bool>.Binding?

    var body: some View {
        AppTextField(
            text: $text,
            placeholder: placeholder,
            systemImage: "magnifyingglass",
            iconMotion: .search,
            isClearable: true,
            fill: fill,
            chromeStyle: .search,
            minHeight: size == .compact ? 40 : AppLayout.minimumTouchTarget,
            lineHeight: size == .compact ? 17 : 22,
            accessibilityLabel: accessibilityLabel ?? placeholder,
            clearAccessibilityLabel: clearAccessibilityLabel,
            focus: focus
        )
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .submitLabel(.search)
    }
}
