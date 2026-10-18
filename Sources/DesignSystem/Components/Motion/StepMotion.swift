import SwiftUI
import UIKit

/// The motion of a multi-step flow (onboarding, a setup wizard): the spring a step change runs on,
/// the transition that slides the new step in from the side it comes from, and the staggered
/// entrance of a step's items.
///
/// Every piece falls back to a plain fade (or to no motion) under Reduce Motion, and to no motion
/// at all while UIKit animations are off (an in-process snapshot render), so a picture of a step is
/// always its settled state.
enum StepMotion {
    /// A step change: forward or back.
    static let change = Animation.spring(response: 0.42, dampingFraction: 0.92)

    /// `direction` is +1 for a step forward and −1 for a step back: the new step comes in from that
    /// side (26 pt) while the old one leaves towards the other (18 pt), both fading.
    static func transition(direction: CGFloat, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 26 * direction)),
            removal: .opacity.combined(with: .offset(x: -18 * direction))
        )
    }

    /// Runs a step change with `change`, or without animation under Reduce Motion.
    static func perform(reduceMotion: Bool, _ body: () -> Void) {
        if reduceMotion || !UIView.areAnimationsEnabled {
            body()
        } else {
            withAnimation(change, body)
        }
    }

    /// True when decorative motion may run: Reduce Motion is off and UIKit animations are on.
    static func isDecorativeMotionAllowed(reduceMotion: Bool) -> Bool {
        !reduceMotion && UIView.areAnimationsEnabled
    }
}

/// Fades an item up into place when it first appears; each index starts 25 ms after the previous
/// one (capped at the ninth), so a list of choices comes in as a short cascade.
private struct StaggeredEntranceModifier: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .offset(y: reduceMotion || isVisible ? 0 : 8)
            .onAppear {
                guard !isVisible else { return }
                guard StepMotion.isDecorativeMotionAllowed(reduceMotion: reduceMotion) else {
                    isVisible = true
                    return
                }
                withAnimation(
                    .spring(response: 0.38, dampingFraction: 1)
                        .delay(Double(min(index, 8)) * 0.025)
                ) {
                    isVisible = true
                }
            }
    }
}

extension View {
    /// The item's place in its list's entrance cascade (0 first).
    func staggeredEntrance(index: Int) -> some View {
        modifier(StaggeredEntranceModifier(index: index))
    }
}
