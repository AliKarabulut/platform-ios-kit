import Foundation

@MainActor
struct SelectionSpeaker {
    enum Outcome: Equatable {
        case ai(NarrationPlaybackResult)
        case device(NarrationPlaybackResult, reason: NarrationFallbackReason)
        case none
    }

    var synthesize: (_ text: String, _ language: String) async throws -> NarrationClip
    var resolveAudio: (URL) async throws -> URL
    var playFile: (_ owner: AnyObject, _ fileURL: URL) async -> NarrationPlaybackResult
    var playableURL: (URL) async -> URL = { $0 }
    var playRange: (_ owner: AnyObject, _ url: URL, _ fromMS: Int, _ toMS: Int, _ onStarted: @escaping @MainActor () -> Void) async -> NarrationPlaybackResult = { _, _, _, _, _ in .error }
    var speakWithDevice: (_ owner: AnyObject, _ text: String, _ language: String) async -> NarrationPlaybackResult
    var onQuotas: (NarrationClip.Quotas) -> Void = { _ in }
    var onQuotaExceeded: () -> Void = {}
    var onVoice: (_ voice: String, _ reason: NarrationFallbackReason?) -> Void = { _, _ in }

    func speak(
        owner: AnyObject,
        text: String,
        language: String,
        onAudible: @escaping @MainActor () -> Void = {}
    ) async -> Outcome {
        let trimmed = NarrationText.trim(text, language: language)
        guard !trimmed.isEmpty else { return .none }

        let clip: NarrationClip
        do {
            clip = try await synthesize(trimmed, language)
        } catch {
            if Self.isCancellation(error) { return .none }
            let reason = NarrationFallbackReason(error: error)
            if reason == .quota { onQuotaExceeded() }
            return await device(owner, trimmed, language, reason, onAudible)
        }
        if Task.isCancelled { return .none }
        if let quotas = clip.quotas { onQuotas(quotas) }

        if let range = clip.range {
            let url = await playableURL(clip.audioURL)
            if Task.isCancelled { return .none }
            onVoice("ai", nil)
            let result = await playRange(owner, url, range.fromMS, range.toMS, onAudible)
            if result == .error { return await device(owner, trimmed, language, .playback, onAudible) }
            return .ai(result)
        }

        let fileURL: URL
        do {
            fileURL = try await resolveAudio(clip.audioURL)
        } catch {
            if Task.isCancelled || Self.isCancellation(error) { return .none }
            return await device(owner, trimmed, language, .download, onAudible)
        }
        if Task.isCancelled { return .none }

        onVoice("ai", nil)
        onAudible()
        let result = await playFile(owner, fileURL)
        if result == .error { return await device(owner, trimmed, language, .playback, onAudible) }
        return .ai(result)
    }

    private func device(
        _ owner: AnyObject,
        _ text: String,
        _ language: String,
        _ reason: NarrationFallbackReason,
        _ onAudible: @MainActor () -> Void
    ) async -> Outcome {
        onVoice("device", reason)
        onAudible()
        return .device(await speakWithDevice(owner, text, language), reason: reason)
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }
}
