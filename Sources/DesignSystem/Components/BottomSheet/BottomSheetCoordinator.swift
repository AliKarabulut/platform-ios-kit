import Foundation

@MainActor
final class BottomSheetCoordinator {
    static let shared = BottomSheetCoordinator()

    enum Motion: Equatable {
        case moving
        case settled
    }

    private struct Entry {
        let requestDismissal: @MainActor () -> Void
        var motion: Motion?
    }

    private struct WaitingPresentation {
        let excludedID: String?
        let present: @MainActor () -> Void
    }

    private var entries: [String: Entry] = [:]
    private var waitingPresentations: [UUID: WaitingPresentation] = [:]
    private var motionListeners: [UUID: @MainActor () -> Void] = [:]

    func register(id: String, requestDismissal: @escaping @MainActor () -> Void) {
        entries[id] = Entry(requestDismissal: requestDismissal, motion: .moving)
        notifyMotion()
    }

    func unregister(id: String) {
        let removed = entries.removeValue(forKey: id) != nil
        resumeEligiblePresentations()
        if removed { notifyMotion() }
    }

    func setMotion(_ motion: Motion, for id: String) {
        guard var entry = entries[id], entry.motion != motion else {
            return
        }

        entry.motion = motion
        entries[id] = entry
        notifyMotion()
    }

    func observeMotion(_ listener: @escaping @MainActor () -> Void) -> ProductTourRegistration {
        let token = UUID()
        motionListeners[token] = listener
        return ProductTourRegistration { [weak self] in self?.motionListeners[token] = nil }
    }

    private func notifyMotion() {
        for listener in motionListeners.values { listener() }
    }

    func isSettled(id: String? = nil) -> Bool {
        if let id {
            return entries[id]?.motion == .settled
        }

        let motions = entries.values.compactMap(\.motion)
        return motions.contains(.settled) && !motions.contains(.moving)
    }

    func openIDs(excluding excludedID: String? = nil) -> [String] {
        entries.keys
            .filter { $0 != excludedID }
            .sorted()
    }

    func closeOthers(excluding excludedID: String? = nil) {
        let dismissals = entries
            .filter { $0.key != excludedID }
            .map(\.value.requestDismissal)

        dismissals.forEach { $0() }
    }

    @discardableResult
    func requestPresentation(
        id: String? = nil,
        present: @escaping @MainActor () -> Void
    ) -> BottomSheetPresentationRequest {
        guard !hasOpenSheet(excluding: id) else {
            let requestID = UUID()
            waitingPresentations[requestID] = WaitingPresentation(
                excludedID: id,
                present: present
            )
            closeOthers(excluding: id)

            return BottomSheetPresentationRequest { [weak self] in
                self?.waitingPresentations.removeValue(forKey: requestID)
            }
        }

        present()
        return BottomSheetPresentationRequest()
    }

    private func hasOpenSheet(excluding excludedID: String?) -> Bool {
        entries.keys.contains { $0 != excludedID }
    }

    private func resumeEligiblePresentations() {
        let eligible = waitingPresentations.filter {
            !hasOpenSheet(excluding: $0.value.excludedID)
        }

        for (id, request) in eligible {
            waitingPresentations.removeValue(forKey: id)
            request.present()
        }
    }
}

@MainActor
final class BottomSheetPresentationRequest {
    private var cancellation: (@MainActor () -> Void)?

    init(cancellation: (@MainActor () -> Void)? = nil) {
        self.cancellation = cancellation
    }

    func cancel() {
        cancellation?()
        cancellation = nil
    }
}

extension BottomSheetCoordinator: ProductTourSheetMonitor {
    var isSheetSettled: Bool { isSettled() }

    func observeSheetMotion(_ listener: @escaping @MainActor () -> Void) -> ProductTourRegistration {
        observeMotion(listener)
    }
}
