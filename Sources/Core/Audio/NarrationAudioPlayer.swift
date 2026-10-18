import AVFAudio
import Foundation

@MainActor
protocol NarrationAudioPlaying: AnyObject {
    var didFinish: (@MainActor () -> Void)? { get set }

    func play() -> Bool
    func stop()
}

@MainActor
protocol NarrationAudioPlayerBuilding {
    func makePlayer(contentsOf fileURL: URL) throws -> any NarrationAudioPlaying
}

@MainActor
protocol NarrationAudioSessionManaging {
    func activate() throws
    func deactivate()
}

@MainActor
struct SystemNarrationAudioPlayerBuilder: NarrationAudioPlayerBuilding {
    func makePlayer(contentsOf fileURL: URL) throws -> any NarrationAudioPlaying {
        try SystemNarrationAudioPlayer(contentsOf: fileURL)
    }
}

/// Every session change goes through one serial queue. Deactivating is slow and nothing waits on
/// it, so it runs there instead of on the main thread; activating waits for any deactivation still
/// queued, so a narration that starts right after another ended is never silenced by it.
@MainActor
struct SystemNarrationAudioSession: NarrationAudioSessionManaging {
    nonisolated private static let queue = DispatchQueue(label: "\(AppKitHost.logSubsystem).narration-audio-session", qos: .userInitiated)

    func activate() throws {
        try Self.queue.sync {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        }
    }

    func deactivate() {
        Self.queue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }
}

@MainActor
private final class SystemNarrationAudioPlayer: NSObject, NarrationAudioPlaying, AVAudioPlayerDelegate {
    var didFinish: (@MainActor () -> Void)?

    private let player: AVAudioPlayer

    init(contentsOf fileURL: URL) throws {
        player = try AVAudioPlayer(contentsOf: fileURL)
        super.init()
        player.delegate = self
        #if DEBUG
        // Store-video captures: the editor lays the sound in afterwards, the Mac stays quiet.
        if DemoCapture.isActive { player.volume = 0 }
        #endif
        player.prepareToPlay()
    }

    func play() -> Bool {
        player.play()
    }

    func stop() {
        player.stop()
        player.currentTime = 0
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.didFinish?()
        }
    }
}
