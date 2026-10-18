import Foundation

nonisolated enum SignInSheetSource: String, Equatable, Sendable, CaseIterable {
    case onboarding
    case purchase
    case appOpen = "app_open"
    case profile
    case onboardingLink = "onboarding_link"

    var isAutomatic: Bool {
        switch self {
        case .onboarding, .purchase, .appOpen: true
        case .profile, .onboardingLink: false
        }
    }

    var copyKeys: (title: String, body: String) {
        self == .purchase
            ? ("signInSheet.purchaseTitle", "signInSheet.purchaseBody")
            : ("signInSheet.title", "signInSheet.body")
    }
}

nonisolated struct SignInSheetLedger: Codable, Equatable, Sendable {
    var shown = 0
    var lastShownAt: String?
    var onboardingShown = false
}

nonisolated enum SignInSheetRules {
    static let maximumAutomaticShowings = 11
    static let dailyShowings = 7
    static let laterIntervalDays = 3
    static let ledgerKey = "\(AppKitHost.storagePrefix).signin-sheet.v1"
    static let appOpenDelay: Duration = .milliseconds(1500)
    static let worthKeepingDictionaryEntries = 5

    struct Context: Sendable {
        var isGuest: Bool
        var readingInProgress = false
        var otherSheetOpen = false
        var now: Date
        var worthKeeping = false
    }

    static func hasSomethingWorthKeeping(dictionaryEntries: Int, completedReadings: Int) -> Bool {
        dictionaryEntries >= worthKeepingDictionaryEntries || completedReadings >= 1
    }

    static func shouldShow(
        _ source: SignInSheetSource,
        ledger: SignInSheetLedger,
        context: Context
    ) -> Bool {
        guard context.isGuest else { return false }
        guard source.isAutomatic else { return true }
        if context.otherSheetOpen || ledger.shown >= maximumAutomaticShowings { return false }
        switch source {
        case .onboarding:
            return !ledger.onboardingShown
        case .purchase:
            return true
        case .appOpen:
            if context.readingInProgress || !context.worthKeeping { return false }
            guard let lastShownAt = ledger.lastShownAt else { return true }
            guard let last = parseDate(lastShownAt) else { return true }
            return daysBetween(last, context.now) >= appOpenIntervalDays(afterShowings: ledger.shown)
        case .profile, .onboardingLink:
            return false
        }
    }

    static func recordShowing(
        _ ledger: SignInSheetLedger,
        source: SignInSheetSource,
        now: Date,
        afterOnboardingPaywall: Bool = false
    ) -> SignInSheetLedger {
        guard source.isAutomatic else { return ledger }
        return SignInSheetLedger(
            shown: ledger.shown + 1,
            lastShownAt: formatDate(now),
            onboardingShown: ledger.onboardingShown || source == .onboarding || afterOnboardingPaywall
        )
    }

    static func sourceAfterPaywall(paywallSource: String, purchased: Bool) -> SignInSheetSource? {
        if purchased { return .purchase }
        return paywallSource == "onboarding" ? .onboarding : nil
    }

    static func sourceAfterStoreGrant(wasPlus: Bool, isPlus: Bool) -> SignInSheetSource? {
        !wasPlus && isPlus ? .purchase : nil
    }

    static func parseLedger(_ data: Data?) -> SignInSheetLedger {
        guard let data, let ledger = try? JSONDecoder().decode(SignInSheetLedger.self, from: data) else {
            return SignInSheetLedger()
        }
        return SignInSheetLedger(
            shown: max(0, ledger.shown),
            lastShownAt: ledger.lastShownAt,
            onboardingShown: ledger.onboardingShown
        )
    }

    static func appOpenIntervalDays(afterShowings shown: Int) -> Int {
        shown < dailyShowings ? 1 : laterIntervalDays
    }

    private static func daysBetween(_ start: Date, _ end: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)
        ).day ?? 0
    }

    private static func parseDate(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    private static func formatDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
