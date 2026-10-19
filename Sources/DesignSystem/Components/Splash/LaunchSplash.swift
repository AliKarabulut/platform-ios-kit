import Darwin
import QuartzCore
import SwiftUI
import UIKit

/// The stages of an animated launch splash. The splash shows the launch frame until the display
/// runs steadily, plays its intro once, and leaves at the later of "intro done" and "the app is
/// ready", holding (looping) in between when the startup work is slower than the intro.
@MainActor
final class LaunchSplashModel: ObservableObject {
    enum Stage: Equatable {
        /// The static launch frame, while the first frames of a cold start may still hitch.
        case launchFrame
        /// The intro plays.
        case intro
        /// The intro is done and the app is not ready yet: the splash loops gracefully.
        case holding
        /// The splash fades out over the first screen.
        case exiting
        /// The splash is gone.
        case finished

        /// The splash still hides the first screen.
        var covers: Bool { self == .launchFrame || self == .intro || self == .holding }
    }

    @Published private(set) var stage: Stage
    private(set) var isReady = false

    /// `skip`: no splash at all (a UI-test launch). A skipped splash is finished from the start.
    init(skip: Bool) {
        stage = skip ? .finished : .launchFrame
    }

    /// The startup work is done. Never undone: a later return to a loading state is the app's own.
    func markReady() {
        guard !isReady else { return }
        isReady = true
        if stage == .holding { stage = .exiting }
    }

    /// The display runs steadily: the intro may start.
    func begin() {
        guard stage == .launchFrame else { return }
        stage = .intro
    }

    func introFinished() {
        guard stage == .intro else { return }
        stage = isReady ? .exiting : .holding
    }

    func exitFinished() {
        guard stage == .exiting else { return }
        stage = .finished
    }
}

/// Waits until the main thread draws frames on time — a cold start's first frames often hitch
/// while the app sets itself up, and an animation started then would skip its first beats.
@MainActor
final class FrameSteadinessWaiter: NSObject {
    private let requiredFrames: Int
    private var link: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var steadyFrames = 0
    private var continuation: CheckedContinuation<Void, Never>?

    init(requiredFrames: Int = 4) {
        self.requiredFrames = requiredFrames
    }

    /// Returns after `requiredFrames` consecutive on-time frames, or after `maxWait` at the latest.
    func wait(maxWait: TimeInterval) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            self.continuation = continuation
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(maxWait * 1_000_000_000))
                self?.finish()
            }
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        let frame = max(link.targetTimestamp - link.timestamp, 1.0 / 120)
        if lastTimestamp > 0, link.timestamp - lastTimestamp <= frame * 1.5 {
            steadyFrames += 1
        } else {
            steadyFrames = 0
        }
        lastTimestamp = link.timestamp
        if steadyFrames >= requiredFrames { finish() }
    }

    private func finish() {
        link?.invalidate()
        link = nil
        continuation?.resume()
        continuation = nil
    }
}

/// What a splash view draws from: the stage, when its intro started and how fast it plays.
struct LaunchSplashContext: Equatable {
    var stage: LaunchSplashModel.Stage
    /// When the intro began (`nil` while the launch frame is held). A splash computes every frame
    /// from `elapsed(at:)`, so a dropped frame never stretches the choreography.
    var startedAt: Date?
    /// 1 normally; above 1 on the fast path, when startup already took long.
    var speed: Double

    /// Intro seconds at `date`, in the splash's own (speed-adjusted) time.
    func elapsed(at date: Date) -> Double {
        guard let startedAt else { return 0 }
        return max(0, date.timeIntervalSince(startedAt)) * speed
    }
}

/// How long ago the process started (the kernel's start time of this process).
enum LaunchClock {
    static var processAge: TimeInterval {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return 0 }
        let start = info.kp_proc.p_un.__p_starttime
        let started = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        return max(0, Date().timeIntervalSince1970 - started)
    }
}

/// Hosts an app's first screen under an animated splash that starts from the static launch
/// screen's exact frame (`UILaunchScreen`).
///
/// - The splash view receives a `LaunchSplashContext`: it draws the launch frame in
///   `.launchFrame`, plays its intro from `.intro`, loops in `.holding`. Under Reduce Motion the
///   host skips the intro, holds the launch frame until ready and fades it out.
/// - Before the intro the host waits (at most `readyWait`) for the app to be ready and then for
///   steady frames, so the first screen's heavy first render happens under the still launch frame
///   instead of freezing the intro halfway.
/// - Fast path: when the process is already older than `slowStartThreshold` as the intro begins,
///   the intro plays at `fastSpeed`, so a slow start is not made longer by a full intro.
/// - The splash is drawn in the system appearance read at launch, the one the launch screen used,
///   so an in-app Light / Dark override never flashes; the handover cross-fades into the app's
///   choice.
/// - The content is laid out from the start (its startup work runs under the splash) and is hidden
///   from VoiceOver until the splash leaves.
struct LaunchSplashHost<Content: View, Splash: View>: View {
    private let isReady: Bool
    private let introDuration: TimeInterval
    private let exitDuration: TimeInterval
    private let slowStartThreshold: TimeInterval
    private let fastSpeed: Double
    private let readyWait: TimeInterval
    private let content: Content
    private let splash: (LaunchSplashContext) -> Splash

    @StateObject private var model: LaunchSplashModel
    @State private var launchColorScheme: ColorScheme?
    @State private var startedAt: Date?
    @State private var speed: Double = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var appColorScheme

    /// - Parameters:
    ///   - isReady: the app's startup work is done (session restored, first screen decided).
    ///   - skip: show no splash (UI tests).
    ///   - introDuration: how long the splash's intro plays (at speed 1) before it may leave.
    ///   - exitDuration: the handover cross-fade.
    init(
        isReady: Bool,
        skip: Bool,
        introDuration: TimeInterval,
        exitDuration: TimeInterval = 0.35,
        slowStartThreshold: TimeInterval = 1.5,
        fastSpeed: Double = 1.4,
        readyWait: TimeInterval = 0.8,
        @ViewBuilder content: () -> Content,
        @ViewBuilder splash: @escaping (LaunchSplashContext) -> Splash
    ) {
        self.isReady = isReady
        self.introDuration = introDuration
        self.exitDuration = exitDuration
        self.slowStartThreshold = slowStartThreshold
        self.fastSpeed = fastSpeed
        self.readyWait = readyWait
        self.content = content()
        self.splash = splash
        _model = StateObject(wrappedValue: LaunchSplashModel(skip: skip))
        _launchColorScheme = State(initialValue: Self.systemColorScheme)
    }

    var body: some View {
        ZStack {
            content
                .scaleEffect(contentScale)
                .accessibilityHidden(model.stage.covers)
                // The first screen is laid out (and its onAppear runs) under the splash; entrances
                // read this and wait until the splash starts to leave.
                .environment(\.launchSplashCovers, model.stage.covers)
            if model.stage != .finished {
                splash(LaunchSplashContext(stage: model.stage, startedAt: startedAt, speed: speed))
                    .environment(\.colorScheme, launchColorScheme ?? appColorScheme)
                    .opacity(model.stage == .exiting ? 0 : 1)
                    .scaleEffect(model.stage == .exiting && !reduceMotion ? 1.06 : 1)
                    .allowsHitTesting(model.stage != .exiting)
                    .accessibilityHidden(true)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: exitDuration), value: model.stage)
        .task {
            guard model.stage == .launchFrame else { return }
            if isReady { model.markReady() }
            if reduceMotion {
                model.begin()
                model.introFinished()
                return
            }
            // Let the first screen's startup work (and its first, heaviest render) happen under the
            // still launch frame rather than in the middle of the intro, for up to `readyWait`.
            let waitStart = Date()
            while !model.isReady, Date().timeIntervalSince(waitStart) < readyWait {
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
            await FrameSteadinessWaiter().wait(maxWait: 0.6)
            let playSpeed = LaunchClock.processAge > slowStartThreshold ? fastSpeed : 1
            speed = playSpeed
            startedAt = Date()
            model.begin()
            try? await Task.sleep(nanoseconds: UInt64(introDuration / playSpeed * 1_000_000_000))
            model.introFinished()
        }
        .onChange(of: isReady) { ready in
            if ready { model.markReady() }
        }
        .onChange(of: model.stage) { stage in
            guard stage == .exiting else { return }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(exitDuration * 1_000_000_000))
                model.exitFinished()
            }
        }
    }

    private var contentScale: CGFloat {
        guard !reduceMotion else { return 1 }
        return model.stage.covers ? 0.98 : 1
    }

    /// The system's appearance, not the app's override: the window scene's traits are not changed
    /// by `preferredColorScheme`, which overrides the window. Read once, at launch.
    private static var systemColorScheme: ColorScheme? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        switch scene?.traitCollection.userInterfaceStyle {
        case .dark: return .dark
        case .light: return .light
        default: return nil
        }
    }
}

private struct LaunchSplashCoversKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True while the launch splash still covers the app (launch frame, intro, holding). A
    /// one-time entrance must wait for it to turn false, or it plays unseen under the splash.
    var launchSplashCovers: Bool {
        get { self[LaunchSplashCoversKey.self] }
        set { self[LaunchSplashCoversKey.self] = newValue }
    }
}
