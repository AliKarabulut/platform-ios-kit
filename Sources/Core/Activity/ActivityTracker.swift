import Foundation

@MainActor
final class ActivityTracker {
    typealias Emit = @MainActor (RealtimeClientEvent) -> Bool
    typealias EmitWithAck = @MainActor (RealtimeClientEvent, @escaping (RealtimeAck?) -> Void) -> Bool

    private static let maxHeldActions = 5

    private struct OpenScreen {
        let route: TrackedRoute
        var delivered: Bool
    }

    private let emit: Emit
    private let emitWithAck: EmitWithAck
    private let now: @Sendable () -> Date
    private var clock = ScreenClock()
    private var session: AppSessionClock
    private var current: OpenScreen?
    private var underOverlay: OpenScreen?
    private var held: [(ActivityAction, ActivityProps?)] = []
    private var onboardingStep: String?

    init(
        emit: @escaping Emit,
        emitWithAck: @escaping EmitWithAck = { _, _ in false },
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.emit = emit
        self.emitWithAck = emitWithAck
        self.now = now
        session = AppSessionClock(now: now())
    }

    var currentScreen: ActivityScreen? { current?.route.screen }

    func enter(_ route: TrackedRoute) {
        let at = now()
        clock.start(route.key, now: at)
        let delivered = emit(.activityEnter(ActivityPayload.enter(route.screen, context: route.context, at: at)))
        current = OpenScreen(route: route, delivered: delivered)
    }

    func leave(
        _ route: TrackedRoute,
        reason: ActivityLeaveReason = .navigated,
        onSettled: ((Bool) -> Void)? = nil
    ) {
        let at = now()
        let duration = clock.stop(route.key, now: at)
        if current?.route.key == route.key { current = nil }
        let event = RealtimeClientEvent.activityLeave(ActivityPayload.leave(
            route.screen,
            context: route.context,
            reason: reason,
            duration: duration,
            at: at
        ))
        guard let onSettled else {
            _ = emit(event)
            return
        }
        if !emitWithAck(event, { onSettled($0 != nil) }) { onSettled(false) }
    }

    func enterOverlay(_ route: TrackedRoute) {
        underOverlay = current
        enter(route)
    }

    func leaveOverlay(_ route: TrackedRoute) {
        let restore = current?.route.key == route.key ? underOverlay : current
        underOverlay = nil
        leave(route)
        current = restore
    }

    func action(_ action: ActivityAction, props: ActivityProps? = nil, context: ActivityContext? = nil) {
        if action == .onboardingStep, case let .string(step)? = props?["step"] { onboardingStep = step }
        _ = emit(.activityAction(ActivityPayload.action(
            action,
            surface: currentScreen,
            context: context,
            props: props,
            at: now()
        )))
    }

    func actionOnConnect(_ action: ActivityAction, props: ActivityProps? = nil) {
        let sent = emit(.activityAction(ActivityPayload.action(
            action,
            surface: currentScreen,
            context: nil,
            props: props,
            at: now()
        )))
        guard !sent, held.count < Self.maxHeldActions else { return }
        held.append((action, props))
    }

    func appStarted() {
        session.restart(now: now())
        actionOnConnect(.appStart, props: ["cold": .bool(true)])
    }

    /// Call it before the screen's `leave` and before the socket closes.
    func appBackgrounded() {
        guard let duration = session.background(now: now()) else { return }
        var props: ActivityProps = ["session_ms": .int(Self.milliseconds(duration))]
        if current?.route.screen == .onboarding, let onboardingStep { props["step"] = .string(onboardingStep) }
        action(.appBackground, props: props)
    }

    func appForegrounded() {
        guard let away = session.foreground(now: now()) else { return }
        actionOnConnect(.appForeground, props: ["away_ms": .int(Self.milliseconds(away))])
    }

    func socketConnected() {
        let at = now()
        let pending = held
        held.removeAll()
        for (action, props) in pending {
            _ = emit(.activityAction(ActivityPayload.action(
                action,
                surface: currentScreen,
                context: nil,
                props: props,
                at: at
            )))
        }
        if var under = underOverlay, !under.delivered {
            under.delivered = emit(.activityEnter(ActivityPayload.enter(
                under.route.screen,
                context: under.route.context,
                at: at
            )))
            underOverlay = under
        }
        if var open = current, !open.delivered {
            open.delivered = emit(.activityEnter(ActivityPayload.enter(
                open.route.screen,
                context: open.route.context,
                at: at
            )))
            current = open
        }
    }

    func reset() {
        current = nil
        underOverlay = nil
        held.removeAll()
        onboardingStep = nil
        clock = ScreenClock()
        session.restart(now: now())
    }

    private static func milliseconds(_ interval: TimeInterval) -> Int {
        Int(max(0, (interval * 1000).rounded()))
    }
}
