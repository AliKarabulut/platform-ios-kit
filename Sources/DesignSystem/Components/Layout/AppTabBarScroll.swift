import SwiftUI

/// Owned by one tab root. Only the bar observes it; scrolling never invalidates the page.
@MainActor
final class AppTabBarScrollState: ObservableObject {
    private static let topRevealOffset: CGFloat = 24
    private static let directionThreshold: CGFloat = 8

    @Published private(set) var isCompact = false
    private var previousOffset: CGFloat?
    private var directionalTravel: CGFloat = 0

    func scrolled(to offset: CGFloat, isInteracting: Bool) {
        guard offset.isFinite else { return }
        let y = max(0, offset)
        defer { previousOffset = y }

        // Restores the bar after scrolling to the top, including a programmatic return.
        guard y > Self.topRevealOffset else {
            directionalTravel = 0
            setCompact(false)
            return
        }
        guard isInteracting, let previousOffset else {
            directionalTravel = 0
            return
        }

        let delta = y - previousOffset
        if delta > 0 {
            directionalTravel = max(0, directionalTravel) + delta
        } else if delta < 0 {
            directionalTravel = min(0, directionalTravel) + delta
        }
        // Small reversals should not flicker the bar. An upward scroll reveals it anywhere.
        if directionalTravel >= Self.directionThreshold { setCompact(true) }
        if directionalTravel <= -Self.directionThreshold { setCompact(false) }
    }

    func reset() {
        previousOffset = nil
        directionalTravel = 0
        setCompact(false)
    }

    private func setCompact(_ value: Bool) {
        if value != isCompact { isCompact = value }
    }
}

private struct AppTabBarScrollStateKey: EnvironmentKey {
    static let defaultValue: AppTabBarScrollState? = nil
}

extension EnvironmentValues {
    /// Supply only to a tab's root page, never to its pushed destinations or sheets.
    var appTabBarScrollState: AppTabBarScrollState? {
        get { self[AppTabBarScrollStateKey.self] }
        set { self[AppTabBarScrollStateKey.self] = newValue }
    }
}

extension View {
    /// Apply to the bar surface before its outer safe-area padding. Layout clearance stays fixed.
    func appScrollResponsiveTabBar(_ state: AppTabBarScrollState) -> some View {
        modifier(AppScrollResponsiveTabBar(state: state))
    }
}

private struct AppScrollResponsiveTabBar: ViewModifier {
    @ObservedObject var state: AppTabBarScrollState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var compact: Bool {
        state.isCompact && !reduceMotion && !voiceOverEnabled && !dynamicTypeSize.isAccessibilitySize
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(compact ? 0.86 : 1)
            .opacity(compact ? 0.94 : 1)
            .offset(y: compact ? 8 : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 1), value: compact)
    }
}
