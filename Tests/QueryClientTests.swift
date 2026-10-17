import XCTest
@testable import AppHost

/// `QueryClient`: the stale time, a forced refetch, invalidation by key or prefix, one fetch shared
/// by concurrent readers, the one retry, and `Mutation` (test plan § 8, `QueryClient` row).
final class QueryClientTests: XCTestCase {
    /// A fetcher that counts its calls and answers its call number.
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var failures = 0
        var delay: Duration = .zero

        var count: Int {
            lock.lock(); defer { lock.unlock() }
            return value
        }

        private func take() -> (call: Int, fail: Bool) {
            lock.lock(); defer { lock.unlock() }
            value += 1
            return (value, value <= failures)
        }

        func next() async throws -> Int {
            let (call, fail) = take()
            if delay > .zero { try await Task.sleep(for: delay) }
            if fail { throw URLError(.notConnectedToInternet) }
            return call
        }
    }

    /// A clock the test moves by hand.
    private final class ManualClock: @unchecked Sendable {
        private let lock = NSLock()
        private var current = Date(timeIntervalSince1970: 1_000_000)

        var now: Date {
            lock.lock(); defer { lock.unlock() }
            return current
        }

        func advance(_ seconds: TimeInterval) {
            lock.lock(); defer { lock.unlock() }
            current = current.addingTimeInterval(seconds)
        }
    }

    private func query(
        _ key: QueryKey, _ counter: Counter, stale: TimeInterval = 30, retries: Int = 0
    ) -> Query<Int> {
        Query(key: key, policy: QueryPolicy(staleTime: stale, retryCount: retries, retryDelay: .milliseconds(10))) {
            try await counter.next()
        }
    }

    func testAFreshValueIsServedFromTheCacheUntilItIsStale() async throws {
        let clock = ManualClock()
        let client = QueryClient(clock: { clock.now })
        let counter = Counter()
        let words = query(["words"], counter, stale: 30)

        let first = try await client.fetch(words)
        clock.advance(29)
        let cached = try await client.fetch(words)
        XCTAssertEqual([first, cached], [1, 1])
        XCTAssertEqual(counter.count, 1)

        clock.advance(2)
        let refetched = try await client.fetch(words)
        XCTAssertEqual(refetched, 2, "a value older than the stale time is fetched again")
    }

    func testForceRefetchesAFreshValue() async throws {
        let client = QueryClient()
        let counter = Counter()
        let words = query(["words"], counter)
        _ = try await client.fetch(words)
        let forced = try await client.fetch(words, force: true)
        XCTAssertEqual(forced, 2)
        let cachedValue = await client.cachedValue(for: words)
        XCTAssertEqual(cachedValue, 2)
    }

    func testInvalidatingAPrefixRefetchesEveryKeyUnderItAndNothingElse() async throws {
        let client = QueryClient()
        let page1 = Counter(), page2 = Counter(), other = Counter()
        let first = query(["dictionary", "entries", "1"], page1)
        let second = query(["dictionary", "entries", "2"], page2)
        let summary = query(["profile"], other)
        _ = try await client.fetch(first)
        _ = try await client.fetch(second)
        _ = try await client.fetch(summary)

        await client.invalidate(.prefix(["dictionary"]))
        _ = try await client.fetch(first)
        _ = try await client.fetch(second)
        _ = try await client.fetch(summary)
        XCTAssertEqual([page1.count, page2.count, other.count], [2, 2, 1])

        await client.invalidate(.exact(["profile"]))
        _ = try await client.fetch(summary)
        XCTAssertEqual(other.count, 2)
    }

    func testConcurrentReadersShareOneFetch() async throws {
        let client = QueryClient()
        let counter = Counter()
        counter.delay = .milliseconds(150)
        let words = query(["words"], counter)

        async let a = client.fetch(words)
        async let b = client.fetch(words)
        async let c = client.fetch(words)
        let values = try await [a, b, c]
        XCTAssertEqual(values, [1, 1, 1])
        XCTAssertEqual(counter.count, 1)
    }

    func testAFailedFetchIsRetriedOnceThenFails() async throws {
        let client = QueryClient()
        let flaky = Counter()
        flaky.failures = 1
        let recovered = try await client.fetch(query(["flaky"], flaky, retries: 1))
        XCTAssertEqual(recovered, 2)

        let broken = Counter()
        broken.failures = 5
        do {
            _ = try await client.fetch(query(["broken"], broken, retries: 1))
            XCTFail("expected the second failure to surface")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet)
        }
        XCTAssertEqual(broken.count, 2)
    }

    func testAValueFetchedBeforeAnInvalidationIsNotCached() async throws {
        let client = QueryClient()
        let counter = Counter()
        counter.delay = .milliseconds(200)
        let words = query(["words"], counter)
        let slow = Task { try await client.fetch(words) }
        try await Task.sleep(for: .milliseconds(50))
        await client.invalidate(.exact(["words"]))
        _ = try? await slow.value

        counter.delay = .zero
        let next = try await client.fetch(words)
        XCTAssertEqual(next, 2, "the invalidated fetch never lands in the cache")
    }

    func testStaleWhileRevalidateAnswersTheOldValueAndRefreshes() async throws {
        let clock = ManualClock()
        let client = QueryClient(clock: { clock.now })
        let counter = Counter()
        let words = query(["words"], counter, stale: 10)

        guard case let .loading(task) = await client.staleWhileRevalidate(words) else {
            return XCTFail("an empty cache loads")
        }
        let loaded = try await task.value
        XCTAssertEqual(loaded, 1)
        guard case .fresh(1) = await client.staleWhileRevalidate(words) else {
            return XCTFail("a fresh value is answered as is")
        }
        clock.advance(11)
        guard case let .stale(old, refresh) = await client.staleWhileRevalidate(words) else {
            return XCTFail("a stale value is answered while it refreshes")
        }
        XCTAssertEqual(old, 1)
        let refreshed = try await refresh.value
        XCTAssertEqual(refreshed, 2)
    }

    func testAMutationInvalidatesWhatItNames() async throws {
        let client = QueryClient()
        let counter = Counter()
        let words = query(["words", "list"], counter)
        _ = try await client.fetch(words)
        let save = Mutation<String, String>(invalidates: [.prefix(["words"])]) { "saved \($0)" }
        let output = try await save("cat", using: client)
        XCTAssertEqual(output, "saved cat")
        _ = try await client.fetch(words)
        XCTAssertEqual(counter.count, 2)
    }

    func testAKeyReadAsAnotherTypeIsRefused() async throws {
        let client = QueryClient()
        let counter = Counter()
        _ = try await client.fetch(query(["shared"], counter))
        let asText = Query<String>(key: ["shared"]) { "text" }
        do {
            _ = try await client.fetch(asText)
            XCTFail("expected a type mismatch")
        } catch {
            XCTAssertEqual(error as? QueryClientError, .keyTypeMismatch(["shared"]))
        }
    }
}
