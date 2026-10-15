import Foundation

nonisolated struct QueryKey: Hashable, Sendable, ExpressibleByArrayLiteral {
    let components: [String]

    init(_ components: [String]) {
        precondition(!components.isEmpty, "Query keys cannot be empty.")
        self.components = components
    }

    init(arrayLiteral elements: String...) {
        self.init(elements)
    }

    func hasPrefix(_ prefix: QueryKey) -> Bool {
        components.starts(with: prefix.components)
    }
}

nonisolated struct QueryPolicy: Equatable, Sendable {
    static let `default` = QueryPolicy()

    let staleTime: TimeInterval
    let gcTime: TimeInterval
    let retryCount: Int
    let retryDelay: Duration

    init(
        staleTime: TimeInterval = 30,
        gcTime: TimeInterval = 5 * 60,
        retryCount: Int = 1,
        retryDelay: Duration = .seconds(1)
    ) {
        precondition(staleTime >= 0 && gcTime >= 0 && retryCount >= 0)
        self.staleTime = staleTime
        self.gcTime = gcTime
        self.retryCount = retryCount
        self.retryDelay = retryDelay
    }
}

nonisolated struct Query<Value: Sendable>: Sendable {
    let key: QueryKey
    let policy: QueryPolicy
    let fetcher: @Sendable () async throws -> Value

    init(
        key: QueryKey,
        policy: QueryPolicy = .default,
        fetcher: @escaping @Sendable () async throws -> Value
    ) {
        self.key = key
        self.policy = policy
        self.fetcher = fetcher
    }
}

nonisolated enum QueryMatch: Sendable {
    case exact(QueryKey)
    case prefix(QueryKey)
}

nonisolated enum QueryResolution<Value: Sendable>: Sendable {
    case fresh(Value)
    case stale(Value, refresh: Task<Value, Error>)
    case loading(Task<Value, Error>)
}

actor QueryClient {
    typealias Clock = @Sendable () -> Date

    private final class ValueBox: @unchecked Sendable {
        let value: any Sendable
        let valueType: ObjectIdentifier

        init<Value: Sendable>(_ value: Value) {
            self.value = value
            valueType = ObjectIdentifier(Value.self)
        }
    }

    private struct CacheEntry: Sendable {
        var box: ValueBox
        var updatedAt: Date
        var lastAccessedAt: Date
        var policy: QueryPolicy
        var isInvalidated: Bool
    }

    private struct InFlight: Sendable {
        let id: UUID
        let generation: Int
        let valueType: ObjectIdentifier
        let task: Task<ValueBox, Error>
    }

    private var cache: [QueryKey: CacheEntry] = [:]
    private var inFlight: [QueryKey: InFlight] = [:]
    private var generations: [QueryKey: Int] = [:]
    private let clock: Clock

    init(clock: @escaping Clock = { Date() }) {
        self.clock = clock
    }

    func cachedValue<Value: Sendable>(for query: Query<Value>) -> Value? {
        collectGarbage()
        guard var entry = cache[query.key], entry.box.valueType == ObjectIdentifier(Value.self) else {
            return nil
        }
        entry.lastAccessedAt = clock()
        cache[query.key] = entry
        return entry.box.value as? Value
    }

    func fetch<Value: Sendable>(_ query: Query<Value>, force: Bool = false) async throws -> Value {
        collectGarbage()
        let now = clock()
        if let entry = cache[query.key], entry.box.valueType != ObjectIdentifier(Value.self) {
            throw QueryClientError.keyTypeMismatch(query.key)
        }
        if !force,
           var entry = cache[query.key],
           entry.box.valueType == ObjectIdentifier(Value.self),
           !entry.isInvalidated,
           now.timeIntervalSince(entry.updatedAt) < query.policy.staleTime,
           let value = entry.box.value as? Value
        {
            entry.lastAccessedAt = now
            cache[query.key] = entry
            return value
        }

        if let existing = inFlight[query.key] {
            guard existing.valueType == ObjectIdentifier(Value.self) else {
                throw QueryClientError.keyTypeMismatch(query.key)
            }
            let box = try await existing.task.value
            try Task.checkCancellation()
            guard let value = box.value as? Value else {
                throw QueryClientError.keyTypeMismatch(query.key)
            }
            return value
        }

        let generation = generations[query.key, default: 0]
        let requestID = UUID()
        let task = Task<ValueBox, Error> {
            var remainingRetries = query.policy.retryCount
            while true {
                do {
                    let value = try await query.fetcher()
                    try Task.checkCancellation()
                    return ValueBox(value)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    guard remainingRetries > 0 else { throw error }
                    remainingRetries -= 1
                    try await Task.sleep(for: query.policy.retryDelay)
                }
            }
        }
        inFlight[query.key] = InFlight(
            id: requestID,
            generation: generation,
            valueType: ObjectIdentifier(Value.self),
            task: task
        )

        do {
            let box = try await task.value
            if inFlight[query.key]?.id == requestID {
                inFlight[query.key] = nil
            }
            let completedAt = clock()
            if generations[query.key, default: 0] == generation {
                cache[query.key] = CacheEntry(
                    box: box,
                    updatedAt: completedAt,
                    lastAccessedAt: completedAt,
                    policy: query.policy,
                    isInvalidated: false
                )
            }
            try Task.checkCancellation()
            guard let value = box.value as? Value else {
                throw QueryClientError.keyTypeMismatch(query.key)
            }
            return value
        } catch {
            if inFlight[query.key]?.id == requestID {
                inFlight[query.key] = nil
            }
            throw error
        }
    }

    func staleWhileRevalidate<Value: Sendable>(_ query: Query<Value>) -> QueryResolution<Value> {
        collectGarbage()
        let now = clock()
        if var entry = cache[query.key],
           entry.box.valueType == ObjectIdentifier(Value.self),
           let value = entry.box.value as? Value
        {
            entry.lastAccessedAt = now
            cache[query.key] = entry
            if !entry.isInvalidated,
               now.timeIntervalSince(entry.updatedAt) < query.policy.staleTime
            {
                return .fresh(value)
            }
            return .stale(value, refresh: Task { try await self.fetch(query, force: true) })
        }
        return .loading(Task { try await self.fetch(query) })
    }

    func setValue<Value: Sendable>(_ value: Value, for query: Query<Value>) {
        let now = clock()
        cache[query.key] = CacheEntry(
            box: ValueBox(value),
            updatedAt: now,
            lastAccessedAt: now,
            policy: query.policy,
            isInvalidated: false
        )
    }

    func invalidate(_ match: QueryMatch) {
        for key in matchingKeys(match) {
            generations[key, default: 0] += 1
            cache[key]?.isInvalidated = true
            inFlight[key]?.task.cancel()
            inFlight[key] = nil
        }
    }

    func remove(_ match: QueryMatch) {
        for key in matchingKeys(match) {
            generations[key, default: 0] += 1
            cache[key] = nil
            inFlight[key]?.task.cancel()
            inFlight[key] = nil
        }
    }

    func clear() {
        for key in inFlight.keys {
            generations[key, default: 0] += 1
        }
        inFlight.values.forEach { $0.task.cancel() }
        inFlight.removeAll()
        cache.removeAll()
    }

    private func matchingKeys(_ match: QueryMatch) -> [QueryKey] {
        let allKeys = Set(cache.keys).union(inFlight.keys)
        switch match {
        case let .exact(key):
            return allKeys.contains(key) ? [key] : []
        case let .prefix(prefix):
            return allKeys.filter { $0.hasPrefix(prefix) }
        }
    }

    private func collectGarbage() {
        let now = clock()
        cache = cache.filter { key, entry in
            inFlight[key] != nil || now.timeIntervalSince(entry.lastAccessedAt) < entry.policy.gcTime
        }
    }
}

nonisolated enum QueryClientError: Error, Equatable, Sendable {
    case keyTypeMismatch(QueryKey)
}

nonisolated struct Mutation<Input: Sendable, Output: Sendable>: Sendable {
    let execute: @Sendable (Input) async throws -> Output
    let invalidates: [QueryMatch]

    init(
        invalidates: [QueryMatch] = [],
        execute: @escaping @Sendable (Input) async throws -> Output
    ) {
        self.invalidates = invalidates
        self.execute = execute
    }

    func callAsFunction(_ input: Input, using client: QueryClient) async throws -> Output {
        let output = try await execute(input)
        for match in invalidates {
            await client.invalidate(match)
        }
        return output
    }
}
