import SwiftUI

private struct InterfaceLocaleKey: EnvironmentKey {
    static var defaultValue: Locale { Locale(identifier: DeviceLanguage.identifier) }
}

extension EnvironmentValues {
    /// Defaults to the device's language, not `Locale.current`, which iOS narrows to the bundle's
    /// declared languages.
    var interfaceLocale: Locale {
        get { self[InterfaceLocaleKey.self] }
        set { self[InterfaceLocaleKey.self] = newValue }
    }
}

struct SettingsSectionLabel: View {
    let title: String
    @Environment(\.interfaceLocale) private var interfaceLocale

    var body: some View {
        Text(title.uppercased(with: interfaceLocale))
            .appText(AppType.label)
            .foregroundStyle(AppColor.textTertiary)
            .padding(.leading, AppSpacing.one)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SettingsGroup<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.two) {
            if let title { SettingsSectionLabel(title: title) }
            VStack(spacing: 0) { content }
                .frame(maxWidth: .infinity)
                .appCard()
        }
    }
}

struct SettingsRowIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(AppColor.accent)
            .frame(width: 32, height: 32)
            .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 9))
            .accessibilityHidden(true)
    }
}

struct SettingsRow: View {
    let title: String
    var subtitle: String?
    var value: String?
    var badgeValue: String?
    var badgeAccessibilityValue: String?
    var icon: String?
    var divided = false
    var isSelected = false
    var accessibilityIdentifier: String?
    var action: (@MainActor () -> Void)?

    var body: some View {
        if let action {
            Button {
                AppHaptics.play(.selection)
                action()
            } label: {
                content(trailing: AnyView(valueAndChevron(chevron: true)))
            }
            .buttonStyle(SettingsRowButtonStyle())
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .settingsIdentifier(accessibilityIdentifier)
        } else {
            content(trailing: AnyView(valueAndChevron(chevron: false)))
                .accessibilityElement(children: .combine)
                .settingsIdentifier(accessibilityIdentifier)
        }
    }

    private func content(trailing: AnyView) -> some View {
        SettingsRowLayout(title: title, subtitle: subtitle, icon: icon, divided: divided, isSelected: isSelected) {
            trailing
        }
    }

    @ViewBuilder
    private func valueAndChevron(chevron: Bool) -> some View {
        HStack(spacing: AppSpacing.two) {
            if let badgeValue {
                SettingsCountBadge(
                    value: badgeValue,
                    accessibilityValue: badgeAccessibilityValue
                )
            } else if let value {
                Text(value)
                    .appText(AppType.body)
                    .foregroundStyle(AppColor.textTertiary)
                    .lineLimit(1)
            }
            if chevron { SettingsChevron() }
        }
    }
}

private struct SettingsCountBadge: View {
    let value: String
    let accessibilityValue: String?

    var body: some View {
        Text(value)
            .font(.caption.bold())
            .foregroundStyle(AppColor.accentInk)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: 28, height: 28)
            .background(AppColor.accent, in: Circle())
            .accessibilityLabel(accessibilityValue ?? value)
    }
}

struct SettingsToggleRow: View {
    let title: String
    var subtitle: String?
    var icon: String?
    var divided = false
    var isDisabled = false
    /// Runs when the reader taps the row while it is disabled — to show what unlocks it.
    var onDisabledTap: (@MainActor () -> Void)?
    let isOn: Bool
    let onChange: @MainActor (Bool) -> Void

    var body: some View {
        SettingsRowLayout(title: title, subtitle: subtitle, icon: icon, divided: divided, isSelected: false) {
            Toggle(title, isOn: Binding(get: { isOn }, set: { value in
                AppHaptics.play(.selection)
                onChange(value)
            }))
            .labelsHidden()
            .tint(AppColor.accent)
            .disabled(isDisabled)
        }
        .opacity(isDisabled ? 0.5 : 1)
        .overlay {
            if isDisabled, let onDisabledTap {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { onDisabledTap() }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction {
            if isDisabled { onDisabledTap?() }
        }
    }
}

struct SettingsChevron: View {
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        Text(layoutDirection == .rightToLeft ? "‹" : "›")
            .appText(AppType.body)
            .foregroundStyle(AppColor.textQuaternary)
            .accessibilityHidden(true)
    }
}

struct SettingsRowLayout<Trailing: View>: View {
    let title: String
    let subtitle: String?
    let icon: String?
    let divided: Bool
    let isSelected: Bool
    @ViewBuilder let trailing: Trailing
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        HStack(spacing: AppSpacing.three) {
            if let icon { SettingsRowIcon(systemName: icon) }
            VStack(alignment: .leading, spacing: AppSpacing.one) {
                Text(title)
                    .appText(AppType.headline)
                    .foregroundStyle(AppColor.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .appText(AppType.footnote)
                        .foregroundStyle(AppColor.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, AppSpacing.four)
        .padding(.vertical, AppSpacing.three)
        .frame(minHeight: 54)
        .background(isSelected ? AppColor.accentSoft : Color.clear)
        .overlay(alignment: .top) {
            if divided {
                Rectangle()
                    .fill(AppColor.separator)
                    .frame(height: AppLayout.hairline(displayScale: displayScale))
            }
        }
        .contentShape(Rectangle())
    }
}

struct SettingsRowContainer<Content: View>: View {
    var divided = false
    var isSelected = false
    let action: @MainActor () -> Void
    @ViewBuilder let content: Content
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Button(action: action) {
            content
                .padding(.horizontal, AppSpacing.four)
                .padding(.vertical, AppSpacing.three)
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                .background(isSelected ? AppColor.accentSoft : Color.clear)
                .overlay(alignment: .top) {
                    if divided {
                        Rectangle()
                            .fill(AppColor.separator)
                            .frame(height: AppLayout.hairline(displayScale: displayScale))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct SettingsRadio: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle()
                .stroke(isSelected ? AppColor.accent : AppColor.textQuaternary, lineWidth: 1.5)
            if isSelected {
                Circle().fill(AppColor.accent).padding(5)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

private struct SettingsRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.68 : 1)
    }
}

private extension View {
    @ViewBuilder
    func settingsIdentifier(_ identifier: String?) -> some View {
        if let identifier { accessibilityIdentifier(identifier) } else { self }
    }
}
