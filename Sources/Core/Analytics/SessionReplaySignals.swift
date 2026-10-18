import CryptoKit
import Foundation

/// What `SessionReplay` sends for the closed activity vocabulary: event names and allowlisted
/// tags, never free-form activity properties.
nonisolated struct SessionReplayActivitySignal: Equatable, Sendable {
    let event: String
    let tags: [String: String]

    init(action: ActivityAction, props: ActivityProps? = nil) {
        event = action.rawValue
        switch action {
        case .onboardingIntroStart:
            tags = ["onboarding_version": "native_v2"]
        case .onboardingStep:
            tags = props?.safeString("step").map { ["onboarding_step": $0] } ?? [:]
        case .onboardingAnswer:
            guard let step = props?.safeString("step"), let value = props?.safeString("value") else {
                tags = [:]
                return
            }
            let key: String? = switch step {
            case "level": "onboarding_level"
            case "daily_goal": "onboarding_daily_goal"
            case "translation_language": "onboarding_translation_language"
            case "narration_voice": "onboarding_narration_voice"
            default: nil
            }
            tags = key.map { [$0: value] } ?? [:]
        case .onboardingCompleted:
            tags = ["onboarding_outcome": "completed"]
        case .onboardingSubmitError:
            tags = ["onboarding_outcome": "submit_error"]
        case .appTourStep:
            tags = props?.safeString("step").map { ["app_tour_step": $0] } ?? [:]
        case .appTourResumePromptShown:
            var resumeTags = ["app_tour_resume": "shown"]
            if let step = props?.safeString("step") { resumeTags["app_tour_step"] = step }
            tags = resumeTags
        case .appTourResumeAccepted:
            var resumeTags = ["app_tour_resume": "accepted"]
            if let step = props?.safeString("step") { resumeTags["app_tour_step"] = step }
            tags = resumeTags
        case .appTourResumeDeclined:
            var resumeTags = ["app_tour_resume": "declined"]
            if let step = props?.safeString("step") { resumeTags["app_tour_step"] = step }
            tags = resumeTags
        case .appTourCompleted:
            tags = ["app_tour_outcome": "completed"]
        case .appTourSkipped:
            tags = ["app_tour_outcome": "skipped"]
        case .translationRequest:
            tags = ["value_moment": "translation"]
        case .ttsPlay:
            tags = ["value_moment": "narration"]
        case .readingComplete:
            tags = ["activation": "reading_completed"]
        case .quotaExceeded:
            var quotaTags = ["paywall_trigger": "quota_exhausted"]
            if let kind = props?.safeString("kind") { quotaTags["quota_kind"] = kind }
            tags = quotaTags
        case .paywallCtaTap:
            tags = props?.safeString("source").map { ["paywall_source": $0] } ?? [:]
        case .purchaseSuccess:
            var purchaseTags = ["monetization_outcome": "purchased"]
            if let source = props?.safeString("paywall_source") { purchaseTags["paywall_source"] = source }
            tags = purchaseTags
        default:
            tags = [:]
        }
    }
}

nonisolated struct SessionReplayOverlaySignal: Equatable, Sendable {
    let event: String
    let tags: [String: String]

    init(route: TrackedRoute, entering: Bool) {
        event = "overlay.\(entering ? "enter" : "leave").\(route.screen.rawValue)"
        if route.screen == .paywall,
           let source = route.context?.detail,
           source.isSafeSessionReplayTagValue
        {
            tags = ["paywall_source": source]
        } else {
            tags = [:]
        }
    }
}

nonisolated enum SessionReplayIdentity {
    static func customUserID(appID: String, userID: String) -> String {
        SHA256.hash(data: Data("\(appID):\(userID)".utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

private nonisolated extension Dictionary where Key == String, Value == ActivityPropValue {
    func safeString(_ key: String) -> String? {
        guard case let .string(value)? = self[key],
              value.isSafeSessionReplayTagValue
        else {
            return nil
        }
        return value
    }
}

private nonisolated extension String {
    var isSafeSessionReplayTagValue: Bool {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        return !isEmpty && count <= 64 && unicodeScalars.allSatisfy(allowed.contains)
    }
}
