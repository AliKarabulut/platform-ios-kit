import Foundation

struct SelectionNarrationDependencies {
    var synthesize: (_ text: String, _ language: String, _ readingID: String?, _ page: Int?) async throws -> NarrationClip
    var resolveAudio: (URL) async throws -> URL
    var playableURL: (URL) async -> URL = { $0 }
    var output: NarrationOutput = .shared
    var onQuotas: @MainActor (NarrationClip.Quotas) -> Void = { _ in }
    var onQuotaExceeded: @MainActor () -> Void = {}
    var activity: ActivityReporter = .disabled
}

nonisolated enum SelectionNarrationSource: String, Sendable {
    case onboardingIntro = "onboarding_intro"
    case readerSheet = "reader_sheet"
    case readerToolbar = "reader_toolbar"
    case dictTerm = "dict_term"
    case dictExample = "dict_example"
    case dictRelated = "dict_related"
}

@MainActor
final class SelectionNarration: ObservableObject {
    @Published private(set) var playingKey: String?
    @Published private(set) var loadingKey: String?

    private let dependencies: SelectionNarrationDependencies?
    private var task: Task<Void, Never>?
    private var generation = 0

    init(dependencies: SelectionNarrationDependencies?) {
        self.dependencies = dependencies
    }

    deinit { task?.cancel() }

    func toggle(
        key: String,
        text: String,
        language: String,
        readingID: String? = nil,
        page: Int? = nil,
        source: SelectionNarrationSource? = nil,
        onFinished: (@MainActor () -> Void)? = nil
    ) {
        if playingKey == key {
            stop()
            return
        }
        guard let dependencies else { return }
        stop()
        generation += 1
        let generation = generation
        playingKey = key
        loadingKey = key
        let speaker = SelectionSpeaker(
            synthesize: { try await dependencies.synthesize($0, $1, readingID, page) },
            resolveAudio: dependencies.resolveAudio,
            playFile: { await dependencies.output.playFile(owner: $0, fileURL: $1) },
            playableURL: dependencies.playableURL,
            playRange: { owner, url, fromMS, toMS, onStarted in
                await dependencies.output.playStream(owner: owner, url: url, fromMS: fromMS, toMS: toMS, onStarted: onStarted)
            },
            speakWithDevice: { await dependencies.output.speakWithDeviceVoice(owner: $0, text: $1, language: $2) },
            onQuotas: dependencies.onQuotas,
            onQuotaExceeded: dependencies.onQuotaExceeded,
            onVoice: { voice, reason in
                var payload: ActivityProps = ["voice": .string(voice)]
                if let reason { payload["fallback"] = .string(reason.rawValue) }
                if let source { payload["source"] = .string(source.rawValue) }
                dependencies.activity(.ttsPlay, payload)
            }
        )
        task = Task { [weak self] in
            let outcome = await speaker.speak(owner: self ?? NSObject(), text: text, language: language) {
                guard let self, self.generation == generation else { return }
                self.loadingKey = nil
            }
            guard let self, self.generation == generation else { return }
            self.playingKey = nil
            self.loadingKey = nil
            self.task = nil
            switch outcome {
            case .ai(.finished), .device(.finished, _): onFinished?()
            default: break
            }
        }
    }

    func stop() {
        generation += 1
        task?.cancel()
        task = nil
        playingKey = nil
        loadingKey = nil
        dependencies?.output.stop(owner: self)
    }
}
