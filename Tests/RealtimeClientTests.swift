import XCTest
@testable import AppHost

/// The realtime transport: the connection's reconnect back-off after a dropped transport, ack
/// timeouts, and the client's slower retry after a refusal (with one token refresh, REFRESH-U5) or
/// a server close (RT-U2). The socket is a fake channel the test drives frame by frame.
@MainActor
final class RealtimeClientTests: XCTestCase {
    /// One fake web socket: the test pushes server frames and reads what the client sent.
    nonisolated final class FakeChannel: WebSocketChannel, @unchecked Sendable {
        private let lock = NSLock()
        private var inbox: [String] = []
        private var waiter: CheckedContinuation<String, Error>?
        private var closed = false
        private var sentFrames: [String] = []

        var sent: [String] {
            lock.lock(); defer { lock.unlock() }
            return sentFrames
        }

        func send(_ text: String) {
            lock.lock(); defer { lock.unlock() }
            sentFrames.append(text)
        }

        /// A frame from the server.
        func deliver(_ frame: String) {
            lock.lock()
            if let waiter {
                self.waiter = nil
                lock.unlock()
                waiter.resume(returning: frame)
            } else {
                inbox.append(frame)
                lock.unlock()
            }
        }

        /// The transport drops.
        func drop() {
            lock.lock()
            closed = true
            let waiter = self.waiter
            self.waiter = nil
            lock.unlock()
            waiter?.resume(throwing: URLError(.networkConnectionLost))
        }

        func receive() async throws -> String {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                if closed {
                    lock.unlock()
                    continuation.resume(throwing: URLError(.networkConnectionLost))
                } else if !inbox.isEmpty {
                    let frame = inbox.removeFirst()
                    lock.unlock()
                    continuation.resume(returning: frame)
                } else {
                    waiter = continuation
                    lock.unlock()
                }
            }
        }

        func close() { drop() }

        func close(afterSending text: String) {
            send(text)
            drop()
        }
    }

    nonisolated final class FakeOpener: WebSocketChannelOpening, @unchecked Sendable {
        private let lock = NSLock()
        private var opened: [FakeChannel] = []

        var channels: [FakeChannel] {
            lock.lock(); defer { lock.unlock() }
            return opened
        }

        func open(_ url: URL) -> any WebSocketChannel {
            let channel = FakeChannel()
            lock.lock(); defer { lock.unlock() }
            opened.append(channel)
            return channel
        }
    }

    /// Records every sleep; a back-off step returns at once, while the connect timeout (20 s), the
    /// ping watchdog (40 s) and the default ack bound (10 s) wait until they are cancelled.
    nonisolated final class SleepLog: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [Duration] = []
        private let blocking: Set<Duration> = [.seconds(10), .seconds(20), .seconds(40)]

        var durations: [Duration] {
            lock.lock(); defer { lock.unlock() }
            return all
        }

        private func note(_ duration: Duration) {
            lock.lock(); defer { lock.unlock() }
            all.append(duration)
        }

        func sleep(_ duration: Duration) async throws {
            note(duration)
            if !blocking.contains(duration) { return }
            try await Task.sleep(for: .seconds(3_600))
        }
    }

    nonisolated final class TokenBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: String
        private var stale: [String?] = []

        init(_ value: String) { self.value = value }

        var token: String {
            lock.lock(); defer { lock.unlock() }
            return value
        }

        var refreshes: [String?] {
            lock.lock(); defer { lock.unlock() }
            return stale
        }

        func refresh(from staleToken: String?) -> String {
            lock.lock(); defer { lock.unlock() }
            stale.append(staleToken)
            value = "token-\(stale.count + 1)"
            return value
        }
    }

    private static let open = #"0{"sid":"s","upgrades":[],"pingInterval":20000,"pingTimeout":20000}"#
    private static let namespace = "/app"
    private static let connected = #"40/app,{"sid":"ns"}"#

    private let endpoint = URL(string: "ws://kit.test/socket.io/?EIO=4&transport=websocket")!

    private func eventually(
        _ what: String, timeout: TimeInterval = 2, file: StaticString = #filePath, line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "timed out waiting: \(what)", file: file, line: line)
    }

    /// Opens the newest channel's Engine.IO session and, when asked, the namespace.
    private func handshake(_ opener: FakeOpener, index: Int, connect: Bool) async {
        await eventually("channel \(index + 1) opens") { opener.channels.count > index }
        let channel = opener.channels[index]
        channel.deliver(Self.open)
        await eventually("the namespace connect is sent") { channel.sent.contains { $0.hasPrefix("40/app,") } }
        if connect { channel.deliver(Self.connected) }
    }

    /// The connection's reconnect steps (1, 2, 4, 5 s with no jitter).
    private func backoffSteps(_ log: SleepLog) -> [Duration] {
        log.durations.filter { [.seconds(1), .seconds(2), .seconds(4), .seconds(5)].contains($0) }
    }

    /// The client's retry steps after a refusal or a server close.
    private func retrySteps(_ log: SleepLog) -> [Duration] {
        log.durations.filter { RealtimeClient.retryDelays.contains($0) }
    }

    // MARK: SocketIOConnection

    func testADroppedTransportReconnectsWithAGrowingBackOffResetByAConnect() async {
        let opener = FakeOpener()
        let log = SleepLog()
        let connection = SocketIOConnection(
            endpoint: endpoint, namespace: Self.namespace, opener: opener,
            sleep: { try await log.sleep($0) }, jitter: { 1 }
        )
        var signals: [SocketIOConnection.Signal] = []
        connection.onSignal = { signals.append($0) }
        connection.connect(auth: .object(["token": .string("t")]))

        await handshake(opener, index: 0, connect: true)
        await eventually("connected") { connection.isConnected }
        for index in 0 ..< 5 {
            opener.channels[index].drop()
            await eventually("reconnect \(index + 1)") { opener.channels.count == index + 2 }
        }
        await handshake(opener, index: 5, connect: true)
        await eventually("connected again") { connection.isConnected }
        opener.channels[5].drop()
        await eventually("reconnect after a connect") { opener.channels.count == 7 }

        XCTAssertEqual(
            backoffSteps(log),
            [.seconds(1), .seconds(2), .seconds(4), .seconds(5), .seconds(5), .seconds(1)],
            "1 s doubling to a 5 s ceiling; a connect starts over"
        )
        XCTAssertEqual(signals.filter { $0 == .connected }.count, 2)
        XCTAssertEqual(signals.filter { $0 == .disconnected }.count, 2, "only a connected socket reports a drop")
        connection.disconnect()
    }

    func testAnUnansweredAckResolvesEmptyAndADropResolvesThePendingOnes() async {
        let opener = FakeOpener()
        let log = SleepLog()
        let connection = SocketIOConnection(
            endpoint: endpoint, namespace: Self.namespace, opener: opener,
            sleep: { try await log.sleep($0) }, jitter: { 1 }
        )
        connection.connect(auth: .object([:]))
        await handshake(opener, index: 0, connect: true)
        await eventually("connected") { connection.isConnected }

        var timedOut: [JSONValue?] = []
        var answered: [JSONValue?] = []
        var dropped: [JSONValue?] = []
        XCTAssertTrue(connection.emit("a", payload: .object([:]), timeout: .milliseconds(1)) { timedOut.append($0) })
        XCTAssertTrue(connection.emit("b", payload: .object([:]), timeout: .seconds(10)) { answered.append($0) })
        XCTAssertTrue(connection.emit("c", payload: .object([:]), timeout: .seconds(10)) { dropped.append($0) })
        await eventually("the short ack times out") { timedOut.count == 1 }
        XCTAssertEqual(timedOut, [nil])

        opener.channels[0].deliver(#"43/app,1[{"ok":true}]"#)
        await eventually("the answered ack resolves") { answered.count == 1 }
        XCTAssertEqual(answered, [.object(["ok": .bool(true)])])

        opener.channels[0].drop()
        await eventually("a drop resolves what is still pending") { dropped.count == 1 }
        XCTAssertEqual(dropped, [nil])
        XCTAssertFalse(connection.emit("d", payload: .object([:])), "nothing is sent while down")
        connection.disconnect()
    }

    // MARK: RealtimeClient

    private func client(
        _ opener: FakeOpener, _ log: SleepLog, tokens: TokenBox
    ) -> RealtimeClient {
        let connection = SocketIOConnection(
            endpoint: endpoint, namespace: Self.namespace, opener: opener,
            sleep: { try await log.sleep($0) }, jitter: { 1 }
        )
        return RealtimeClient(
            connection: connection,
            handshake: { RealtimeHandshake(token: tokens.token, deviceID: "install-1") },
            refresh: { stale in tokens.refresh(from: stale) },
            sleep: { try await log.sleep($0) }
        )
    }

    func testARefusedHandshakeRefreshesTheTokenOnceAndConnectsWithTheNewOne() async {
        let opener = FakeOpener()
        let log = SleepLog()
        let tokens = TokenBox("token-1")
        let realtime = client(opener, log, tokens: tokens)
        var statuses: [Bool] = []
        realtime.onStatus { statuses.append($0) }

        realtime.connect()
        await handshake(opener, index: 0, connect: false)
        XCTAssertTrue(opener.channels[0].sent.contains { $0.contains(#""token":"token-1""#) })
        opener.channels[0].deliver(#"44/app,{"message":"unauthorized","data":{"code":"AUTH_TOKEN_EXPIRED"}}"#)

        await handshake(opener, index: 1, connect: true)
        await eventually("connected with the refreshed token") { realtime.isConnected }
        XCTAssertEqual(tokens.refreshes, ["token-1"], "one refresh, naming the refused token")
        XCTAssertTrue(opener.channels[1].sent.contains { $0.contains(#""token":"token-2""#) })
        XCTAssertEqual(retrySteps(log), [], "the first refusal (a token lapsed while away) refreshes at once")
        XCTAssertEqual(statuses.last, true)
        realtime.shutdown()
    }

    func testAServerCloseIsRetriedOnTheSlowScheduleWithoutARefresh() async {
        let opener = FakeOpener()
        let log = SleepLog()
        let tokens = TokenBox("token-1")
        let realtime = client(opener, log, tokens: tokens)
        realtime.connect()

        for index in 0 ..< 5 {
            await handshake(opener, index: index, connect: true)
            await eventually("connected \(index + 1)") { realtime.isConnected }
            opener.channels[index].deliver("41/app,")
            await eventually("closed \(index + 1)") { !realtime.isConnected }
        }
        await eventually("the fifth retry opens a channel") { opener.channels.count == 6 }

        XCTAssertEqual(
            retrySteps(log),
            [.seconds(5), .seconds(15), .seconds(30), .seconds(60), .seconds(60)],
            "5, 15, 30, then every 60 s; an accepted connection does not reset the schedule"
        )
        XCTAssertTrue(tokens.refreshes.isEmpty)
        realtime.shutdown()
        XCTAssertFalse(realtime.isConnected)
    }

    func testAnEventReachesItsListenersUntilTheyCancel() async {
        let opener = FakeOpener()
        let log = SleepLog()
        let realtime = client(opener, log, tokens: TokenBox("token-1"))
        realtime.connect()
        await handshake(opener, index: 0, connect: true)
        await eventually("connected") { realtime.isConnected }

        let event = RealtimeServerEvent.dictionaryEntryAdded
        var payloads: [JSONValue?] = []
        let subscription = realtime.on(event) { payloads.append($0) }
        opener.channels[0].deliver(#"42/app,["\#(event.rawValue)",{"n":1}]"#)
        await eventually("the event arrives") { payloads.count == 1 }
        subscription.cancel()
        opener.channels[0].deliver(#"42/app,["\#(event.rawValue)",{"n":2}]"#)
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(payloads, [.object(["n": .integer(1)])])
        realtime.shutdown()
    }
}
