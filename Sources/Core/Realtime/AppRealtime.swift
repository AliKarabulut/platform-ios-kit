import Foundation
import os

@MainActor
final class AppRealtime {
    private static let log = Logger(subsystem: "\(AppKitHost.logSubsystem).realtime", category: "lifecycle")
    let client: RealtimeClient
    let tracker: ActivityTracker

    private var sessionIdentity: String?
    private var isForeground: Bool
    private var started = false
    private var route: TrackedRoute?
    private var subscriptions: [RealtimeClient.Subscription] = []
    private var backgroundGeneration = 0
    private weak var sessionReplay: SessionReplay?

    init(client: RealtimeClient, isForeground: Bool, sessionReplay: SessionReplay? = nil) {
        self.client = client
        self.isForeground = isForeground
        self.sessionReplay = sessionReplay
        tracker = ActivityTracker(
            emit: { [weak client] event in client?.emit(event) ?? false },
            emitWithAck: { [weak client] event, onAck in client?.emit(event, onAck: onAck) ?? false }
        )
        subscriptions.append(client.onStatus { [weak self] connected in
            if connected {
                self?.tracker.socketConnected()
            } else {
                self?.tracker.socketDisconnected()
            }
        })
    }

    func appStarted() {
        guard !started else { return }
        started = true
        tracker.appStarted()
        sessionReplay?.track(.appStart)
    }

    func sessionChanged(identity: String?) {
        guard identity != sessionIdentity else { return }
        if sessionIdentity != nil {
            client.shutdown()
            tracker.reset()
        }
        sessionIdentity = identity
        guard identity != nil else { return }
        if isForeground { client.connect() }
        if let route { tracker.enter(route) }
    }

    /// A new session under the same user and install — a guest upgraded in place, the account
    /// signing in again — is no new identity, yet the server closes the replaced session's socket.
    /// Reopen it on the new session now instead of on the client's retry.
    func sessionRenewed() {
        guard hasSession, isForeground else { return }
        client.reconnect()
    }

    private var hasSession: Bool { sessionIdentity != nil }

    func routeChanged(_ next: TrackedRoute?) {
        let previous = route
        guard previous?.key != next?.key else { return }
        route = next
        guard hasSession else { return }
        if let previous { tracker.leave(previous) }
        if let next { tracker.enter(next) }
    }

    func didBecomeActive() {
        Self.log.debug("active (was foreground: \(self.isForeground), session: \(self.hasSession))")
        guard !isForeground else { return }
        isForeground = true
        backgroundGeneration += 1
        guard hasSession else { return }
        client.connect()
        tracker.appForegrounded()
        sessionReplay?.track(.appForeground)
        if let route { tracker.enter(route) }
        tracker.resumeOverlay()
    }

    func didEnterBackground() {
        Self.log.debug("background (was foreground: \(self.isForeground), session: \(self.hasSession))")
        guard isForeground else { return }
        isForeground = false
        guard hasSession else { return }
        tracker.appBackgrounded()
        tracker.suspendOverlay()
        sessionReplay?.track(.appBackground)
        // socket.io drops events still being dispatched when the namespace disconnect arrives, so
        // the socket closes only once the session's last event (the leave) is acknowledged —
        // or after a short bound, which must stay inside the background time the root asks for.
        backgroundGeneration += 1
        let generation = backgroundGeneration
        let close: (Bool) -> Void = { [weak self] _ in
            guard let self, !self.isForeground, self.backgroundGeneration == generation else { return }
            self.backgroundGeneration += 1
            self.client.disconnect()
        }
        guard let route else {
            close(false)
            return
        }
        tracker.leave(route, reason: .backgrounded, onSettled: close)
        Task { [weak self] in
            try? await Task.sleep(for: Self.backgroundDrain)
            guard self?.backgroundGeneration == generation else { return }
            close(false)
        }
    }

    static let backgroundDrain: Duration = .milliseconds(1500)

    @discardableResult
    func on(_ event: RealtimeServerEvent, _ handler: @escaping (JSONValue?) -> Void) -> RealtimeClient.Subscription {
        let subscription = client.on(event, handler)
        subscriptions.append(subscription)
        return subscription
    }
}
