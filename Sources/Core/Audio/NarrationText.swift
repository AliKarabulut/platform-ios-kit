import Foundation
import NaturalLanguage

/// The server refuses more than ``maxCharacters`` characters (400 `NARRATION_TEXT_TOO_LONG`),
/// counted in UTF-16 code units.
nonisolated enum NarrationText {
    static let maxCharacters = 1_500

    static func collapse(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    static func trim(_ text: String, language: String?, max: Int = maxCharacters) -> String {
        let collapsed = collapse(text)
        if collapsed.utf16.count <= max { return collapsed }

        var kept = ""
        for sentence in sentences(of: collapsed, language: language) {
            let next = (kept + sentence).trimmingCharacters(in: .whitespaces)
            if next.utf16.count > max { break }
            kept += sentence
        }
        kept = kept.trimmingCharacters(in: .whitespaces)
        if !kept.isEmpty { return kept }
        return cutAtWord(collapsed, max: max)
    }

    static func sentences(of text: String, language: String?) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        if let language { tokenizer.setLanguage(NLLanguage(rawValue: language)) }
        var parts: [String] = []
        var cursor = text.startIndex
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            if range.lowerBound > cursor, !parts.isEmpty {
                parts[parts.count - 1] += text[cursor..<range.lowerBound]
            }
            parts.append(String(text[range]))
            cursor = range.upperBound
            return true
        }
        if cursor < text.endIndex {
            if parts.isEmpty { parts.append(String(text[cursor...])) }
            else { parts[parts.count - 1] += text[cursor...] }
        }
        return parts.isEmpty ? [text] : parts
    }

    private static func cutAtWord(_ text: String, max: Int) -> String {
        guard text.utf16.count > max else { return text }
        var head = ""
        var units = 0
        for character in text {
            let width = character.utf16.count
            if units + width > max { break }
            head.append(character)
            units += width
        }
        guard let lastSpace = head.lastIndex(of: " "), lastSpace > head.startIndex else { return head }
        return String(head[..<lastSpace]).trimmingCharacters(in: .whitespaces)
    }
}
