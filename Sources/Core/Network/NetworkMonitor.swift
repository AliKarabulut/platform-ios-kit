import Combine
import Network
import UIKit

/// While offline the path is re-read every 5 s and on every activation: `NWPathMonitor` does not
/// always report a reconnect by itself.
@MainActor
final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()

    private static let offlineRecheck: Duration = .seconds(5)

    @Published private(set) var isOffline = false
    @Published private(set) var isConnectionKnown = false

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "\(AppKitHost.storagePrefix).network-monitor")
    private var pathIsOffline = false
    private var pathGeneration = 0
    private var disprovedGeneration: Int?
    private var recheckTask: Task<Void, Never>?
    private var activeObserver: AnyCancellable?
    private var retryHandlers: [UUID: @MainActor () async -> Void] = [:]

    private init() {
        monitor.pathUpdateHandler = { path in
            let offline = path.status != .satisfied
            Task { @MainActor in NetworkMonitor.shared.apply(pathOffline: offline) }
        }
        monitor.start(queue: queue)
        activeObserver = NotificationCenter.default
            .publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { _ in Task { @MainActor in NetworkMonitor.shared.recheck() } }
    }

    func serverReached() {
        guard pathIsOffline, disprovedGeneration != pathGeneration else { return }
        disprovedGeneration = pathGeneration
        publish()
    }

    func refresh() async {
        recheck()
        let handlers = Array(retryHandlers.values)
        await withTaskGroup(of: Void.self) { group in
            for handler in handlers {
                group.addTask { await handler() }
            }
        }
    }

    func registerRetry(_ handler: @escaping @MainActor () async -> Void) -> UUID {
        let id = UUID()
        retryHandlers[id] = handler
        return id
    }

    func unregisterRetry(_ id: UUID) {
        retryHandlers.removeValue(forKey: id)
    }

    private func apply(pathOffline: Bool) {
        isConnectionKnown = true
        if pathOffline != pathIsOffline {
            pathGeneration += 1
        }
        pathIsOffline = pathOffline
        publish()
    }

    private func publish() {
        let offline = pathIsOffline && disprovedGeneration != pathGeneration
        if offline != isOffline { isOffline = offline }
        if offline {
            startRechecking()
        } else {
            recheckTask?.cancel()
            recheckTask = nil
        }
    }

    private func startRechecking() {
        guard recheckTask == nil else { return }
        recheckTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.offlineRecheck)
                guard !Task.isCancelled else { return }
                self?.recheck()
            }
        }
    }

    private func recheck() {
        apply(pathOffline: monitor.currentPath.status != .satisfied)
    }
}
