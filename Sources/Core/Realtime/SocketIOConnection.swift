import Foundation
import os

/// `send` only enqueues: frames leave in send order and a send failure surfaces as the next
/// `receive` error.
nonisolated protocol WebSocketChannel: AnyObject, Sendable {
    func send(_ text: String)
    func receive() async throws -> String
    func close()
    func close(afterSending text: String)
}

nonisolated protocol WebSocketChannelOpening: Sendable {
    func open(_ url: URL) -> any WebSocketChannel
}

nonisolated enum WebSocketChannelError: Error, Equatable, Sendable {
    case unsupportedMessage
}

nonisolated final class URLSessionWebSocketChannel: WebSocketChannel, @unchecked Sendable {
    // URLSessionWebSocketTask is thread-safe; the class only forwards to it.
    private let task: URLSessionWebSocketTask

    init(task: URLSessionWebSocketTask) {
        self.task = task
        task.resume()
    }

    func send(_ text: String) {
        task.send(.string(text)) { _ in }
    }

    func receive() async throws -> String {
        switch try await task.receive() {
        case let .string(text):
            return text
        case let .data(data):
            guard let text = String(data: data, encoding: .utf8) else {
                throw WebSocketChannelError.unsupportedMessage
            }
            return text
        @unknown default:
            throw WebSocketChannelError.unsupportedMessage
        }
    }

    func close() {
        task.cancel(with: .normalClosure, reason: nil)
    }

    func close(afterSending text: String) {
        let task = self.task
        task.send(.string(text)) { _ in task.cancel(with: .normalClosure, reason: nil) }
        // A send that never completes must not keep the socket open.
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            task.cancel(with: .normalClosure, reason: nil)
        }
    }
}

nonisolated struct URLSessionWebSocketOpener: WebSocketChannelOpening {
    let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func open(_ url: URL) -> any WebSocketChannel {
        URLSessionWebSocketChannel(task: session.webSocketTask(with: url))
    }
}

@MainActor
final class SocketIOConnection {
    private static let log = Logger(subsystem: "\(AppKitHost.logSubsystem).realtime", category: "socket")
    nonisolated enum Signal: Equatable, Sendable {
        case connected
        case disconnected
        /// `code` is the server's lower-cased error code.
        case refused(code: String?)
        /// The server closed the namespace (`socket.disconnect(true)`); the owner decides on a retry.
        case closedByServer
        case event(name: String, payload: JSONValue?)
    }

    typealias Sleep = @Sendable (Duration) async throws -> Void

    private(set) var isConnected = false
    var onSignal: (Signal) -> Void = { _ in }

    private let endpoint: URL
    private let namespace: String
    private let opener: any WebSocketChannelOpening
    private let sleep: Sleep
    private let connectTimeout: Duration
    private let jitter: @Sendable () -> Double

    private var auth: JSONValue = .object([:])
    private var wantsConnection = false
    private var channel: (any WebSocketChannel)?
    private var generation = 0
    private var reconnectAttempt = 0
    private var receiveTask: Task<Void, Never>?
    private var watchdogTask: Task<Void, Never>?
    private var connectTimeoutTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var pingWindow: Duration = .seconds(45)
    private var nextAckID = 0
    private var pendingAcks: [Int: (JSONValue?) -> Void] = [:]

    init(
        endpoint: URL,
        namespace: String,
        opener: any WebSocketChannelOpening = URLSessionWebSocketOpener(),
        connectTimeout: Duration = .seconds(20),
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) },
        jitter: @escaping @Sendable () -> Double = { Double.random(in: 0.5...1.5) }
    ) {
        self.endpoint = endpoint
        self.namespace = namespace
        self.opener = opener
        self.connectTimeout = connectTimeout
        self.sleep = sleep
        self.jitter = jitter
    }

    func connect(auth: JSONValue) {
        self.auth = auth
        wantsConnection = true
        guard channel == nil else { return }
        reconnectTask?.cancel()
        reconnectTask = nil
        open()
    }

    func disconnect() {
        Self.log.debug("disconnect (connected: \(self.isConnected))")
        wantsConnection = false
        reconnectAttempt = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        if isConnected, let channel {
            // Frames already queued (a screen's leave, `app.background`) must leave first.
            self.channel = nil
            channel.close(afterSending: SocketIOCodec.disconnect(namespace: namespace))
        }
        tearDown()
    }

    @discardableResult
    func emit(_ name: String, payload: JSONValue) -> Bool {
        guard isConnected, let channel else { return false }
        channel.send(SocketIOCodec.event(namespace: namespace, name: name, payload: payload))
        return true
    }

    @discardableResult
    func emit(
        _ name: String,
        payload: JSONValue,
        timeout: Duration,
        onAck: @escaping (JSONValue?) -> Void
    ) -> Bool {
        guard isConnected, let channel else { return false }
        let id = nextAckID
        nextAckID += 1
        pendingAcks[id] = onAck
        channel.send(SocketIOCodec.event(namespace: namespace, name: name, payload: payload, ackID: id))
        let sleep = self.sleep
        Task { [weak self] in
            try? await sleep(timeout)
            self?.resolveAck(id, payload: nil)
        }
        return true
    }

    // MARK: - Lifecycle

    private func open() {
        Self.log.debug("open \(self.namespace, privacy: .public)")
        generation += 1
        let current = generation
        let channel = opener.open(endpoint)
        self.channel = channel
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let frame = try await channel.receive()
                    guard let self, self.generation == current else { return }
                    self.handle(frame)
                } catch {
                    self?.transportFailed(generation: current)
                    return
                }
            }
        }
        let sleep = self.sleep
        let connectTimeout = self.connectTimeout
        connectTimeoutTask = Task { [weak self] in
            guard (try? await sleep(connectTimeout)) != nil else { return }
            guard let self, self.generation == current, !self.isConnected else { return }
            self.transportFailed(generation: current)
        }
    }

    private func handle(_ frame: String) {
        guard let packet = SocketIOCodec.decode(frame) else { return }
        switch packet {
        case let .open(handshake):
            pingWindow = handshake.pingInterval + handshake.pingTimeout
            armWatchdog()
            channel?.send(SocketIOCodec.connect(namespace: namespace, auth: auth))
        case .ping:
            channel?.send(SocketIOCodec.pong)
            armWatchdog()
        case .noop:
            break
        case .close:
            transportFailed(generation: generation)
        case let .connected(ns) where ns == namespace:
            connectTimeoutTask?.cancel()
            reconnectAttempt = 0
            isConnected = true
            Self.log.debug("connected")
            onSignal(.connected)
        case let .connectError(ns, code) where ns == namespace:
            Self.log.debug("refused: \(code ?? "-", privacy: .public)")
            // Final: retrying with the same credentials earns the same refusal.
            wantsConnection = false
            tearDown()
            onSignal(.refused(code: code))
        case let .disconnected(ns) where ns == namespace:
            // Not retried here: the owner retries on a slower schedule than a dropped transport.
            wantsConnection = false
            tearDown()
            onSignal(.closedByServer)
        case let .event(ns, name, payload, _) where ns == namespace:
            onSignal(.event(name: name, payload: payload))
        case let .ack(ns, id, payload) where ns == namespace:
            resolveAck(id, payload: payload ?? .null)
        default:
            break
        }
    }

    private func armWatchdog() {
        watchdogTask?.cancel()
        let current = generation
        let window = pingWindow
        let sleep = self.sleep
        watchdogTask = Task { [weak self] in
            guard (try? await sleep(window)) != nil else { return }
            self?.transportFailed(generation: current)
        }
    }

    private func transportFailed(generation failed: Int) {
        guard failed == generation, channel != nil else { return }
        Self.log.debug("transport failed; reconnect wanted: \(self.wantsConnection)")
        tearDown()
        scheduleReconnect()
    }

    private func scheduleReconnect() {
        guard wantsConnection, reconnectTask == nil else { return }
        let base = min(5.0, pow(2.0, Double(reconnectAttempt)))
        reconnectAttempt += 1
        let delay = Duration.milliseconds(Int64(base * jitter() * 1000))
        let sleep = self.sleep
        reconnectTask = Task { [weak self] in
            guard (try? await sleep(delay)) != nil else { return }
            guard let self else { return }
            self.reconnectTask = nil
            guard self.wantsConnection, self.channel == nil else { return }
            self.open()
        }
    }

    private func tearDown() {
        generation += 1
        let wasConnected = isConnected
        isConnected = false
        receiveTask?.cancel()
        receiveTask = nil
        watchdogTask?.cancel()
        watchdogTask = nil
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        channel?.close()
        channel = nil
        let acks = pendingAcks
        pendingAcks.removeAll()
        for (_, onAck) in acks.sorted(by: { $0.key < $1.key }) { onAck(nil) }
        if wasConnected { onSignal(.disconnected) }
    }

    private func resolveAck(_ id: Int, payload: JSONValue?) {
        guard let onAck = pendingAcks.removeValue(forKey: id) else { return }
        onAck(payload)
    }
}
