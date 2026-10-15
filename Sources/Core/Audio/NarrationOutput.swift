import AVFAudio
import Foundation
import UIKit

nonisolated enum NarrationPlaybackResult: Equatable, Sendable {
    case finished
    case stopped
    case error
}

@MainActor
protocol DeviceVoiceSpeaking: AnyObject {
    func speak(_ text: String, language: String, completion: @escaping @MainActor (Bool) -> Void)
    func stop()
}

@MainActor
final class NarrationOutput {
    static let shared = NarrationOutput()

    private struct Current {
        let owner: ObjectIdentifier
        let id: Int
        let settle: @MainActor (NarrationPlaybackResult) -> Void
    }

    private let playerBuilder: any NarrationAudioPlayerBuilding
    private let audioSession: any NarrationAudioSessionManaging
    private let deviceVoice: any DeviceVoiceSpeaking
    private var player: (any NarrationAudioPlaying)?
    private let streamBuilder: @MainActor () -> any NarrationStreamPlaying
    private var stream: (any NarrationStreamPlaying)?
    private var current: Current?
    private var nextID = 0
    private var backgroundObserver: NSObjectProtocol?

    init(
        playerBuilder: any NarrationAudioPlayerBuilding = SystemNarrationAudioPlayerBuilder(),
        audioSession: any NarrationAudioSessionManaging = SystemNarrationAudioSession(),
        deviceVoice: any DeviceVoiceSpeaking = SystemDeviceVoice(),
        streamBuilder: @escaping @MainActor () -> any NarrationStreamPlaying = { SystemNarrationStreamPlayer() },
        stopsInBackground: Bool = true
    ) {
        self.playerBuilder = playerBuilder
        self.streamBuilder = streamBuilder
        self.audioSession = audioSession
        self.deviceVoice = deviceVoice
        guard stopsInBackground else { return }
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopAll() }
        }
    }

    func isPlaying(owner: AnyObject) -> Bool {
        current?.owner == ObjectIdentifier(owner)
    }

    func stopAll() {
        player?.stop()
        player = nil
        stream?.stop()
        stream = nil
        deviceVoice.stop()
        settleCurrent(.stopped)
    }

    func stop(owner: AnyObject) {
        if isPlaying(owner: owner) { stopAll() }
    }

    func playFile(owner: AnyObject, fileURL: URL) async -> NarrationPlaybackResult {
        stopAll()
        return await withCheckedContinuation { continuation in
            let id = begin(owner: owner) { continuation.resume(returning: $0) }
            do {
                try audioSession.activate()
                let player = try playerBuilder.makePlayer(contentsOf: fileURL)
                player.didFinish = { [weak self] in self?.finish(id, .finished) }
                self.player = player
                if !player.play() {
                    finish(id, .error)
                } else {
                    #if DEBUG
                    DemoCapture.noteNarration("play", file: fileURL)
                    #endif
                }
            } catch {
                finish(id, .error)
            }
        }
    }

    func playStream(
        owner: AnyObject,
        url: URL,
        rate: Double = 1,
        fromMS: Int = 0,
        toMS: Int? = nil,
        onPosition: @escaping @MainActor (Int) -> Void = { _ in },
        onStarted: @escaping @MainActor () -> Void = {}
    ) async -> NarrationPlaybackResult {
        stopAll()
        return await withCheckedContinuation { continuation in
            let id = begin(owner: owner) { continuation.resume(returning: $0) }
            // Best effort: audio still plays without an explicit session.
            try? audioSession.activate()
            let stream = streamBuilder()
            self.stream = stream
            stream.start(
                url: url,
                rate: rate,
                fromMS: fromMS,
                toMS: toMS,
                onPosition: { [weak self] ms in
                    guard self?.current?.id == id else { return }
                    onPosition(ms)
                },
                onStarted: { [weak self] in
                    guard self?.current?.id == id else { return }
                    #if DEBUG
                    DemoCapture.noteNarration("play", file: url)
                    #endif
                    onStarted()
                },
                completion: { [weak self] result in self?.finish(id, result) }
            )
        }
    }

    func seek(owner: AnyObject, toMS ms: Int) {
        guard isPlaying(owner: owner) else { return }
        stream?.seek(toMS: ms)
    }

    func setRate(owner: AnyObject, _ rate: Double) {
        guard isPlaying(owner: owner) else { return }
        stream?.setRate(rate)
    }

    func pause(owner: AnyObject) {
        guard isPlaying(owner: owner) else { return }
        stream?.pause()
    }

    func resume(owner: AnyObject) {
        guard isPlaying(owner: owner) else { return }
        stream?.resume()
    }

    func speakWithDeviceVoice(owner: AnyObject, text: String, language: String) async -> NarrationPlaybackResult {
        #if DEBUG
        // Store videos use the catalogue voice only, never the device voice.
        if DemoCapture.isActive { return .error }
        #endif
        stopAll()
        return await withCheckedContinuation { continuation in
            let id = begin(owner: owner) { continuation.resume(returning: $0) }
            try? audioSession.activate()
            deviceVoice.speak(text, language: language) { [weak self] finished in
                self?.finish(id, finished ? .finished : .stopped)
            }
        }
    }

    private func begin(owner: AnyObject, settle: @escaping @MainActor (NarrationPlaybackResult) -> Void) -> Int {
        nextID += 1
        current = Current(owner: ObjectIdentifier(owner), id: nextID, settle: settle)
        return nextID
    }

    private func finish(_ id: Int, _ result: NarrationPlaybackResult) {
        guard current?.id == id else { return }
        player?.stop()
        player = nil
        stream?.stop()
        stream = nil
        settleCurrent(result)
    }

    private func settleCurrent(_ result: NarrationPlaybackResult) {
        guard let active = current else { return }
        current = nil
        #if DEBUG
        DemoCapture.noteNarration("stop")
        #endif
        audioSession.deactivate()
        active.settle(result)
    }
}

@MainActor
final class SystemDeviceVoice: NSObject, DeviceVoiceSpeaking, AVSpeechSynthesizerDelegate {
    static let rate: Float = 0.95

    private let synthesizer = AVSpeechSynthesizer()
    private var completions: [ObjectIdentifier: @MainActor (Bool) -> Void] = [:]

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, language: String, completion: @escaping @MainActor (Bool) -> Void) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        utterance.rate = Self.rate * AVSpeechUtteranceDefaultSpeechRate
        completions[ObjectIdentifier(utterance)] = completion
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.complete(id, finished: true) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.complete(id, finished: false) }
    }

    private func complete(_ id: ObjectIdentifier, finished: Bool) {
        completions.removeValue(forKey: id)?(finished)
    }
}
