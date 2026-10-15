import Foundation

@MainActor
final class UpsellCadence {
    static let shared = UpsellCadence()

    private static let storagePrefix = "\(AppKitHost.storagePrefix).upsell-cadence.v1."
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    nonisolated static func isUpsellStep(_ hit: Int) -> Bool {
        guard hit >= 1 else { return false }
        var position = 1
        var gap = 2
        var previousGap = 1
        while position < hit {
            position += gap
            (previousGap, gap) = (gap, previousGap + gap)
        }
        return position == hit
    }

    func bump(_ id: String, now: Date = Date()) -> Bool {
        let day = Self.utcDay(now)
        let key = Self.storagePrefix + id
        let stored = defaults.dictionary(forKey: key)
        let count = stored?["day"] as? String == day ? (stored?["count"] as? Int ?? 0) : 0
        let hit = count + 1
        defaults.set(["day": day, "count": hit], forKey: key)
        return Self.isUpsellStep(hit)
    }

    private static func utcDay(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
