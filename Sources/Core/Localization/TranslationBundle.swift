import Foundation

nonisolated indirect enum TranslationValue: Codable, Equatable, Sendable {
    case string(String)
    case object([String: TranslationValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            self = .string(value)
        } else {
            self = .object(try container.decode([String: TranslationValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value):
            try container.encode(value)
        case let .object(value):
            try container.encode(value)
        }
    }
}

nonisolated struct TranslationBundle: Codable, Equatable, Sendable {
    let requestedLocale: String
    let servedLocale: String
    let etag: String
    let translations: [String: TranslationValue]
    let storedAt: Date

    func string(for key: String) -> String? {
        var current: TranslationValue = .object(translations)
        for component in key.split(separator: ".").map(String.init) {
            guard case let .object(object) = current, let next = object[component] else {
                return nil
            }
            current = next
        }
        guard case let .string(value) = current, !value.isEmpty else { return nil }
        return value
    }
}

nonisolated enum InterfaceLanguage {
    static func normalized(_ identifier: String) -> String {
        let candidate = identifier.replacingOccurrences(of: "_", with: "-")
        return candidate
            .split(separator: "-", maxSplits: 1)
            .first
            .map(String.init)?
            .lowercased() ?? "en"
    }
}
