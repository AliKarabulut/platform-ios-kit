import Foundation

nonisolated struct NarrationClip: Decodable, Equatable, Sendable {
    nonisolated struct Quotas: Decodable, Equatable, Sendable {
        let narration: SubscriptionQuota
    }

    let audioURL: URL
    let durationSeconds: Double?
    let cached: Bool?
    let voice: String?
    let rate: Double?
    let language: String?
    let quotas: Quotas?
    /// When these are set, `audioURL` is the text's full audio, not a clip of the selection.
    let startMS: Int?
    let endMS: Int?

    var range: (fromMS: Int, toMS: Int)? {
        guard let startMS, let endMS else { return nil }
        return (startMS, endMS)
    }

    // The API decoder turns `audio_url` into `audioUrl`, not `audioURL`.
    private enum CodingKeys: String, CodingKey {
        case audioURL = "audioUrl"
        case startMS = "startMs"
        case endMS = "endMs"
        case durationSeconds, cached, voice, rate, language, quotas
    }

    init(
        audioURL: URL,
        durationSeconds: Double? = nil,
        cached: Bool? = nil,
        voice: String? = nil,
        rate: Double? = nil,
        language: String? = nil,
        quotas: Quotas? = nil,
        startMS: Int? = nil,
        endMS: Int? = nil
    ) {
        self.audioURL = audioURL
        self.durationSeconds = durationSeconds
        self.cached = cached
        self.voice = voice
        self.rate = rate
        self.language = language
        self.quotas = quotas
        self.startMS = startMS
        self.endMS = endMS
    }
}

nonisolated struct NarrationWaitTimeoutError: Error, Equatable, Sendable {}

/// A 202 means another request is making the same clip and is never charged, so the app asks
/// again (a fresh `Idempotency-Key` each time) after `retry_after_ms`, for at most ``maxWait``.
nonisolated struct NarrationSynthesisService: Sendable {
    static let maxWait: Duration = .seconds(15)

    let apiClient: APIClient
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    func synthesize(
        text: String,
        language: String,
        readingID: String? = nil,
        page: Int? = nil
    ) async throws -> NarrationClip {
        struct Body: Encodable, Sendable {
            let text: String
            let language: String
            let readingID: String?
            let page: Int?
        }
        let body = Body(
            text: text,
            language: language,
            readingID: readingID,
            page: readingID == nil ? nil : page
        )
        let clock = ContinuousClock()
        let startedAt = clock.now
        while true {
            let answer: Answer = try await apiClient.send(try APIRequest(
                endpoint: APIEndpoint(.post, path: "/narration/synthesize"),
                body: body
            ))
            switch answer {
            case let .clip(clip):
                return clip
            case let .processing(retryAfterMS):
                let delay = Duration.milliseconds(max(250, min(retryAfterMS ?? 1_000, 5_000)))
                if startedAt.duration(to: clock.now) + delay > Self.maxWait {
                    throw NarrationWaitTimeoutError()
                }
                try await sleep(delay)
            }
        }
    }

    private enum Answer: Decodable, Sendable {
        case clip(NarrationClip)
        case processing(retryAfterMS: Int?)

        private enum Keys: String, CodingKey { case status, retryAfterMs }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Keys.self)
            if try container.decodeIfPresent(String.self, forKey: .status) == "processing" {
                self = .processing(retryAfterMS: try container.decodeIfPresent(Int.self, forKey: .retryAfterMs))
            } else {
                self = .clip(try NarrationClip(from: decoder))
            }
        }
    }
}

nonisolated enum NarrationFallbackReason: String, Equatable, Sendable {
    case quota
    case fairUse = "fair_use"
    case rateLimited = "rate_limited"
    case unavailable
    case unsupported
    case network
    case timeout
    case error
    case download
    case playback

    init(error: Error) {
        switch error {
        case is NarrationWaitTimeoutError:
            self = .timeout
        case let error as BackendAPIError:
            self = Self(status: error.statusCode, code: error.code)
        case let APIClientError.invalidResponse(statusCode?):
            self = Self(status: statusCode, code: nil)
        case APIClientError.invalidResponse(nil), APIClientError.transport:
            self = .network
        default:
            self = .error
        }
    }

    private init(status: Int, code: String?) {
        if code == "QUOTA_EXCEEDED" || status == 402 { self = .quota }
        else if code == "NARRATION_DAILY_LIMIT" { self = .fairUse }
        else if status == 429 { self = .rateLimited }
        else if status == 422 { self = .unsupported }
        else if status == 404 || status >= 500 { self = .unavailable }
        else { self = .error }
    }
}
