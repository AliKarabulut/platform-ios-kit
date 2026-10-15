import Foundation

nonisolated struct OnboardingVoiceSample: Decodable, Equatable, Sendable {
    let text: String
    let audioURL: URL
    let durationSeconds: Double
    let cached: Bool
    let voice: NarrationVoice
    let rate: Double
    let language: String

    private enum CodingKeys: String, CodingKey {
        case text
        case audioURL = "audioUrl"
        case durationSeconds
        case cached
        case voice
        case rate
        case language
    }
}

nonisolated enum OnboardingVoiceSampleFailure: Error, Equatable, Sendable {
    case timedOut
}

nonisolated protocol OnboardingVoiceSampleClientProtocol: Sendable {
    func sample(for voice: NarrationVoice) async throws -> OnboardingVoiceSample
}

nonisolated final class OnboardingVoiceSampleClient: OnboardingVoiceSampleClientProtocol, Sendable {
    typealias Sleep = @Sendable (_ milliseconds: Int) async throws -> Void

    private static let defaultRetryMilliseconds = 1_000
    private static let minimumRetryMilliseconds = 250
    private static let maximumRetryMilliseconds = 5_000

    private let apiClient: APIClient
    private let maximumWaitMilliseconds: Int
    private let sleep: Sleep

    init(
        apiClient: APIClient,
        maximumWaitMilliseconds: Int = 15_000,
        sleep: @escaping Sleep = { milliseconds in
            try await Task.sleep(for: .milliseconds(milliseconds))
        }
    ) {
        self.apiClient = apiClient
        self.maximumWaitMilliseconds = maximumWaitMilliseconds
        self.sleep = sleep
    }

    func sample(for voice: NarrationVoice) async throws -> OnboardingVoiceSample {
        var scheduledWaitMilliseconds = 0

        while true {
            try Task.checkCancellation()
            let result: VoiceSampleResult = try await apiClient.send(
                APIRequest(
                    endpoint: APIEndpoint(.post, path: "/narration/onboarding-voice-samples"),
                    body: VoiceSampleRequest(voice: voice)
                )
            )

            switch result {
            case let .ready(sample):
                return sample
            case let .processing(retryAfterMilliseconds):
                let requestedDelay = retryAfterMilliseconds == 0
                    ? Self.defaultRetryMilliseconds
                    : retryAfterMilliseconds
                let delay = min(
                    Self.maximumRetryMilliseconds,
                    max(Self.minimumRetryMilliseconds, requestedDelay)
                )
                guard scheduledWaitMilliseconds + delay <= maximumWaitMilliseconds else {
                    throw OnboardingVoiceSampleFailure.timedOut
                }
                scheduledWaitMilliseconds += delay
                try await sleep(delay)
            }
        }
    }
}

private nonisolated struct VoiceSampleRequest: Encodable, Sendable {
    let voice: NarrationVoice
}

private nonisolated enum VoiceSampleResult: Decodable, Sendable {
    case ready(OnboardingVoiceSample)
    case processing(retryAfterMilliseconds: Int)

    private enum CodingKeys: String, CodingKey {
        case status
        case retryAfterMilliseconds = "retryAfterMs"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if try container.decodeIfPresent(String.self, forKey: .status) == "processing" {
            self = .processing(
                retryAfterMilliseconds: try container.decode(Int.self, forKey: .retryAfterMilliseconds)
            )
        } else {
            self = .ready(try OnboardingVoiceSample(from: decoder))
        }
    }
}
