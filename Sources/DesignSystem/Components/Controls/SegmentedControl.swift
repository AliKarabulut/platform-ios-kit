import SwiftUI
import UIKit

nonisolated struct SegmentFrame: Equatable, Sendable {
    let x: CGFloat
    let width: CGFloat
}

nonisolated enum SegmentedControlGeometry {
    static let inset: CGFloat = 2
    static let minimumOptionWidth: CGFloat = 44
    static let minimumControlHeight: CGFloat = 29
    static let minimumOptionHeight: CGFloat = 25

    static func selectedFrame(id: String, frames: [String: SegmentFrame]) -> SegmentFrame? {
        frames[id]
    }

    static func centeredScrollOffset(
        selectedFrame: SegmentFrame,
        viewportWidth: CGFloat,
        contentWidth: CGFloat
    ) -> CGFloat {
        guard viewportWidth > 0, contentWidth > viewportWidth else { return 0 }
        let centered = selectedFrame.x + selectedFrame.width / 2 - viewportWidth / 2
        return min(max(0, centered), contentWidth - viewportWidth)
    }
}

struct SegmentedControlOption<Value: Hashable>: Identifiable {
    let id: String
    let value: Value
    let label: String
    let labelDesign: Font.Design

    init(id: String, value: Value, label: String, labelDesign: Font.Design = .default) {
        self.id = id
        self.value = value
        self.label = label
        self.labelDesign = labelDesign
    }
}

struct SegmentedControl<Value: Hashable>: View {
    let options: [SegmentedControlOption<Value>]
    @Binding var selection: Value
    let accessibilityLabel: String
    var scrollable = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var frames: [String: SegmentFrame] = [:]
    @State private var segmentsWidth: CGFloat = 0

    var body: some View {
        Group {
            if scrollable {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        segments
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: selectedID) { id in
                        guard let id else { return }
                        scroll(to: id, using: proxy)
                    }
                    .onChange(of: frames) { _ in
                        guard let selectedID else { return }
                        scroll(to: selectedID, using: proxy)
                    }
                }
            } else {
                segments
            }
        }
        .frame(minHeight: SegmentedControlGeometry.minimumControlHeight)
        // A horizontal scroll view takes any height it is offered: the control keeps its own, also in
        // a column grown to the screen's height (`AppScreen`).
        .fixedSize(horizontal: false, vertical: true)
        .background(AppColor.fillSecondary, in: RoundedRectangle(cornerRadius: 9))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .accessibilityRepresentation {
            Picker(accessibilityLabel, selection: $selection) {
                ForEach(options) { option in
                    Text(option.label).tag(option.value)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var selectedID: String? {
        options.first(where: { $0.value == selection })?.id
    }

    private var selectedFrame: SegmentFrame? {
        guard let selectedID else { return nil }
        return SegmentedControlGeometry.selectedFrame(id: selectedID, frames: frames)
    }

    private func scroll(to id: String, using proxy: ScrollViewProxy) {
        if reduceMotion {
            proxy.scrollTo(id, anchor: .center)
        } else {
            withAnimation(.easeInOut(duration: 0.24)) {
                proxy.scrollTo(id, anchor: .center)
            }
        }
    }

    private var segments: some View {
        ZStack(alignment: .topLeading) {
            if let selectedFrame {
                RoundedRectangle(cornerRadius: 7)
                    .fill(colorScheme == .dark ? AppColor.surfaceRaised : AppColor.surface)
                    .overlay {
                        if colorScheme == .dark {
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(AppColor.separator, lineWidth: 0.5)
                        }
                    }
                    .shadow(
                        color: .black.opacity(colorScheme == .dark ? 0.28 : 0.12),
                        radius: 3,
                        y: 1
                    )
                    .frame(width: selectedFrame.width, height: SegmentedControlGeometry.minimumOptionHeight)
                    // The frames are measured from the leading edge while `position` places from the
                    // left: right to left, the centre is mirrored across the row's width.
                    .position(
                        x: layoutDirection == .rightToLeft
                            ? segmentsWidth - selectedFrame.x - selectedFrame.width / 2
                            : selectedFrame.x + selectedFrame.width / 2,
                        y: SegmentedControlGeometry.inset
                            + SegmentedControlGeometry.minimumOptionHeight / 2
                    )
                    .animation(
                        reduceMotion ? nil : .easeInOut(duration: 0.24),
                        value: selectedFrame
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            HStack(spacing: SegmentedControlGeometry.inset) {
                ForEach(options) { option in
                    optionButton(option)
                }
            }
            .padding(SegmentedControlGeometry.inset)
        }
        .coordinateSpace(name: "segmented-control")
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { segmentsWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { segmentsWidth = $0 }
            }
        }
        .onPreferenceChange(SegmentFramesPreferenceKey.self) { frames = $0 }
    }

    private func optionButton(_ option: SegmentedControlOption<Value>) -> some View {
        let isSelected = option.value == selection
        return Button {
            guard !isSelected else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            selection = option.value
        } label: {
            ZStack {
                // Line height above the font size: at 13/13 the dots of Ö, Ü and İ were clipped.
                Text(option.label)
                    .appText(AppType.subhead, size: 13, weight: .semibold, lineHeight: 18, tracking: 0, design: option.labelDesign)
                    .lineLimit(1)
                    .hidden()
                Text(option.label)
                    .appText(AppType.subhead, size: 13, weight: isSelected ? .semibold : .regular, lineHeight: 18, tracking: 0, design: option.labelDesign)
                    .lineLimit(1)
                    .foregroundStyle(AppColor.text)
            }
            .padding(.horizontal, scrollable ? AppSpacing.three : AppSpacing.two)
            .frame(
                minWidth: SegmentedControlGeometry.minimumOptionWidth,
                maxWidth: scrollable ? nil : .infinity,
                minHeight: SegmentedControlGeometry.minimumOptionHeight
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(SegmentedOptionButtonStyle())
        .id(option.id)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: SegmentFramesPreferenceKey.self,
                    value: [
                        option.id: SegmentFrame(
                            x: proxy.frame(in: .named("segmented-control")).minX,
                            width: proxy.size.width
                        ),
                    ]
                )
            }
        }
    }
}

private struct SegmentedOptionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.68 : 1)
    }
}

private struct SegmentFramesPreferenceKey: PreferenceKey {
    static let defaultValue: [String: SegmentFrame] = [:]

    static func reduce(value: inout [String: SegmentFrame], nextValue: () -> [String: SegmentFrame]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
