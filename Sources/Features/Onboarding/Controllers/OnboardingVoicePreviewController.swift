import Foundation
import UIKit

nonisolated protocol NarrationAudioResolving: Sendable {
    func resolve(_ remoteURL: URL) async throws -> URL
    func playableURL(for remoteURL: URL) async -> URL
    func prefetch(_ remoteURL: URL) async
}

nonisolated extension NarrationAudioResolving {
    func playableURL(for remoteURL: URL) async -> URL { remoteURL }
    func prefetch(_ remoteURL: URL) async {}
}

extension NarrationAudioCache: NarrationAudioResolving {}

@MainActor
final class OnboardingVoicePreviewController: ObservableObject {
    enum VoiceState: Equatable, Sendable {
        case idle
        case loading
        case playing
        case failed
    }

    typealias FailureFeedback = @MainActor () -> Void

    @Published private(set) var activeVoice: NarrationVoice?
    @Published private(set) var state: VoiceState = .idle

    private let sampleClient: any OnboardingVoiceSampleClientProtocol
    private let audioResolver: any NarrationAudioResolving
    private let playerBuilder: any NarrationAudioPlayerBuilding
    private let audioSession: any NarrationAudioSessionManaging
    private let failureFeedback: FailureFeedback

    private var loadTask: Task<Void, Never>?
    private var player: (any NarrationAudioPlaying)?
    private var operationID = UUID()

    init(
        sampleClient: any OnboardingVoiceSampleClientProtocol,
        audioResolver: any NarrationAudioResolving,
        playerBuilder: any NarrationAudioPlayerBuilding = SystemNarrationAudioPlayerBuilder(),
        audioSession: any NarrationAudioSessionManaging = SystemNarrationAudioSession(),
        failureFeedback: @escaping FailureFeedback = {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    ) {
        self.sampleClient = sampleClient
        self.audioResolver = audioResolver
        self.playerBuilder = playerBuilder
        self.audioSession = audioSession
        self.failureFeedback = failureFeedback
    }

    isolated deinit {
        loadTask?.cancel()
        player?.stop()
    }

    func state(for voice: NarrationVoice) -> VoiceState {
        activeVoice == voice ? state : .idle
    }

    func toggle(_ voice: NarrationVoice) {
        if activeVoice == voice, state == .loading || state == .playing {
            stop()
            return
        }

        stopCurrentPlayback(deactivateSession: true)
        let currentOperationID = UUID()
        operationID = currentOperationID
        activeVoice = voice
        state = .loading

        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let sample = try await sampleClient.sample(for: voice)
                let localURL = try await audioResolver.resolve(sample.audioURL)
                try Task.checkCancellation()
                guard operationID == currentOperationID else { return }

                try audioSession.activate()
                let player = try playerBuilder.makePlayer(contentsOf: localURL)
                player.didFinish = { [weak self, weak player] in
                    guard let self, let player, self.player === player else { return }
                    self.finishPlayback()
                }
                guard player.play() else {
                    throw OnboardingVoicePreviewFailure.playbackDidNotStart
                }
                self.player = player
                state = .playing
            } catch is CancellationError {
                // Switching voices and leaving the screen are normal cancellation paths.
            } catch {
                guard operationID == currentOperationID else { return }
                stopCurrentPlayback(deactivateSession: true)
                activeVoice = voice
                state = .failed
                failureFeedback()
            }
        }
    }

    func stop() {
        operationID = UUID()
        stopCurrentPlayback(deactivateSession: true)
        activeVoice = nil
        state = .idle
    }

    private func finishPlayback() {
        player = nil
        audioSession.deactivate()
        activeVoice = nil
        state = .idle
    }

    private func stopCurrentPlayback(deactivateSession: Bool) {
        loadTask?.cancel()
        loadTask = nil
        player?.didFinish = nil
        player?.stop()
        player = nil
        if deactivateSession {
            audioSession.deactivate()
        }
    }
}

private nonisolated enum OnboardingVoicePreviewFailure: Error {
    case playbackDidNotStart
}
