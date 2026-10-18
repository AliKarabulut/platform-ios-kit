import Clarity
import Combine
import Foundation

@MainActor
final class SessionReplay {
    private static let maximumPendingEvents = 32

    private let projectID: String
    private let appID: String
    private let verbose: Bool
    private var started = false
    private var screenName: String?
    private var userID: String?
    private var tags: [String: Set<String>] = [:]
    private var pendingEvents: [String] = []
    var observations: Set<AnyCancellable> = []

    init(
        projectID: String,
        appID: String,
        appVersion: String,
        buildNumber: String?,
        verbose: Bool
    ) {
        self.projectID = projectID
        self.appID = appID
        self.verbose = verbose
        tags = [
            "app_id": [appID],
            "app_version": [appVersion],
        ]
        if let buildNumber, !buildNumber.isEmpty { tags["app_build"] = [buildNumber] }
    }

    /// Must run on the main thread, as Clarity requires.
    func start() {
        guard !started else { return }
        started = true
        // A screen name or user id set before the session exists is dropped by the SDK; the
        // callback (always on the main thread) replays them.
        _ = ClaritySDK.setOnSessionStartedCallback { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        }
        _ = ClaritySDK.initialize(
            config: ClarityConfig(projectId: projectID, logLevel: verbose ? .verbose : .none)
        )
        flush()
    }

    func setScreen(_ name: String?) {
        guard let name, name != screenName else { return }
        screenName = name
        guard started else { return }
        _ = ClaritySDK.setCurrentScreenName(name)
    }

    func setUser(_ id: String?) {
        guard let id else {
            userID = nil
            return
        }
        let customID = SessionReplayIdentity.customUserID(appID: appID, userID: id)
        guard customID != userID else { return }
        userID = customID
        guard started else { return }
        _ = ClaritySDK.setCustomUserId(customID)
    }

    /// Records the closed activity vocabulary in Clarity without forwarding activity properties.
    /// Properties can contain ids or user-authored text; only the explicitly allowlisted categories
    /// below become session tags.
    func track(_ action: ActivityAction, props: ActivityProps? = nil) {
        let signal = SessionReplayActivitySignal(action: action, props: props)
        sendEvent(signal.event)
        for (key, value) in signal.tags { setTag(key, value: value) }
    }

    func trackOverlay(_ route: TrackedRoute, entering: Bool) {
        let signal = SessionReplayOverlaySignal(route: route, entering: entering)
        sendEvent(signal.event)
        for (key, value) in signal.tags { setTag(key, value: value) }
    }

    func setTag(_ key: String, value: String?) {
        guard let value, !value.isEmpty else { return }
        tags[key, default: []].insert(value)
        guard started, let values = tags[key] else { return }
        _ = ClaritySDK.setCustomTag(key: key, values: values)
    }

    private func sendEvent(_ name: String) {
        guard started, ClaritySDK.sendCustomEvent(value: name) else {
            if pendingEvents.count < Self.maximumPendingEvents { pendingEvents.append(name) }
            return
        }
    }

    private func flush() {
        guard started else { return }
        if let screenName { _ = ClaritySDK.setCurrentScreenName(screenName) }
        if let userID { _ = ClaritySDK.setCustomUserId(userID) }
        for (key, values) in tags { _ = ClaritySDK.setCustomTag(key: key, values: values) }

        let events = pendingEvents
        pendingEvents.removeAll(keepingCapacity: true)
        for event in events where !ClaritySDK.sendCustomEvent(value: event) {
            if pendingEvents.count < Self.maximumPendingEvents { pendingEvents.append(event) }
        }
    }
}
