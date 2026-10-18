import Foundation

nonisolated struct RealtimeHandshake: Equatable, Sendable {
    let token: String
    let deviceID: String

    var auth: JSONValue {
        .object(["token": .string(token), "device_id": .string(deviceID)])
    }
}

/// A refused handshake is retried only through the app's single refresh coordinator, so a refused
/// handshake and a 401 from an HTTP call can never rotate the refresh token twice.
///
/// A dropped transport is retried by the connection itself. Everything the connection treats as
/// final — a refusal, a server-side close, a session not readable yet — is retried here on a slower
/// schedule for as long as a connection is wanted, so the socket never stays down until the next
/// foreground.
@MainActor
final class RealtimeClient {
    typealias HandshakeProvider = @Sendable () async -> RealtimeHandshake?
    typealias TokenRefresher = @Sendable (_ staleToken: String?) async throws -> String?
    typealias Sleep = @Sendable (Duration) async throws -> Void

    static let ackTimeout: Duration = .seconds(10)
    static let retryDelays: [Duration] = [.seconds(5), .seconds(15), .seconds(30), .seconds(60)]

    final class Subscription {
        private var onCancel: (() -> Void)?

        fileprivate init(_ onCancel: @escaping () -> Void) {
            self.onCancel = onCancel
        }

        func cancel() {
            onCancel?()
            onCancel = nil
        }
    }

    private let connection: SocketIOConnection
    private let handshake: HandshakeProvider
    private let refresh: TokenRefresher
    private let sleep: Sleep
    private var wantsConnection = false
    private var connectGeneration = 0
    private var lastHandshake: RealtimeHandshake?
    private var retryTask: Task<Void, Never>?
    // Reset only by `connect()`: a server that accepts and then closes the socket (the per-user
    // socket ceiling) must still push the retries apart.
    private var retryAttempt = 0
    private var eventListeners: [String: [UUID: (JSONValue?) -> Void]] = [:]
    private var statusListeners: [UUID: (Bool) -> Void] = [:]

    init(
        connection: SocketIOConnection,
        handshake: @escaping HandshakeProvider,
        refresh: @escaping TokenRefresher,
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) }
    ) {
        self.connection = connection
        self.handshake = handshake
        self.refresh = refresh
        self.sleep = sleep
        connection.onSignal = { [weak self] signal in self?.handle(signal) }
    }

    var isConnected: Bool { connection.isConnected }

    func connect() {
        #if DEBUG
        // App Store demo: the app lives on its data pack alone, no socket to any backend
        if DemoCapture.isActive { return }
        #endif
        wantsConnection = true
        cancelRetry()
        retryAttempt = 0
        connectGeneration += 1
        let generation = connectGeneration
        let handshake = self.handshake
        Task { [weak self] in
            let credentials = await handshake()
            guard let self, self.wantsConnection, self.connectGeneration == generation else { return }
            guard let credentials else {
                self.scheduleRetry(refreshing: false)
                return
            }
            self.lastHandshake = credentials
            self.connection.connect(auth: credentials.auth)
        }
    }

    func disconnect() {
        wantsConnection = false
        connectGeneration += 1
        cancelRetry()
        connection.disconnect()
    }

    /// Opens the socket again on the session the handshake reads now.
    func reconnect() {
        disconnect()
        connect()
    }

    /// Must run on sign-out: a socket left open carries the previous user's token, and the next
    /// user's activity would be filed under that account.
    func shutdown() {
        disconnect()
        lastHandshake = nil
        notifyStatus(false)
    }

    @discardableResult
    func onStatus(_ listener: @escaping (Bool) -> Void) -> Subscription {
        let id = UUID()
        statusListeners[id] = listener
        listener(isConnected)
        return Subscription { [weak self] in self?.statusListeners[id] = nil }
    }

    @discardableResult
    func on(_ event: RealtimeServerEvent, _ handler: @escaping (JSONValue?) -> Void) -> Subscription {
        let id = UUID()
        eventListeners[event.rawValue, default: [:]][id] = handler
        return Subscription { [weak self] in self?.eventListeners[event.rawValue]?[id] = nil }
    }

    @discardableResult
    func emit(_ event: RealtimeClientEvent) -> Bool {
        connection.emit(event.name, payload: event.payload)
    }

    @discardableResult
    func emit(_ event: RealtimeClientEvent, onAck: @escaping (RealtimeAck?) -> Void) -> Bool {
        emit(event, timeout: Self.ackTimeout, onAck: onAck)
    }

    /// Like `emit(_:onAck:)` with its own bound: an action that has an HTTP fallback (a game
    /// answer inside an 8-second round) cannot wait the default ten seconds for a lost ack.
    @discardableResult
    func emit(_ event: RealtimeClientEvent, timeout: Duration, onAck: @escaping (RealtimeAck?) -> Void) -> Bool {
        connection.emit(event.name, payload: event.payload, timeout: timeout) { value in
            onAck(RealtimeAck(value))
        }
    }

    // MARK: - Private

    private func handle(_ signal: SocketIOConnection.Signal) {
        switch signal {
        case .connected:
            cancelRetry()
            notifyStatus(true)
        case .disconnected:
            notifyStatus(false)
        case .refused:
            notifyStatus(false)
            // The first refusal is an access token that lapsed while the app was away: refresh it
            // now. Waiting out the first delay lost every short visit to the app and filed the
            // actions it held at the late connect.
            scheduleRetry(refreshing: true, immediately: retryAttempt == 0)
        case .closedByServer:
            scheduleRetry(refreshing: false)
        case let .event(name, payload):
            guard let listeners = eventListeners[name] else { return }
            for listener in listeners.values { listener(payload) }
        }
    }

    private func notifyStatus(_ connected: Bool) {
        for listener in statusListeners.values { listener(connected) }
    }

    private func cancelRetry() {
        retryTask?.cancel()
        retryTask = nil
    }

    private func scheduleRetry(refreshing: Bool, immediately: Bool = false) {
        guard wantsConnection, retryTask == nil else { return }
        let delays = Self.retryDelays
        let delay: Duration? = immediately ? nil : delays[min(retryAttempt, delays.count - 1)]
        retryAttempt += 1
        let generation = connectGeneration
        let sleep = self.sleep
        let refresh = self.refresh
        let handshake = self.handshake
        let staleToken = lastHandshake?.token
        retryTask = Task { [weak self] in
            if let delay {
                guard (try? await sleep(delay)) != nil else { return }
            }
            if refreshing {
                // A terminal refresh failure clears the session and the app root shuts this client
                // down; any other failure (no network) is tried again later.
                let token = try? await refresh(staleToken)
                if token?.isEmpty ?? true {
                    guard let self, !Task.isCancelled else { return }
                    self.retryTask = nil
                    self.scheduleRetry(refreshing: true)
                    return
                }
            }
            let credentials = await handshake()
            guard let self, !Task.isCancelled else { return }
            self.retryTask = nil
            guard self.wantsConnection, self.connectGeneration == generation,
                  !self.connection.isConnected
            else { return }
            guard let credentials else {
                self.scheduleRetry(refreshing: false)
                return
            }
            self.lastHandshake = credentials
            self.connection.connect(auth: credentials.auth)
        }
    }
}
