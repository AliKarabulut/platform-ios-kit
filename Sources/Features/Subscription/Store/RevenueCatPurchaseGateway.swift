import Foundation
import RevenueCat

actor RevenueCatPurchaseGateway: SubscriptionPurchaseGateway {
    nonisolated let isConfigured = true

    private let apiKey: String
    private let appID: String
    private let verbose: Bool
    private var configured = false
    private var packages: [String: Package] = [:]

    private static let storeSubscriptionsURL = URL(string: "https://apps.apple.com/account/subscriptions")

    init(apiKey: String, appID: String, verbose: Bool) {
        self.apiKey = apiKey
        self.appID = appID
        self.verbose = verbose
    }

    /// Configure with the known user on the first call so no anonymous id gets aliased a moment
    /// later; on sign-out log out, or the next account inherits the customer.
    func syncIdentity(userID: String?) async {
        let wanted = userID.map { StorePlanCatalog.appUserID(userID: $0, appID: appID) }
        guard configured else {
            await configure(appUserID: wanted)
            return
        }
        do {
            if let wanted {
                if Purchases.shared.appUserID != wanted { _ = try await Purchases.shared.logIn(wanted) }
            } else if !Purchases.shared.isAnonymous {
                _ = try await Purchases.shared.logOut()
            }
        } catch {
            // The next session change or purchase tries again; nothing to show the reader.
        }
    }

    /// Relies on the RevenueCat project's restore behavior staying "Transfer to new App User ID".
    func restoreAfterMerge() async {
        await ensureConfigured()
        _ = try? await Purchases.shared.restorePurchases()
    }

    func plans() async throws -> [SubscriptionPlan] {
        await ensureConfigured()
        let offerings = try await Purchases.shared.offerings()
        guard let offering = offerings.all[StorePlanCatalog.offeringID] ?? offerings.current else {
            packages = [:]
            return []
        }
        var byProduct: [String: Package] = [:]
        var quotes: [StorePackageQuote] = []
        for package in offering.availablePackages {
            byProduct[package.storeProduct.productIdentifier] = package
            quotes.append(Self.quote(package))
        }
        packages = byProduct
        let ineligible = await ineligibleForTrial(quotes)
        return StorePlanCatalog.plans(from: StorePlanCatalog.quotes(quotes, withoutTrialFor: ineligible))
    }

    func purchase(plan: SubscriptionPlan) async -> SubscriptionPurchaseOutcome {
        await ensureConfigured()
        if packages[plan.productID] == nil { _ = try? await plans() }
        guard let package = packages[plan.productID] else { return .failed }
        do {
            let result = try await Purchases.shared.purchase(package: package)
            if result.userCancelled { return .cancelled }
            // A crossgrade to another term or a downgrade of an active plan is accepted by the
            // App Store but starts at the next renewal: the entitlement still names the old plan.
            if let active = result.customerInfo.entitlements.active[StorePlanCatalog.entitlementID],
               active.productIdentifier != plan.productID {
                return .changeScheduled(effectiveAt: active.expirationDate)
            }
            return .purchased
        } catch {
            switch Self.errorCode(error) {
            case .purchaseCancelledError: return .cancelled
            case .productAlreadyPurchasedError: return .alreadyOwned
            default: return .failed
            }
        }
    }

    func storeEntitlement() async -> StoreEntitlement? {
        await ensureConfigured()
        guard let info = try? await Purchases.shared.customerInfo(),
              let active = info.entitlements.active[StorePlanCatalog.entitlementID]
        else { return nil }
        return StoreEntitlement(
            productID: active.productIdentifier,
            expiresAt: active.expirationDate,
            willRenew: active.willRenew,
            isTrial: active.periodType == .trial
        )
    }

    func restore() async -> SubscriptionRestoreOutcome {
        await ensureConfigured()
        do {
            let info = try await Purchases.shared.restorePurchases()
            return info.entitlements.active[StorePlanCatalog.entitlementID] == nil ? .none : .restored
        } catch {
            return .failed
        }
    }

    func presentOfferCode() async -> Bool {
        await ensureConfigured()
        await MainActor.run { Purchases.shared.presentCodeRedemptionSheet() }
        return true
    }

    func managementTarget(isPlus: Bool) async -> SubscriptionManagementTarget {
        if isPlus { return .customerCenter }
        return Self.storeSubscriptionsURL.map(SubscriptionManagementTarget.store) ?? .unavailable
    }

    // MARK: - Private

    private func ensureConfigured() async {
        guard !configured else { return }
        await configure(appUserID: nil)
    }

    private func configure(appUserID: String?) async {
        guard !configured else { return }
        configured = true
        let apiKey = apiKey
        let verbose = verbose
        await MainActor.run {
            if verbose { Purchases.logLevel = .debug }
            Purchases.configure(
                with: Configuration.Builder(withAPIKey: apiKey)
                    .with(appUserID: appUserID)
                    .build()
            )
        }
    }

    /// An unknown answer (no receipt, no network) keeps the offer the product advertises.
    private func ineligibleForTrial(_ quotes: [StorePackageQuote]) async -> Set<String> {
        let trialProducts = quotes.filter { $0.trialDays > 0 }.map(\.productID)
        guard !trialProducts.isEmpty else { return [] }
        let eligibility = await Purchases.shared.checkTrialOrIntroDiscountEligibility(productIdentifiers: trialProducts)
        return Set(eligibility.filter { $0.value.status == .ineligible }.keys)
    }

    private static func errorCode(_ error: Error) -> ErrorCode? {
        if let code = error as? ErrorCode { return code }
        let nsError = error as NSError
        guard nsError.domain == ErrorCode.errorDomain else { return nil }
        return ErrorCode(rawValue: nsError.code)
    }

    private static func quote(_ package: Package) -> StorePackageQuote {
        let product = package.storeProduct
        let intro = product.introductoryDiscount
        return StorePackageQuote(
            packageID: package.identifier,
            packageTypePlan: planID(package.packageType),
            productID: product.productIdentifier,
            price: product.localizedPriceString,
            pricePerMonth: product.pricePerMonth?.decimalValue,
            pricePerMonthText: product.localizedPricePerMonth,
            trialDays: StorePlanCatalog.trialDays(
                introductoryPrice: intro.map { $0.paymentMode == .freeTrial ? 0 : $0.price },
                unit: intro.map { periodUnit($0.subscriptionPeriod.unit) },
                value: intro?.subscriptionPeriod.value ?? 0,
                numberOfPeriods: intro?.numberOfPeriods ?? 0
            )
        )
    }

    private static func planID(_ type: PackageType) -> SubscriptionPlanID? {
        switch type {
        case .annual: .yearly
        case .monthly: .monthly
        case .weekly: .weekly
        default: nil
        }
    }

    private static func periodUnit(_ unit: SubscriptionPeriod.Unit) -> StorePlanCatalog.PeriodUnit {
        switch unit {
        case .day: .day
        case .week: .week
        case .month: .month
        case .year: .year
        @unknown default: .day
        }
    }
}
