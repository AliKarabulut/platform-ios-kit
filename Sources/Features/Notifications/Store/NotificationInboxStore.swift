import Combine
import Foundation

/// Session-scoped inbox and unread summary. The host owns presentation, routing and badge APIs.
@MainActor
final class NotificationInboxStore: ObservableObject {
    enum Phase: Equatable { case idle, loading, loaded, failed }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var items: [AppNotification] = []
    @Published private(set) var unreadCount = 0
    @Published private(set) var nextCursor: String?
    @Published private(set) var isLoadingMore = false
    @Published private(set) var isMarkingRead = false
    @Published private(set) var mutationFailed = false
    @Published private(set) var paginationFailed = false
    var activity: ActivityReporter = .disabled

    private let client: (any NotificationsClientProtocol)?
    private let queries: QueryClient?
    private let updateBadge: @MainActor (Int) -> Void
    private let now: @Sendable () -> Date
    private var identity: String?
    private var generation = 0
    private var pageGeneration = 0
    private var referenceDate = Date()
    private var isRefreshingUnread = false
    private var refreshUnreadAgain = false
    private let policy = QueryPolicy(staleTime: 30, gcTime: 300, retryCount: 1, retryDelay: .seconds(1))

    init(
        client: (any NotificationsClientProtocol)?, queryClient: QueryClient?,
        now: @escaping @Sendable () -> Date = Date.init,
        updateBadge: @escaping @MainActor (Int) -> Void = { _ in }
    ) {
        self.client = client
        queries = queryClient
        self.now = now
        self.updateBadge = updateBadge
    }

    func sessionChanged(identity: String?) {
        guard identity != self.identity else { return }
        self.identity = identity
        generation += 1
        pageGeneration += 1
        items = []
        nextCursor = nil
        unreadCount = 0
        phase = .idle
        isLoadingMore = false
        isMarkingRead = false
        mutationFailed = false
        paginationFailed = false
        isRefreshingUnread = false
        refreshUnreadAgain = false
        updateBadge(0)
    }

    func refreshUnread(force: Bool = false) async {
        guard let client, let queries, let identity else { return }
        if isRefreshingUnread {
            refreshUnreadAgain = refreshUnreadAgain || force
            return
        }
        let generation = generation
        isRefreshingUnread = true
        defer { if generation == self.generation { isRefreshingUnread = false } }
        var force = force
        repeat {
            refreshUnreadAgain = false
            do {
                let result = try await queries.fetch(Query(
                    key: ["notification-inbox", identity, "unread"], policy: policy
                ) { try await client.unreadCount() }, force: force)
                try Task.checkCancellation()
                guard generation == self.generation else { return }
                unreadCount = max(0, result.unreadCount)
                updateBadge(unreadCount)
            } catch {
                guard generation == self.generation else { return }
                if Task.isCancelled { return }
                // Supplementary badge failures retain the last server-confirmed count.
            }
            force = true
        } while refreshUnreadAgain
    }

    func load(force: Bool = false) async {
        guard phase != .loading else { return }
        guard let client, let queries, let identity else { phase = .failed; return }
        let generation = generation
        pageGeneration += 1
        let pageGeneration = pageGeneration
        isLoadingMore = false
        phase = .loading
        do {
            let page = try await queries.fetch(Query(
                key: ["notification-inbox", identity, "page", "first"], policy: policy
            ) { try await client.list(cursor: nil, limit: 20) }, force: force)
            try Task.checkCancellation()
            guard generation == self.generation, pageGeneration == self.pageGeneration else { return }
            items = unique(page.items)
            nextCursor = page.nextCursor
            referenceDate = now()
            mutationFailed = false
            paginationFailed = false
            phase = .loaded
            await refreshUnread(force: true)
        } catch {
            guard generation == self.generation, pageGeneration == self.pageGeneration else { return }
            phase = Task.isCancelled ? (items.isEmpty ? .idle : .loaded) : .failed
        }
    }

    func loadMore() async {
        guard phase == .loaded, let cursor = nextCursor, !isLoadingMore,
              let client, let queries, let identity else { return }
        let generation = generation
        let pageGeneration = pageGeneration
        isLoadingMore = true
        defer {
            if generation == self.generation, pageGeneration == self.pageGeneration { isLoadingMore = false }
        }
        do {
            let page = try await queries.fetch(Query(
                key: ["notification-inbox", identity, "page", cursor], policy: policy
            ) { try await client.list(cursor: cursor, limit: 20) }, force: paginationFailed)
            try Task.checkCancellation()
            guard generation == self.generation, pageGeneration == self.pageGeneration else { return }
            items = unique(items + page.items)
            nextCursor = page.nextCursor == cursor ? nil : page.nextCursor
            paginationFailed = false
        } catch {
            guard generation == self.generation, pageGeneration == self.pageGeneration, !Task.isCancelled else { return }
            paginationFailed = true
        }
    }

    func markRead(id: String) async {
        guard items.first(where: { $0.id == id })?.isRead == false else { return }
        await markRead(ids: [id], all: false)
    }

    func markAllRead() async {
        guard unreadCount > 0 || items.contains(where: { !$0.isRead }) else { return }
        activity(.notificationMarkAllRead, ["unread": .int(unreadCount)])
        await markRead(ids: [], all: true)
    }

    private func markRead(ids: [String], all: Bool) async {
        guard !isMarkingRead, let client, let queries, let identity else { return }
        let generation = generation
        isMarkingRead = true
        defer { if generation == self.generation { isMarkingRead = false } }
        do {
            if all {
                _ = try await client.markAllRead()
            } else {
                _ = try await client.markRead(ids: ids)
            }
            try Task.checkCancellation()
            guard generation == self.generation else { return }
            // A page requested before this mutation must not restore its old unread flags.
            pageGeneration += 1
            isLoadingMore = false
            if phase == .loading { phase = items.isEmpty ? .idle : .loaded }
            for index in items.indices where all || ids.contains(items[index].id) {
                items[index].isRead = true
            }
            mutationFailed = false
            await queries.invalidate(.prefix(["notification-inbox", identity]))
            guard generation == self.generation else { return }
            await refreshUnread(force: true)
        } catch {
            guard generation == self.generation, !Task.isCancelled else { return }
            mutationFailed = true
            activity(.notificationReadError, ["op": .string(all ? "mark_all_read" : "mark_read")])
        }
    }

    func sections() -> [(NotificationGroup, [AppNotification])] {
        NotificationGroup.allCases.compactMap { group in
            let values = items.filter { NotificationGroup.group(for: $0.createdAt, relativeTo: referenceDate) == group }
            return values.isEmpty ? nil : (group, values)
        }
    }

    private func unique(_ values: [AppNotification]) -> [AppNotification] {
        var ids: Set<String> = []
        return values.filter { ids.insert($0.id).inserted }
    }
}
