import SwiftUI

/// One stop of a `StepTrack`: its icon (an SF Symbol), its name, and the answer it was given (shown
/// in place of the name once the step is behind the reader).
struct StepTrackItem: Identifiable, Equatable {
    let id: String
    let icon: String
    let label: String
    let value: String
}

/// A row of step nodes joined by a track, for a flow whose steps each collect one answer: the
/// steps behind are filled with a check and show their answer, the current one is outlined and
/// springs in, the ones ahead are muted. The joining segments fill as the reader moves on.
///
/// Every visible and spoken string comes from the caller: `progressLabel` ("Step 2 of 4") labels
/// the track, and each node speaks its name with its state ("Completed, B1"). Without
/// `showsTitles` (a short screen) only the nodes are drawn, 38 pt tall; VoiceOver still reads each
/// node's name and answer.
struct StepTrack: View {
    let items: [StepTrackItem]
    let currentIndex: Int
    let progressLabel: String
    let currentLabel: String
    let completedLabel: String
    let upcomingLabel: String
    var showsTitles = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let itemWidth = proxy.size.width / CGFloat(max(items.count, 1))

            ZStack(alignment: .top) {
                if items.count > 1 {
                    HStack(spacing: 3) {
                        ForEach(0 ..< (items.count - 1), id: \.self) { segment in
                            Capsule()
                                .fill(segment < currentIndex ? AppColor.accent : AppColor.fillSecondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 3)
                    .padding(.horizontal, itemWidth / 2)
                    .padding(.top, 18)
                    .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 1), value: currentIndex)
                    .accessibilityHidden(true)
                }

                HStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        StepTrackNode(
                            icon: item.icon,
                            title: index < currentIndex ? item.value : item.label,
                            accessibilityTitle: item.label,
                            state: state(for: index),
                            stateLabel: stateLabel(for: index),
                            showsTitle: showsTitles
                        )
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .frame(height: showsTitles ? 68 : 38)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(progressLabel)
    }

    private func state(for index: Int) -> StepTrackNode.State {
        if index < currentIndex { return .completed }
        if index == currentIndex { return .current }
        return .upcoming
    }

    private func stateLabel(for index: Int) -> String {
        if index < currentIndex { return completedLabel }
        if index == currentIndex { return currentLabel }
        return upcomingLabel
    }
}

private struct StepTrackNode: View {
    enum State: Equatable {
        case completed
        case current
        case upcoming
    }

    let icon: String
    let title: String
    let accessibilityTitle: String
    let state: State
    let stateLabel: String
    let showsTitle: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SwiftUI.State private var hasEntered = false

    var body: some View {
        VStack(spacing: 7) {
            ZStack(alignment: .bottomTrailing) {
                Circle()
                    .fill(AppColor.background)
                    .frame(width: 38, height: 38)
                    .overlay { Circle().fill(circleFill) }
                    .overlay { Circle().stroke(circleStroke, lineWidth: state == .current ? 2 : 1) }
                    .shadow(color: state == .current ? AppColor.accent.opacity(0.18) : .clear, radius: 8, y: 3)

                Image(systemName: icon)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(iconColor)
                    .frame(width: 38, height: 38)
                    .accessibilityHidden(true)

                if state == .completed {
                    Image(systemName: "checkmark")
                        .font(.system(size: 7, weight: .black))
                        .foregroundStyle(AppColor.accent)
                        .frame(width: 14, height: 14)
                        .background(AppColor.background, in: Circle())
                        .overlay { Circle().stroke(AppColor.accent, lineWidth: 1) }
                        .offset(x: 2, y: 2)
                        .accessibilityHidden(true)
                }
            }
            .scaleEffect(state == .current && !hasEntered ? 0.78 : 1)
            .rotationEffect(.degrees(state == .current && !hasEntered ? -8 : 0))
            .opacity(state == .current && !hasEntered ? 0.55 : 1)

            if showsTitle {
                Text(title)
                    .font(.caption2.weight(state == .upcoming ? .semibold : .bold))
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(state == .completed ? "\(stateLabel), \(title)" : stateLabel)
        .onAppear(perform: animateIfNeeded)
        .onChange(of: state) { newState in
            guard newState == .current else {
                hasEntered = true
                return
            }
            animateIfNeeded()
        }
    }

    private var circleFill: Color {
        switch state {
        case .completed: AppColor.accent
        case .current: AppColor.accentSoft
        case .upcoming: AppColor.surface
        }
    }

    private var circleStroke: Color {
        switch state {
        case .completed, .current: AppColor.accent
        case .upcoming: AppColor.separator
        }
    }

    private var iconColor: Color {
        switch state {
        case .completed: AppColor.accentInk
        case .current: AppColor.accent
        case .upcoming: AppColor.textQuaternary
        }
    }

    private var titleColor: Color {
        switch state {
        case .completed: AppColor.text
        case .current: AppColor.accent
        case .upcoming: AppColor.textTertiary
        }
    }

    private func animateIfNeeded() {
        guard state == .current, StepMotion.isDecorativeMotionAllowed(reduceMotion: reduceMotion) else {
            hasEntered = true
            return
        }
        hasEntered = false
        withAnimation(.spring(response: 0.42, dampingFraction: 0.66)) {
            hasEntered = true
        }
    }
}
