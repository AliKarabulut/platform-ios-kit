import Clarity
import Combine
import Foundation

@MainActor
final class SessionReplay {
    private let projectID: String
    private let verbose: Bool
    private var started = false
    private var screenName: String?
    private var userID: String?
    var observation: AnyCancellable?

    init(projectID: String, verbose: Bool) {
        self.projectID = projectID
        self.verbose = verbose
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
        guard let id, id != userID else { return }
        userID = id
        guard started else { return }
        _ = ClaritySDK.setCustomUserId(id)
    }

    private func flush() {
        guard started else { return }
        if let screenName { _ = ClaritySDK.setCurrentScreenName(screenName) }
        if let userID { _ = ClaritySDK.setCustomUserId(userID) }
    }
}
