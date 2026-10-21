import Foundation

nonisolated struct TextTranslation: Codable, Equatable, Sendable {
    struct Sense: Codable, Equatable, Identifiable, Sendable {
        let meaning: String
        let partOfSpeech: String?
        let register: String?
        let confidence: Double

        var id: String { "\(meaning)|\(partOfSpeech ?? "")|\(register ?? "")" }
    }

    struct Example: Codable, Equatable, Identifiable, Sendable {
        let sentence: String
        let translation: String

        var id: String { "\(sentence)|\(translation)" }
    }

    struct Segment: Codable, Equatable, Sendable {
        let source: String
        let target: String
    }

    struct DictionaryReference: Codable, Equatable, Sendable {
        let entryID: String
        let status: String

        // APIJSON normalizes entry_id to entryId, not the Swift acronym entryID.
        private enum CodingKeys: String, CodingKey {
            case entryID = "entryId"
            case status
        }
    }

    let text: String
    let kind: String?
    let translation: String
    let targetLanguage: String?
    let lemma: String?
    let lemmaTranslation: String?
    let partOfSpeech: String?
    let pronunciation: String?
    let senses: [Sense]?
    let synonyms: [String]?
    let antonyms: [String]?
    let examples: [Example]?
    let etymology: String?
    let alreadyInDictionary: DictionaryReference?
    var segments: [Segment]? = nil

    var isLexical: Bool { kind == "lexical" }

    var baseForm: (lemma: String, translation: String?)? {
        guard let lemma = lemma?.trimmingCharacters(in: .whitespacesAndNewlines), !lemma.isEmpty,
              lemma.lowercased() != text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        else { return nil }
        let translation = lemmaTranslation?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (lemma, translation?.isEmpty == false ? translation : nil)
    }
}
