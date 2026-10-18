import Foundation

@MainActor
final class ActivityTracker {
    typealias Emit = @MainActor (RealtimeClientEvent) -> Bool
    typealias EmitWithAck = @MainActor (RealtimeClientEvent, @escaping (RealtimeAck?) -> Void) -> Bool

    private static let maxHeldActions = 30
    /// The server files an event its client dates further back than this at its receipt instead
    /// (`ACTIVITY_MAX_BACKDATE_MS`), so an older held action would land inside the wrong visit.
    static let maxHeldAge: TimeInterval = 60 * 60

    private struct OpenScreen {
        let route: TrackedRoute
        var enter: EnterDelivery
    }

    /// Whether the live socket has the screen's enter. The server keeps the screen per socket, so a
    /// screen the previous socket had is entered again on the next one, at that connect.
    private enum EnterDelivery {
        case sent
        case unsent(at: Date)
        case resend
    }

    private let emit: Emit
    private let emitWithAck: EmitWithAck
    private let now: @Sendable () -> Date
    private var clock = ScreenClock()
    private var session: AppSessionClock
    private var current: OpenScreen?
    private var underOverlay: OpenScreen?
    private var overlay: TrackedRoute?
    /// The overlay the app went to the background on: left then, entered again on return.
    private var suspendedOverlay: TrackedRoute?
    /// Actions the socket could not take, built when they happened so each is filed at its own
    /// time and screen, not the reconnect's. The earliest are kept: a session's lifecycle comes first.
    private var held: [(payload: JSONValue, at: Date)] = []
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
        current = OpenScreen(route: route, enter: delivered ? .sent : .unsent(at: at))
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
        suspendedOverlay = nil
        overlay = route
        underOverlay = current
        enter(route)
    }

    func leaveOverlay(_ route: TrackedRoute) {
        if suspendedOverlay?.key == route.key {
            // Closed while the app was away: its leave went out when the app went to the background.
            suspendedOverlay = nil
            return
        }
        closeOverlay(route, reason: .navigated)
    }

    /// Call it after `appBackgrounded` and before the route's `leave`: an overlay still on screen
    /// ends its visit with the app's, or its time would run on through the background.
    func suspendOverlay() {
        guard let overlay else { return }
        closeOverlay(overlay, reason: .backgrounded)
        suspendedOverlay = overlay
    }

    /// Call it after the route's `enter` on return.
    func resumeOverlay() {
        guard let suspendedOverlay else { return }
        enterOverlay(suspendedOverlay)
    }

    private func closeOverlay(_ route: TrackedRoute, reason: ActivityLeaveReason) {
        if overlay?.key == route.key { overlay = nil }
        let restore = current?.route.key == route.key ? underOverlay : current
        underOverlay = nil
        leave(route, reason: reason)
        current = restore
    }

    func action(_ action: ActivityAction, props: ActivityProps? = nil, context: ActivityContext? = nil) {
        if action == .onboardingStep, case let .string(step)? = props?["step"] { onboardingStep = step }
        let at = now()
        let payload = ActivityPayload.action(
            action,
            surface: currentScreen,
            context: context,
            props: props,
            at: at
        )
        guard !emit(.activityAction(payload)), held.count < Self.maxHeldActions else { return }
        held.append((payload, at))
    }

    func appStarted() {
        session.restart(now: now())
        action(.appStart, props: ["cold": .bool(true)])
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
        action(.appForeground, props: ["away_ms": .int(Self.milliseconds(away))])
    }

    func socketConnected() {
        let at = now()
        let pending = held
        held.removeAll()
        for (payload, heldAt) in pending where at.timeIntervalSince(heldAt) <= Self.maxHeldAge {
            _ = emit(.activityAction(payload))
        }
        underOverlay = underOverlay.map { deliverEnter($0, connectedAt: at) }
        current = current.map { deliverEnter($0, connectedAt: at) }
    }

    func socketDisconnected() {
        if case .sent? = underOverlay?.enter { underOverlay?.enter = .resend }
        if case .sent? = current?.enter { current?.enter = .resend }
    }

    func reset() {
        current = nil
        underOverlay = nil
        overlay = nil
        suspendedOverlay = nil
        held.removeAll()
        onboardingStep = nil
        clock = ScreenClock()
        session.restart(now: now())
    }

    private func deliverEnter(_ screen: OpenScreen, connectedAt: Date) -> OpenScreen {
        let at: Date
        switch screen.enter {
        case .sent:
            return screen
        case let .unsent(enteredAt):
            at = enteredAt
        case .resend:
            at = connectedAt
        }
        var screen = screen
        if emit(.activityEnter(ActivityPayload.enter(screen.route.screen, context: screen.route.context, at: at))) {
            screen.enter = .sent
        }
        return screen
    }

    private static func milliseconds(_ interval: TimeInterval) -> Int {
        Int(max(0, (interval * 1000).rounded()))
    }
}
