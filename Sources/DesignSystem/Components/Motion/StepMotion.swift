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
    /// A step change, forward or back: a short ease, the old step fading out as the new one fades in.
    static let change = Animation.easeInOut(duration: 0.22)

    /// A plain cross-fade, in either direction: no slide, no scale (owner, 2026-10-19). `direction`
    /// is kept for callers and ignored.
    static func transition(direction: CGFloat, reduceMotion: Bool) -> AnyTransition {
        .opacity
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

/// Fades an item in when it first appears; each index starts `delayStep` after the previous one
/// (capped at the ninth), so a list of choices comes in as a short cascade of fades. A `distance`
/// makes it rise as it fades and a `scale` below 1 makes it pop (a hero entrance only).
private struct StaggeredEntranceModifier: ViewModifier {
    let index: Int
    let delayStep: Double
    let distance: CGFloat
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.launchSplashCovers) private var splashCovers
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .scaleEffect(reduceMotion || isVisible ? 1 : scale)
            .offset(y: reduceMotion || isVisible ? 0 : distance)
            // Runs on appear and again whenever the splash signal changes: laid out under the
            // launch splash, the entrance waits until it starts to leave.
            .task(id: splashCovers) { enter() }
    }

    private func enter() {
        guard !isVisible else { return }
        guard StepMotion.isDecorativeMotionAllowed(reduceMotion: reduceMotion) else {
            isVisible = true
            return
        }
        guard !splashCovers else { return }
        let moves = distance != 0 || scale != 1
        let curve: Animation = moves
            ? .spring(response: 0.42, dampingFraction: scale < 1 ? 0.7 : 0.9)
            : .easeOut(duration: 0.22)
        withAnimation(curve.delay(Double(min(index, 8)) * delayStep)) {
            isVisible = true
        }
    }
}

extension View {
    /// The item's place in its list's entrance cascade (0 first): a fade by default. A hero screen
    /// may pass a longer `delayStep`, a `distance` and a `scale` below 1 for a choreographed entrance.
    func staggeredEntrance(
        index: Int,
        delayStep: Double = 0.03,
        distance: CGFloat = 0,
        scale: CGFloat = 1
    ) -> some View {
        modifier(StaggeredEntranceModifier(index: index, delayStep: delayStep, distance: distance, scale: scale))
    }
}

/// A multi-step flow's page area: the current step, keyed by `step`, overlapping the step it
/// replaces while the two cross-fade. Without the shared stage the leaving and arriving steps would be
/// laid out one under the other in the page's column, so the old step jumps down instead of sliding.
struct StepStage<StepID: Hashable, Content: View>: View {
    let step: StepID
    let direction: CGFloat
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            content()
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .id(step)
                .transition(StepMotion.transition(direction: direction, reduceMotion: reduceMotion))
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// Gentle, endless life for a decorative element (a hero card, a mascot): a vertical bob of
/// `amplitude` points, a sway of `rotation` degrees and a breath of `scale` over `period` seconds,
/// started `phase` (0…1) into the cycle so neighbours never move in step. Still under Reduce
/// Motion and while UIKit animations are off (a snapshot shows the resting pose).
private struct IdleFloatModifier: ViewModifier {
    let amplitude: CGFloat
    let rotation: Double
    let scale: CGFloat
    let period: Double
    let phase: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// When the motion started, set when the view appears (never while its body is built: a body
    /// can be evaluated inside a UIKit pass that has animations switched off for the moment). The
    /// timeline stays in the tree either way, paused, so starting it never replaces the content.
    @State private var start: Date?

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: start == nil)) { context in
            let pose = Self.pose(elapsed: start.map { context.date.timeIntervalSince($0) }, period: period, phase: phase)
            content
                .scaleEffect(1 + scale * pose.breath)
                .rotationEffect(.degrees(rotation * pose.sway))
                .offset(y: amplitude * pose.bob)
        }
        .onAppear { if start == nil, allowed(reduceMotion) { start = Date() } }
        .onChange(of: reduceMotion) { reduce in start = allowed(reduce) ? (start ?? Date()) : nil }
    }

    private func allowed(_ reduce: Bool) -> Bool { StepMotion.isDecorativeMotionAllowed(reduceMotion: reduce) }

    /// The bob, sway and breath (−1…1) `elapsed` seconds after the start. Every term is a sine of
    /// the same phase, so one period ends exactly where it began and the loop never jumps; a 1.2 s
    /// ease-in from rest means the start never jumps either. Nil `elapsed` is the resting pose.
    nonisolated static func pose(elapsed: TimeInterval?, period: Double, phase: Double) -> (bob: CGFloat, sway: CGFloat, breath: CGFloat) {
        guard let elapsed, period > 0 else { return (0, 0, 0) }
        let ramp = min(1, max(0, elapsed / 1.2))
        let envelope = CGFloat(ramp * ramp * (3 - 2 * ramp))
        let angle = (elapsed / period + phase) * .pi * 2
        return (
            envelope * CGFloat(sin(angle)),
            envelope * CGFloat(sin(angle + .pi / 2)),
            envelope * CGFloat(sin(angle * 2))
        )
    }
}

extension View {
    func idleFloat(
        amplitude: CGFloat = 4,
        rotation: Double = 0,
        scale: CGFloat = 0,
        period: Double = 3.6,
        phase: Double = 0
    ) -> some View {
        modifier(IdleFloatModifier(amplitude: amplitude, rotation: rotation, scale: scale, period: period, phase: phase))
    }
}
