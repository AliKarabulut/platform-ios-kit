import SwiftUI
import UIKit

struct AppTextField: View {
    enum IconMotion {
        case none
        case search
    }

    @Binding var text: String
    let placeholder: String
    var systemImage: String?
    var iconMotion: IconMotion = .none
    var isClearable = false
    var isInvalid = false
    var fill: AppFieldChrome.Fill = .secondary
    var chromeStyle: AppFieldChrome.Style = .standard
    var minHeight: CGFloat = AppLayout.minimumTouchTarget
    var role: AppType.Role? = AppType.body
    var lineHeight: CGFloat?
    var keyboardType: UIKeyboardType = .default
    var accessibilityLabel: String?
    var clearAccessibilityLabel = "Clear"
    var focus: FocusState<Bool>.Binding?

    @FocusState private var ownFocus: Bool
    @Environment(\.multilineTextAlignment) private var textAlignment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: AppSpacing.two) {
            if let systemImage {
                icon(systemImage)
            }
            ZStack(alignment: placeholderAlignment) {
                if text.isEmpty {
                    styled(Text(placeholder))
                        .foregroundStyle(AppColor.textTertiary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                styled(TextField("", text: $text))
                    .foregroundStyle(AppColor.text)
                    .keyboardType(keyboardType)
                    .focused(focusBinding)
                    .accessibilityLabel(accessibilityLabel ?? placeholder)
            }
            .frame(maxWidth: .infinity, alignment: placeholderAlignment)
            if isClearable && !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(AppColor.textTertiary)
                        .frame(minWidth: 28, minHeight: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(clearAccessibilityLabel)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .padding(.horizontal, chromeStyle == .search ? AppSpacing.four : AppSpacing.three)
        .frame(minHeight: minHeight)
        .appFieldChrome(isFocused: isFocused, isInvalid: isInvalid, style: chromeStyle, fill: fill)
        .contentShape(Rectangle())
        .onTapGesture { focusBinding.wrappedValue = true }
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.8), value: text.isEmpty)
    }

    private var focusBinding: FocusState<Bool>.Binding { focus ?? $ownFocus }

    private var isFocused: Bool { focusBinding.wrappedValue }

    @ViewBuilder private func styled(_ view: some View) -> some View {
        if let role {
            view.appText(role, lineHeight: lineHeight)
        } else {
            view
        }
    }

    private func icon(_ name: String) -> some View {
        let active = iconMotion == .search && isFocused
        return Image(systemName: name)
            .font(.system(size: 16, weight: active ? .semibold : .regular))
            .foregroundStyle(active ? AppColor.accent : AppColor.textTertiary)
            .scaleEffect(active && !reduceMotion ? 1.12 : 1)
            .rotationEffect(.degrees(active && !reduceMotion ? -12 : 0))
            .animation(
                reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.36, dampingFraction: 0.45),
                value: active
            )
            .accessibilityHidden(true)
    }

    private var placeholderAlignment: Alignment {
        switch textAlignment {
        case .center: .center
        case .trailing: .trailing
        default: .leading
        }
    }
}
