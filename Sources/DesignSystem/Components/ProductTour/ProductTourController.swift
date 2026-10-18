import Foundation

@MainActor
final class ProductTourController<Event: Sendable>: ObservableObject {
    typealias Step = ProductTourStep<Event>

    struct Running {
        let index: Int
        let step: Step
        let total: Int

        var isLast: Bool { index == total - 1 }
    }

    @Published private(set) var running: Running?
    @Published private(set) var isSuspended = false

    let steps: [Step]
    var onFinish: ((ProductTourOutcome, _ stepKey: String) -> Void)?
    var onStep: ((Step) -> Void)?

    init(steps: [Step]) {
        self.steps = steps
    }

    var isRunning: Bool { running != nil }

    @discardableResult
    func start() -> Bool {
        start(at: nil)
    }

    @discardableResult
    func start(at stepKey: String?) -> Bool {
        guard running == nil, !steps.isEmpty else { return false }
        isSuspended = false
        let index = stepKey.flatMap { key in steps.firstIndex { $0.key == key } } ?? 0
        go(to: index)
        return true
    }

    func suspend() {
        guard running != nil else { return }
        isSuspended = true
    }

    func resume() {
        guard running != nil else { return }
        isSuspended = false
    }

    func next() {
        guard let running, running.step.waitsForNext else { return }
        forward()
    }

    func emit(_ event: Event) {
        guard let running, running.step.accepts(event) else { return }
        forward()
    }

    func skip() {
        guard let running else { return }
        finish(.skipped, stepKey: running.step.key)
    }

    func reset() {
        running = nil
        isSuspended = false
    }

    private func forward() {
        guard let running else { return }
        let nextIndex = running.index + 1
        if nextIndex >= steps.count {
            finish(.completed, stepKey: running.step.key)
        } else {
            go(to: nextIndex)
        }
    }

    private func go(to index: Int) {
        guard steps.indices.contains(index) else { return }
        let step = steps[index]
        running = Running(index: index, step: step, total: steps.count)
        onStep?(step)
    }

    private func finish(_ outcome: ProductTourOutcome, stepKey: String) {
        running = nil
        isSuspended = false
        onFinish?(outcome, stepKey)
    }
}
