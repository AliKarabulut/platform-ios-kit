import SwiftUI

/// A date in the form fields' chrome. The system's compact `DatePicker` draws a capsule no other
/// field has, so this field shows the date itself and opens a calendar popover that closes on a
/// pick. Dates are formatted in the environment's locale: the app sets it to its interface
/// language at the root, so a picker never follows the device's language instead.
struct AppDateField: View {
    let label: String
    @Binding var date: Date
    let range: ClosedRange<Date>
    var fill: AppFieldChrome.Fill = .surface
    var minHeight: CGFloat = 48
    /// `nil` leaves the identifier to the caller.
    var accessibilityIdentifier: String?

    @State private var isOpen = false
    @Environment(\.locale) private var locale

    var body: some View {
        Button {
            AppHaptics.play(.selection)
            isOpen = true
        } label: {
            HStack(spacing: AppSpacing.two) {
                Text(date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)))
                    .appText(AppType.body)
                    .foregroundStyle(AppColor.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "calendar")
                    .font(.system(size: 16))
                    .foregroundStyle(AppColor.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, AppSpacing.three)
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .appFieldChrome(isFocused: isOpen, fill: fill)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(date.formatted(Date.FormatStyle(date: .long, time: .omitted).locale(locale)))
        .modifier(OptionalIdentifier(identifier: accessibilityIdentifier))
        .popover(isPresented: $isOpen) {
            DatePicker(
                label,
                selection: Binding(
                    get: { date },
                    set: { picked in
                        date = picked
                        isOpen = false
                    }
                ),
                in: range,
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .labelsHidden()
            .tint(AppColor.accent)
            .padding(AppSpacing.three)
            .frame(width: 340)
            .environment(\.locale, locale)
            .presentationCompactAdaptation(.popover)
        }
    }
}

private struct OptionalIdentifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
