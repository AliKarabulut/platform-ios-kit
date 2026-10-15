import StoreKit
import UIKit

nonisolated enum SubscriptionEntrySource: String, Sendable {
    case profile
    case privacy
    case paywall
    case accountStanding = "account_standing"
}

nonisolated enum OfferCodeRedeemOutcome: Equatable, Sendable {
    case unavailable
    case opened
    case failed
}

@MainActor
protocol OfferCodeRedeeming {
    var isAvailable: Bool { get }
    func presentSheet() async throws
    /// The offer-code sheet's own result says nothing about a redemption; the only signal is the
    /// redeemed transaction on `Transaction.updates`. RevenueCat observes the same transaction and
    /// its webhook grants Plus on the backend.
    func plusUpdates() -> AsyncStream<Bool>
}

@MainActor
final class OfferCodeRedemptionWatch {
    static let defaultTimeout: Duration = .seconds(10 * 60)

    private var task: Task<Void, Never>?
    private var generation = 0

    var isWatching: Bool { task != nil }

    func start(
        updates: AsyncStream<Bool>,
        timeout: Duration = OfferCodeRedemptionWatch.defaultTimeout,
        onPlus: @escaping @MainActor () async -> Void
    ) {
        cancel()
        generation += 1
        let current = generation
        task = Task { [weak self] in
            let granted = await Self.firstPlus(in: updates, timeout: timeout)
            guard let self, self.generation == current, !Task.isCancelled else { return }
            self.task = nil
            // Outside the watch's task, so a new tap does not cut the backend sync short.
            if granted { Task { await onPlus() } }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    nonisolated private static func firstPlus(
        in updates: AsyncStream<Bool>,
        timeout: Duration
    ) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await hasPlus in updates where hasPlus { return true }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            let result = await group.next() ?? false
            group.cancelAll()
            return result
        }
    }
}

@MainActor
final class OfferCodeRedemption {
    private let redeemer: any OfferCodeRedeeming
    private let watch = OfferCodeRedemptionWatch()
    private let timeout: Duration

    init(
        redeemer: any OfferCodeRedeeming = StoreKitOfferCodeRedeemer(),
        timeout: Duration = OfferCodeRedemptionWatch.defaultTimeout
    ) {
        self.redeemer = redeemer
        self.timeout = timeout
    }

    var isWatching: Bool { watch.isWatching }

    /// A subscriber who already has Plus is not watched: any of their subscription's transaction
    /// updates would read as a redemption.
    func redeem(
        alreadyPlus: Bool,
        onRedeemed: @escaping @MainActor () async -> Void
    ) async -> OfferCodeRedeemOutcome {
        guard redeemer.isAvailable else { return .unavailable }
        if !alreadyPlus {
            watch.start(updates: redeemer.plusUpdates(), timeout: timeout, onPlus: onRedeemed)
        }
        do {
            try await redeemer.presentSheet()
            return .opened
        } catch {
            watch.cancel()
            return .failed
        }
    }
}

@MainActor
struct StoreKitOfferCodeRedeemer: OfferCodeRedeeming {
    enum PresentationError: Error {
        case noActiveScene
    }

    var isAvailable: Bool { StoreKit.AppStore.canMakePayments }

    func presentSheet() async throws {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            throw PresentationError.noActiveScene
        }
        try await StoreKit.AppStore.presentOfferCodeRedeemSheet(in: scene)
    }

    func plusUpdates() -> AsyncStream<Bool> {
        AsyncStream { continuation in
            let task = Task.detached {
                for await result in Transaction.updates {
                    guard case let .verified(transaction) = result else { continue }
                    let active = transaction.revocationDate == nil
                        && (transaction.expirationDate.map { $0 > Date() } ?? true)
                    continuation.yield(transaction.productType == .autoRenewable && active)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
