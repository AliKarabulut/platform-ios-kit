import SwiftUI
import UIKit

struct PillTabs<Value: Hashable>: View {
    struct Option: Identifiable {
        let id: String
        let value: Value
        let label: String
        var systemImage: String?
    }

    let options: [Option]
    @Binding var selection: Value
    let accessibilityLabel: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    private static var inset: CGFloat { 4 }
    private static var spacing: CGFloat { AppSpacing.one }
    private static var height: CGFloat { 36 }

    var body: some View {
        GeometryReader { proxy in
            let width = tabWidth(in: proxy.size.width)
            ZStack(alignment: .topLeading) {
                labels(color: AppColor.textSecondary)

                capsule(width: width)
                    .fill(AppColor.accent)
                    .shadow(color: AppColor.accent.opacity(0.35), radius: 6, y: 2)
                    .allowsHitTesting(false)

                labels(color: AppColor.accentInk)
                    .mask(alignment: .topLeading) { capsule(width: width) }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .animation(
                reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.8),
                value: selectedIndex
            )
        }
        .frame(height: Self.height)
        .padding(Self.inset)
        .background(AppColor.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(AppColor.separator, lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
        .accessibilityRepresentation {
            Picker(accessibilityLabel, selection: $selection) {
                ForEach(options) { option in
                    Text(option.label).tag(option.value)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var selectedIndex: Int {
        options.firstIndex { $0.value == selection } ?? 0
    }

    private func tabWidth(in total: CGFloat) -> CGFloat {
        let count = CGFloat(max(options.count, 1))
        return max(0, (total - Self.spacing * (count - 1)) / count)
    }

    private func capsule(width: CGFloat) -> some Shape {
        let index = layoutDirection == .rightToLeft ? options.count - 1 - selectedIndex : selectedIndex
        let x = CGFloat(index) * (width + Self.spacing)
        return Capsule()
            .size(width: width, height: Self.height)
            .offset(x: x)
    }

    private func labels(color: Color) -> some View {
        HStack(spacing: Self.spacing) {
            ForEach(options) { option in
                Button {
                    guard option.value != selection else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    // No `withAnimation`: it would animate everything the selection drives (the
                    // page under the tabs fading across); only the capsule animates.
                    selection = option.value
                } label: {
                    HStack(spacing: 6) {
                        if let systemImage = option.systemImage {
                            AppIcon(systemName: systemImage, size: 14, weight: .semibold)
                        }
                        Text(option.label)
                            .appText(AppType.subhead, size: 14, weight: .semibold, lineHeight: 18, tracking: 0)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(color)
                    .padding(.horizontal, AppSpacing.two)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
