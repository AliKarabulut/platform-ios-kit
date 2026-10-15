import Foundation

actor AuthSessionInvalidationRelay {
    typealias Handler = @MainActor @Sendable (PersistedAccountKind) async -> Void

    private var handler: Handler?
    private var pendingKind: PersistedAccountKind?

    func install(_ handler: @escaping Handler) async {
        self.handler = handler
        guard let pendingKind else { return }
        self.pendingKind = nil
        await handler(pendingKind)
    }

    func sessionWasInvalidated(kind: PersistedAccountKind) async {
        guard let handler else {
            pendingKind = kind
            return
        }
        await handler(kind)
    }
}
