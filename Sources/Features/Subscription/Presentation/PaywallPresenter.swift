import Foundation

/// The one way an app opens its paywall: `PaywallPresenter.present(source:)` from anywhere. When
/// another bottom sheet is up, the paywall asks it to close and opens once it has gone (or after
/// `waitTimeout`); a request while the paywall is open is ignored, one while it is closing is
/// queued. The app's host view draws the sheet while `phase == .open`.
@MainActor
final class PaywallPresenter: ObservableObject {
    static let shared = PaywallPresenter()

    enum Phase: Equatable, Sendable {
        case closed
        case waiting
        case open
        case closing
    }

    enum OpenResult: Equatable, Sendable {
        case opened
        case queued
        case ignored
    }

    struct Dismissal: Equatable, Sendable {
        let source: PaywallSource
        let purchased: Bool
    }

    static let sheetID = "paywall"

    @Published private(set) var phase: Phase = .closed
    @Published private(set) var source: PaywallSource?

    /// Whether the reader already has Plus (set by the app). A paywall the app would open on its
    /// own is never shown then; one the reader asked for (profile, a link) shows their plan.
    var isPlus: @MainActor () -> Bool = { false }
    /// An automatic paywall was skipped for a Plus reader: whatever asked for it (a 402, a spent
    /// quota) means the app's entitlement is behind the store, so the app refreshes it.
    var onSkippedForPlus: @MainActor (PaywallSource) -> Void = { _ in }

    private let coordinator: BottomSheetCoordinator
    private let waitTimeout: Duration
    private let settleDelay: Duration
    private var pending: PaywallSource?
    private var purchased = false
    private var handOff: (@MainActor () -> Void)?
    private var waitTask: Task<Void, Never>?
    private var waitRequest: BottomSheetPresentationRequest?
    private var dismissListeners: [UUID: @MainActor (Dismissal) -> Void] = [:]

    init(
        coordinator: BottomSheetCoordinator = .shared,
        waitTimeout: Duration = .milliseconds(1200),
        settleDelay: Duration = .milliseconds(260)
    ) {
        self.coordinator = coordinator
        self.waitTimeout = waitTimeout
        self.settleDelay = settleDelay
    }

    @discardableResult
    static func present(source: PaywallSource) -> OpenResult {
        shared.present(source: source)
    }

    @discardableResult
    func present(source: PaywallSource) -> OpenResult {
        // Keep the historical wire value, but never interrupt onboarding with a paywall.
        guard source != .onboarding else { return .ignored }
        if !source.isUserInitiated, isPlus() {
            onSkippedForPlus(source)
            return .ignored
        }
        // Store preview recordings never show the paywall.
        if DemoCapture.isActive { return .ignored }
        switch phase {
        case .open, .waiting:
            return .ignored
        case .closing:
            pending = source
            return .queued
        case .closed:
            return start(source)
        }
    }

    /// Keep the returned token; releasing it unsubscribes.
    func onAfterDismiss(_ listener: @escaping @MainActor (Dismissal) -> Void) -> PaywallDismissSubscription {
        let id = UUID()
        dismissListeners[id] = listener
        return PaywallDismissSubscription { [weak self] in self?.dismissListeners[id] = nil }
    }

    func completePurchase() {
        if phase == .open { purchased = true }
        close()
    }

    func closeHandingOff(then action: @escaping @MainActor () -> Void) {
        guard phase == .open else {
            action()
            return
        }
        handOff = action
        close()
    }

    func close() {
        pending = nil
        switch phase {
        case .waiting:
            stopWaiting()
            set(.closed, source: nil)
        case .open:
            set(.closing, source: source)
        case .closed, .closing:
            break
        }
    }

    func didDismiss() {
        guard phase == .open || phase == .closing else { return }
        let closed = source
        let wasPurchase = purchased
        purchased = false
        let handOff = self.handOff
        self.handOff = nil
        set(.closed, source: nil)
        if let handOff {
            pending = nil
            handOff()
            return
        }
        if let next = pending {
            pending = nil
            start(next)
            return
        }
        guard let closed else { return }
        let dismissal = Dismissal(source: closed, purchased: wasPurchase)
        for listener in dismissListeners.values { listener(dismissal) }
    }

    func reset() {
        pending = nil
        purchased = false
        handOff = nil
        stopWaiting()
        switch phase {
        case .open: set(.closing, source: source)
        case .waiting: set(.closed, source: nil)
        case .closed, .closing: break
        }
    }

    @discardableResult
    private func start(_ request: PaywallSource) -> OpenResult {
        if coordinator.openIDs(excluding: Self.sheetID).isEmpty {
            set(.open, source: request)
            return .opened
        }
        set(.waiting, source: request)
        let settleDelay = self.settleDelay
        waitRequest = coordinator.requestPresentation(id: Self.sheetID) { [weak self] in
            self?.waitTask?.cancel()
            self?.waitTask = Task { [weak self] in
                try? await Task.sleep(for: settleDelay)
                guard !Task.isCancelled else { return }
                self?.show(request)
            }
        }
        let timeout = waitTimeout
        waitTask = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            self?.show(request)
        }
        return .queued
    }

    private func show(_ request: PaywallSource) {
        guard phase == .waiting, source == request else { return }
        stopWaiting()
        set(.open, source: request)
    }

    private func stopWaiting() {
        waitRequest?.cancel()
        waitRequest = nil
        waitTask?.cancel()
        waitTask = nil
    }

    private func set(_ phase: Phase, source: PaywallSource?) {
        if self.source != source { self.source = source }
        if self.phase != phase { self.phase = phase }
    }
}

@MainActor
final class PaywallDismissSubscription {
    private var cancellation: (@MainActor () -> Void)?

    init(cancellation: @escaping @MainActor () -> Void) {
        self.cancellation = cancellation
    }

    func cancel() {
        cancellation?()
        cancellation = nil
    }

    isolated deinit { cancel() }
}

extension PaywallSource {
    /// The reader opened it themselves; every other source is a gate the app hit for them.
    var isUserInitiated: Bool {
        switch self {
        case .profile, .deepLink: true
        default: false
        }
    }
}
