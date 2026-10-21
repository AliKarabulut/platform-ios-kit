import Combine
import Foundation

/// Feature-owned account state. A disabled capability is unavailable, never demo content.
@MainActor
final class BadgeStore: ObservableObject {
    enum Phase: Equatable { case idle, loading, loaded, unavailable, failed }
    @Published private(set) var items: [BadgeItem] = []
    @Published private(set) var equippedID: String?
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var isSaving = false
    private var client: BadgeClient?
    private var userID: String?
    private var generation = 0

    var equipped: BadgeItem? { items.first { $0.id == equippedID && $0.isEarned } }

    func load(apiClient: APIClient?, userID: String?) async {
        generation += 1
        let generation = generation
        if self.userID != userID {
            items = []
            equippedID = nil
        }
        self.userID = userID
        guard let apiClient, userID != nil else {
            client = nil
            phase = .unavailable
            return
        }
        let client = BadgeClient(apiClient: apiClient)
        self.client = client
        phase = .loading
        do {
            let catalogue = try await client.refresh()
            guard generation == self.generation else { return }
            apply(catalogue)
            phase = .loaded
        } catch is CancellationError {
            if generation == self.generation { phase = .idle }
        } catch let error as BackendAPIError where error.statusCode == 404 {
            guard generation == self.generation else { return }
            items = []
            equippedID = nil
            phase = .unavailable
        } catch {
            guard generation == self.generation else { return }
            phase = .failed
        }
    }

    func equip(_ id: String?) async throws {
        guard let client, !isSaving, phase == .loaded else { throw BadgeStoreError.unavailable }
        guard id == nil || items.contains(where: { $0.id == id && $0.isEarned }) else {
            throw BadgeStoreError.unavailable
        }
        let generation = generation
        isSaving = true
        defer { isSaving = false }
        let catalogue = try await client.equip(id)
        guard generation == self.generation else { return }
        apply(catalogue)
    }

    private func apply(_ catalogue: BadgeCatalogue) {
        items = catalogue.items
        equippedID = catalogue.equippedBadgeId
    }
}
nonisolated enum BadgeStoreError: Error, Sendable { case unavailable }
