import Foundation

nonisolated enum APIJSON {
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}

/// An instant as the backend writes it. `Date#toISOString` always carries milliseconds
/// (`2026-10-10T12:00:00.123Z`), which the default `ISO8601DateFormatter` rejects; parse with
/// fractional seconds first and fall back to the plain form.
nonisolated enum ServerInstant {
    static func date(from value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }
}
