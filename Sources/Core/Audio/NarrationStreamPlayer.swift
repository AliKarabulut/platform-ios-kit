import AVFoundation
import Foundation

@MainActor
protocol NarrationStreamPlaying: AnyObject {
    func start(
        url: URL,
        rate: Double,
        fromMS: Int,
        toMS: Int?,
        onPosition: @escaping @MainActor (Int) -> Void,
        onStarted: @escaping @MainActor () -> Void,
        completion: @escaping @MainActor (NarrationPlaybackResult) -> Void
    )
    func seek(toMS: Int)
    func setRate(_ rate: Double)
    func pause()
    func resume()
    func stop()
}

@MainActor
final class SystemNarrationStreamPlayer: NarrationStreamPlaying {
    static let loadTimeout: Duration = .seconds(10)
    static let tick = CMTime(value: 50, timescale: 1_000)

    private let player = AVPlayer()
    private var generation = 0
    private var rate: Float = 1
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var notificationObservers: [NSObjectProtocol] = []
    private var timeout: Task<Void, Never>?
    private var completion: (@MainActor (NarrationPlaybackResult) -> Void)?
    private var loaded = false
    private var started = false
    private var heard = false

    init() {
        #if DEBUG
        // Store-video captures: the editor lays the sound in afterwards, the Mac stays quiet.
        player.isMuted = DemoCapture.isActive
        #endif
    }

    func start(
        url: URL,
        rate: Double,
        fromMS: Int,
        toMS: Int?,
        onPosition: @escaping @MainActor (Int) -> Void,
        onStarted: @escaping @MainActor () -> Void,
        completion: @escaping @MainActor (NarrationPlaybackResult) -> Void
    ) {
        tearDown()
        generation += 1
        let generation = generation
        self.completion = completion
        self.rate = Float(rate)

        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .spectral
        player.replaceCurrentItem(with: item)
        player.defaultRate = self.rate

        loaded = false
        started = fromMS <= 0
        heard = false

        timeout = Task { [weak self] in
            try? await Task.sleep(for: Self.loadTimeout)
            guard let self, !Task.isCancelled, self.generation == generation, !self.loaded else { return }
            self.settle(.error)
        }

        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            let status = item.status
            Task { @MainActor [weak self] in
                guard let self, self.generation == generation else { return }
                switch status {
                case .readyToPlay:
                    guard !self.loaded else { return }
                    self.loaded = true
                    self.timeout?.cancel()
                    guard !self.started else { return }
                    let target = CMTime(value: CMTimeValue(fromMS), timescale: 1_000)
                    self.player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] done in
                        Task { @MainActor [weak self] in
                            guard let self, self.generation == generation else { return }
                            guard done else { return self.settle(.error) }
                            self.started = true
                            self.player.play()
                        }
                    }
                case .failed:
                    self.settle(.error)
                default:
                    break
                }
            }
        }

        timeObserver = player.addPeriodicTimeObserver(forInterval: Self.tick, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.generation == generation, self.started,
                      self.player.timeControlStatus == .playing
                else { return }
                let positionMS = Int((time.seconds * 1_000).rounded())
                if !self.heard {
                    self.heard = true
                    onStarted()
                }
                onPosition(positionMS)
                if let toMS, positionMS >= toMS {
                    self.player.pause()
                    self.settle(.finished)
                }
            }
        }

        let center = NotificationCenter.default
        notificationObservers = [
            center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.generation == generation else { return }
                    self.settle(.finished)
                }
            },
            center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.generation == generation else { return }
                    self.settle(.error)
                }
            },
        ]

        if started { player.play() }
    }

    func seek(toMS: Int) {
        let target = CMTime(value: CMTimeValue(max(0, toMS)), timescale: 1_000)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setRate(_ rate: Double) {
        self.rate = Float(rate)
        player.defaultRate = self.rate
        if player.rate != 0 { player.rate = self.rate }
    }

    func pause() { player.pause() }

    func resume() { player.play() }

    func stop() {
        completion = nil
        tearDown()
    }

    private func settle(_ result: NarrationPlaybackResult) {
        guard let completion else { return }
        self.completion = nil
        tearDown()
        completion(result)
    }

    private func tearDown() {
        generation += 1
        timeout?.cancel()
        timeout = nil
        statusObservation?.invalidate()
        statusObservation = nil
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        notificationObservers.forEach(NotificationCenter.default.removeObserver)
        notificationObservers = []
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}
