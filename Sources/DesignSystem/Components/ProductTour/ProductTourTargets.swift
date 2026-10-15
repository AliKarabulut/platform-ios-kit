import SwiftUI
import UIKit

@MainActor
final class ProductTourTargets {
    static let shared = ProductTourTargets()

    typealias Resolver = @MainActor () async -> ProductTourFrame?
    typealias Reveal = @MainActor () async -> Void

    private final class Entry {
        weak var view: UIView?
        var radius: CGFloat
        var ready: Bool
        var action: (@MainActor () -> Void)?

        init(view: UIView, radius: CGFloat, ready: Bool, action: (@MainActor () -> Void)?) {
            self.view = view
            self.radius = radius
            self.ready = ready
            self.action = action
        }
    }

    private var entries: [ProductTourTargetID: Entry] = [:]
    private var resolvers: [ProductTourTargetID: (token: UUID, resolve: Resolver)] = [:]
    private var reveals: [ProductTourTargetID: (token: UUID, reveal: Reveal)] = [:]
    private var readyListeners: [UUID: @MainActor (ProductTourTargetID) -> Void] = [:]

    init() {}

    // MARK: Views

    func register(_ id: ProductTourTargetID, view: UIView, radius: CGFloat, ready: Bool, action: (@MainActor () -> Void)?) {
        let wasReady = entries[id]?.view === view ? entries[id]?.ready : nil
        entries[id] = Entry(view: view, radius: radius, ready: ready, action: action)
        if wasReady != ready { notifyReadyChanged(id) }
    }

    func unregister(_ id: ProductTourTargetID, view: UIView) {
        guard entries[id]?.view === view else { return }
        entries[id] = nil
    }

    func isReady(_ id: ProductTourTargetID) -> Bool {
        liveEntry(id)?.ready ?? true
    }

    func observeReadiness(_ listener: @escaping @MainActor (ProductTourTargetID) -> Void) -> ProductTourRegistration {
        let token = UUID()
        readyListeners[token] = listener
        return ProductTourRegistration { [weak self] in self?.readyListeners[token] = nil }
    }

    // MARK: "Try it"

    func hasAction(_ id: ProductTourTargetID) -> Bool {
        liveEntry(id)?.action != nil
    }

    @discardableResult
    func tryIt(_ id: ProductTourTargetID) -> Bool {
        guard let action = liveEntry(id)?.action else { return false }
        action()
        return true
    }

    // MARK: Looked-up targets and reveals

    func setResolver(_ id: ProductTourTargetID, _ resolve: @escaping Resolver) -> ProductTourRegistration {
        let token = UUID()
        resolvers[id] = (token, resolve)
        return ProductTourRegistration { [weak self] in
            if self?.resolvers[id]?.token == token { self?.resolvers[id] = nil }
        }
    }

    func setReveal(_ id: ProductTourTargetID, _ reveal: @escaping Reveal) -> ProductTourRegistration {
        let token = UUID()
        reveals[id] = (token, reveal)
        return ProductTourRegistration { [weak self] in
            if self?.reveals[id]?.token == token { self?.reveals[id] = nil }
        }
    }

    func invalidate(_ id: ProductTourTargetID) {
        notifyReadyChanged(id)
    }

    func reveal(_ id: ProductTourTargetID) async {
        await reveals[id]?.reveal()
    }

    // MARK: Measuring

    func measure(_ id: ProductTourTargetID) async -> ProductTourFrame? {
        if let resolver = resolvers[id] { return await resolver.resolve() }
        guard let entry = liveEntry(id), let view = entry.view else { return nil }
        let rect = view.convert(view.bounds, to: nil)
        guard rect.width > 0, rect.height > 0 else { return nil }
        return ProductTourFrame(rect: rect, radius: entry.radius)
    }

    private func liveEntry(_ id: ProductTourTargetID) -> Entry? {
        guard let entry = entries[id], let view = entry.view, view.window != nil else { return nil }
        return entry
    }

    private func notifyReadyChanged(_ id: ProductTourTargetID) {
        for listener in readyListeners.values { listener(id) }
    }
}

@MainActor
final class ProductTourRegistration {
    private var cancellation: (@MainActor () -> Void)?

    init(_ cancellation: @escaping @MainActor () -> Void) {
        self.cancellation = cancellation
    }

    func cancel() {
        cancellation?()
        cancellation = nil
    }
}

extension View {
    func productTourTarget(
        _ id: ProductTourTargetID,
        radius: CGFloat = 0,
        ready: Bool = true,
        targets: ProductTourTargets = .shared,
        onTry: (@MainActor () -> Void)? = nil
    ) -> some View {
        background(
            ProductTourTargetProbe(id: id, radius: radius, ready: ready, onTry: onTry, targets: targets)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        )
    }
}

extension View {
    @ViewBuilder
    func productTourTarget(ifPresent id: ProductTourTargetID?, radius: CGFloat = 0) -> some View {
        if let id {
            productTourTarget(id, radius: radius)
        } else {
            self
        }
    }
}

/// A UIKit view: its frame converts to window coordinates through scroll views, sheets and
/// transforms alike.
private struct ProductTourTargetProbe: UIViewRepresentable {
    let id: ProductTourTargetID
    let radius: CGFloat
    let ready: Bool
    let onTry: (@MainActor () -> Void)?
    let targets: ProductTourTargets

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.configure(id: id, radius: radius, ready: ready, action: onTry, targets: targets)
    }

    static func dismantleUIView(_ view: ProbeView, coordinator: ()) {
        view.leave()
    }

    final class ProbeView: UIView {
        private var id: ProductTourTargetID?
        private var radius: CGFloat = 0
        private var ready = true
        private var action: (@MainActor () -> Void)?
        private weak var targets: ProductTourTargets?

        func configure(
            id: ProductTourTargetID,
            radius: CGFloat,
            ready: Bool,
            action: (@MainActor () -> Void)?,
            targets: ProductTourTargets
        ) {
            if let previous = self.id, previous != id { targets.unregister(previous, view: self) }
            self.id = id
            self.radius = radius
            self.ready = ready
            self.action = action
            self.targets = targets
            report()
        }

        func leave() {
            guard let id else { return }
            targets?.unregister(id, view: self)
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        private func report() {
            guard let id, let targets else { return }
            if window != nil {
                targets.register(id, view: self, radius: radius, ready: ready, action: action)
            } else {
                targets.unregister(id, view: self)
            }
        }
    }
}
