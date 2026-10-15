import Foundation

nonisolated enum LegalDocumentKind: String, CaseIterable, Codable, Sendable {
    case terms
    case privacy
}

nonisolated struct LegalDocument: Codable, Equatable, Sendable {
    let kind: LegalDocumentKind
    let locale: String
    let version: String
    let title: String
    let body: String

    private enum CodingKeys: String, CodingKey {
        case kind = "doc"
        case locale
        case version
        case title
        case body
    }
}

nonisolated struct CachedLegalDocument: Codable, Equatable, Sendable {
    let requestedLocale: String
    let etag: String
    let document: LegalDocument
    let storedAt: Date
}
