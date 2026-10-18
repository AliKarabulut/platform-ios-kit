import Foundation

nonisolated struct StorePackageQuote: Equatable, Sendable {
    let packageID: String
    let packageTypePlan: SubscriptionPlanID?
    let productID: String
    let price: String
    let pricePerMonth: Decimal?
    let pricePerMonthText: String?
    let trialDays: Int
}

nonisolated enum StorePlanCatalog {
    static let offeringID = "default"
    static let entitlementID = "plus"
    static let packageIDs: [SubscriptionPlanID: String] = [
        .yearly: "plus_yearly",
        .monthly: "plus_monthly",
        .weekly: "plus_weekly",
    ]

    /// The backend webhook maps this RevenueCat app user id back to the user and the app.
    static func appUserID(userID: String, appID: String) -> String {
        "\(userID):\(appID)"
    }

    static func planID(for quote: StorePackageQuote) -> SubscriptionPlanID? {
        packageIDs.first { $0.value == quote.packageID }?.key ?? quote.packageTypePlan
    }

    static func plans(from quotes: [StorePackageQuote]) -> [SubscriptionPlan] {
        var byPlan: [SubscriptionPlanID: StorePackageQuote] = [:]
        for quote in quotes {
            guard let plan = planID(for: quote), byPlan[plan] == nil else { continue }
            byPlan[plan] = quote
        }
        let monthlyPerMonth = byPlan[.monthly]?.pricePerMonth
        return SubscriptionPlanID.allCases.compactMap { plan in
            guard let quote = byPlan[plan] else { return nil }
            var savings: Int?
            if plan != .monthly, let monthlyPerMonth, monthlyPerMonth > 0,
               let perMonth = quote.pricePerMonth, perMonth < monthlyPerMonth
            {
                let ratio = NSDecimalNumber(decimal: 1 - perMonth / monthlyPerMonth).doubleValue
                let percent = Int((ratio * 100).rounded())
                savings = percent > 0 ? percent : nil
            }
            return SubscriptionPlan(
                id: plan,
                productID: quote.productID,
                price: quote.price,
                monthlyEquivalent: plan == .monthly ? nil : quote.pricePerMonthText,
                savingsPercent: savings,
                trialDays: quote.trialDays
            )
        }
    }

    /// The store gives an introductory offer once per subscription group, so a reader who already
    /// had a trial is charged right away; only a product the store reports ineligible loses it.
    static func quotes(
        _ quotes: [StorePackageQuote],
        withoutTrialFor ineligibleProductIDs: Set<String>
    ) -> [StorePackageQuote] {
        quotes.map { quote in
            guard quote.trialDays > 0, ineligibleProductIDs.contains(quote.productID) else { return quote }
            return StorePackageQuote(
                packageID: quote.packageID,
                packageTypePlan: quote.packageTypePlan,
                productID: quote.productID,
                price: quote.price,
                pricePerMonth: quote.pricePerMonth,
                pricePerMonthText: quote.pricePerMonthText,
                trialDays: 0
            )
        }
    }

    nonisolated enum PeriodUnit: Sendable {
        case day, week, month, year
    }

    static func trialDays(
        introductoryPrice: Decimal?,
        unit: PeriodUnit?,
        value: Int,
        numberOfPeriods: Int
    ) -> Int {
        guard introductoryPrice == 0, let unit else { return 0 }
        let units = value * numberOfPeriods
        switch unit {
        case .day: return units
        case .week: return units * 7
        case .month: return units * 30
        case .year: return units * 365
        }
    }
}
