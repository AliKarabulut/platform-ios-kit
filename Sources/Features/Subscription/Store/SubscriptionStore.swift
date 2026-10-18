import Foundation

@MainActor
final class SubscriptionStore: ObservableObject {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case failed
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var details: SubscriptionDetails?
    @Published private(set) var offer: SubscriptionOffer?
    @Published private(set) var isRefreshing = false
    @Published private(set) var plans: [SubscriptionPlan] = []
    @Published private(set) var plansPhase: Phase = .idle
    @Published private(set) var isPerformingPurchase = false
    @Published private(set) var actionMessage: ActionMessage?
    /// The store's own answer, which knows about a purchase before the backend's webhook does.
    @Published private(set) var storeEntitlement: StoreEntitlement?

    enum ActionMessage: Equatable {
        case purchased, restored, alreadyOwned, nothingToRestore, failed, unavailable
        /// A change of the active plan the store starts at `Date` (the current period's end).
        case changeScheduled(Date?)
    }

    private let client: any SubscriptionClientProtocol
    private let purchaseGateway: any SubscriptionPurchaseGateway
    private var requestTask: Task<Void, Never>?
    /// A forced refresh arrived while a request was running, so its answer may predate a change
    /// (a deck just deleted); the running task fetches once more before it finishes.
    private var refreshQueued = false

    init(
        client: any SubscriptionClientProtocol,
        purchaseGateway: any SubscriptionPurchaseGateway = UnavailableSubscriptionPurchaseGateway()
    ) {
        self.client = client
        self.purchaseGateway = purchaseGateway
    }

    deinit { requestTask?.cancel() }

    /// Plus by the backend's word, or by the store's while the backend has not heard of it yet
    /// (its RevenueCat webhook can lag a purchase by a minute).
    var isPlus: Bool {
        if details?.entitlement.isPlus == true { return true }
        guard let storeEntitlement else { return false }
        return storeEntitlement.expiresAt.map { $0 > Date() } ?? true
    }
    var purchasesAvailable: Bool { purchaseGateway.isConfigured && !plans.isEmpty }
    var canSell: Bool { purchaseGateway.isConfigured }

    func load() async { await request(forceRefresh: false) }

    func refresh() async { await request(forceRefresh: true) }

    func cancel() { requestTask?.cancel() }

    func loadPlans() async {
        guard purchaseGateway.isConfigured, plansPhase != .loading else { return }
        if plans.isEmpty { plansPhase = .loading }
        do {
            plans = try await purchaseGateway.plans()
            plansPhase = .loaded
        } catch is CancellationError {
            if plans.isEmpty { plansPhase = .idle }
        } catch {
            activity(.paywallPlansError, ["had_plans": .bool(!plans.isEmpty)])
            plansPhase = plans.isEmpty ? .failed : .loaded
        }
    }

    func clearActionMessage() { actionMessage = nil }

    var activity: ActivityReporter = .disabled
    /// The plan the reader picked on the open paywall, for its close event; nil while on the default.
    var paywallSelection: SubscriptionPlanID?

    func purchase(_ plan: SubscriptionPlan, source: PaywallSource? = nil) async -> Bool {
        guard !isPerformingPurchase else { return false }
        isPerformingPurchase = true
        actionMessage = nil
        defer { isPerformingPurchase = false }
        // The backend refuses a package id here; it wants the store product identifier.
        var product: ActivityProps = [
            "package": .string(plan.productID),
            "plan": .string(plan.id.rawValue),
            "trial_days": .int(plan.trialDays),
        ]
        if let source { product["paywall_source"] = .string(source.rawValue) }
        activity(.purchaseStart, product)
        let outcome = await purchaseGateway.purchase(plan: plan)
        switch outcome {
        case .purchased: activity(.purchaseSuccess, product)
        case .changeScheduled:
            var props = product
            props["scheduled"] = .bool(true)
            activity(.purchaseSuccess, props)
        case .cancelled: activity(.purchaseCancel, product)
        case .alreadyOwned, .failed, .unavailable:
            var props = product
            props["reason"] = .string(outcome.activityReason)
            activity(.purchaseError, props)
        }
        switch outcome {
        case .purchased, .changeScheduled:
            if case let .changeScheduled(effectiveAt) = outcome {
                actionMessage = .changeScheduled(effectiveAt)
            } else {
                actionMessage = .purchased
            }
            // Plus from the store at once, so no gate opens a paywall while the webhook is late.
            storeEntitlement = await currentStoreEntitlement()
            if !(await synchronizeBackend(expectPlus: true)) {
                activity(.purchaseSyncTimeout, ["package": .string(plan.productID)])
            }
            return true
        case .alreadyOwned:
            actionMessage = .alreadyOwned
        case .cancelled:
            break
        case .failed:
            actionMessage = .failed
        case .unavailable:
            actionMessage = .unavailable
        }
        return false
    }

    func restore() async {
        guard !isPerformingPurchase else { return }
        isPerformingPurchase = true
        actionMessage = nil
        defer { isPerformingPurchase = false }
        activity(.purchaseRestoreStart)
        switch await purchaseGateway.restore() {
        case .restored:
            activity(.purchaseRestoreSuccess)
            actionMessage = .restored
            await synchronizeBackend(expectPlus: true)
        case .none:
            activity(.purchaseRestoreEmpty)
            actionMessage = .nothingToRestore
        case .failed:
            activity(.purchaseRestoreError, ["reason": .string("failed")])
            actionMessage = .failed
        case .unavailable:
            activity(.purchaseRestoreError, ["reason": .string("unavailable")])
            actionMessage = .unavailable
        }
    }

    func redeemOfferCode() async -> Bool {
        guard purchaseGateway.isConfigured else {
            actionMessage = .unavailable
            return false
        }
        return await purchaseGateway.presentOfferCode()
    }

    func managementTarget() async -> SubscriptionManagementTarget {
        await purchaseGateway.managementTarget(isPlus: isPlus)
    }

    /// False only when the deadline passed without the backend reaching `expectPlus`.
    @discardableResult
    func synchronizeBackend(expectPlus: Bool, timeout: Duration = .seconds(20)) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        repeat {
            do {
                let status = try await client.status(forceRefresh: true)
                if status.entitlement.isPlus == expectPlus {
                    await refresh()
                    return true
                }
            } catch is CancellationError {
                return true
            } catch {
                // A webhook can still be in flight; retry until the bounded deadline.
            }
            do { try await clock.sleep(for: .seconds(1)) }
            catch { return true }
        } while clock.now < deadline
        await refresh()
        return false
    }

    private func request(forceRefresh: Bool) async {
        if let running = requestTask {
            if forceRefresh { refreshQueued = true }
            await running.value
            return
        }
        if details == nil { phase = .loading }
        isRefreshing = true

        let task = Task { [weak self] in
            guard let self else { return }
            var force = forceRefresh
            repeat {
                refreshQueued = false
                await fetch(forceRefresh: force)
                force = true
            } while refreshQueued && !Task.isCancelled
            requestTask = nil
            isRefreshing = false
        }
        requestTask = task
        await task.value
    }

    private func currentStoreEntitlement() async -> StoreEntitlement? {
        guard purchaseGateway.isConfigured else { return nil }
        return await purchaseGateway.storeEntitlement()
    }

    private func fetch(forceRefresh: Bool) async {
        do {
            async let details = client.details(forceRefresh: forceRefresh)
            async let offer = client.offer(forceRefresh: forceRefresh)
            async let store = currentStoreEntitlement()
            let values = try await (details, offer)
            let entitlement = await store
            try Task.checkCancellation()
            self.details = values.0
            self.offer = values.1
            storeEntitlement = entitlement
            phase = .loaded
        } catch is CancellationError {
            if details == nil { phase = .idle }
        } catch {
            if details == nil { phase = .failed }
        }
    }
}

private nonisolated extension SubscriptionPurchaseOutcome {
    var activityReason: String {
        switch self {
        case .purchased: "purchased"
        case .changeScheduled: "change_scheduled"
        case .alreadyOwned: "already_owned"
        case .cancelled: "cancelled"
        case .failed: "failed"
        case .unavailable: "unavailable"
        }
    }
}
