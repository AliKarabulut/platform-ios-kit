import Foundation

@MainActor
final class TrailingDebouncer<Value> {
    private let delay: Duration
    private let apply: @MainActor (Value) -> Void
    private var pending: Value?
    private var task: Task<Void, Never>?

    init(delay: Duration, apply: @escaping @MainActor (Value) -> Void) {
        self.delay = delay
        self.apply = apply
    }

    var hasPending: Bool { pending != nil }

    func send(_ value: Value) {
        pending = value
        task?.cancel()
        let delay = self.delay
        task = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    func flush() {
        task?.cancel()
        task = nil
        guard let value = pending else { return }
        pending = nil
        apply(value)
    }

    func cancel() {
        task?.cancel()
        task = nil
        pending = nil
    }
}
