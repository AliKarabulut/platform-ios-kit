// Type-check stand-in for Sources/Core/Analytics/SessionReplay.swift, which imports Clarity.
// Keep the signatures equal to the real file.
import Combine
import Foundation

@MainActor
final class SessionReplay {
    var observations: Set<AnyCancellable> = []

    init(projectID: String, appID: String, appVersion: String, buildNumber: String?, verbose: Bool) {}

    func start() {}
    func setScreen(_ name: String?) {}
    func setUser(_ id: String?) {}
    func track(_ action: ActivityAction, props: ActivityProps? = nil) {}
    func trackOverlay(_ route: TrackedRoute, entering: Bool) {}
    func setTag(_ key: String, value: String?) {}
}
