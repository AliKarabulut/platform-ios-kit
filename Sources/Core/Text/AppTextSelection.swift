import Foundation

/// A UTF-16 selection with only the sentences it touches as translation context.
nonisolated struct AppTextSelection: Identifiable, Equatable, Sendable {
    let paragraphIndex: Int
    let text: String
    /// The sentence (or sentences) of the paragraph the selection sits in — the translation's
    /// context, never the whole paragraph around it.
    let contextSentence: String
    var isWholeParagraph = false
    /// Gesture intent, independent of text length or vendor. Double-tap overrides to lexical.
    var translationOperation: TextTranslationOperation = .plain

    var id: String { "\(paragraphIndex)|\(text)" }
}

extension AppTextSelection {
    /// The selection of `range` in its paragraph, with the sentences that range touches as its
    /// context.
    init(paragraphIndex: Int, paragraph: String, range: NSRange, text: String) {
        let source = paragraph as NSString
        var start = range.location
        var end = NSMaxRange(range)
        source.enumerateSubstrings(
            in: NSRange(location: 0, length: source.length),
            options: [.bySentences, .substringNotRequired]
        ) { _, sentence, _, stop in
            if NSMaxRange(sentence) <= range.location { return }
            if sentence.location >= NSMaxRange(range) {
                stop.pointee = true
                return
            }
            start = min(start, sentence.location)
            end = max(end, NSMaxRange(sentence))
        }
        let context = source.substring(with: NSRange(location: start, length: end - start))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(
            paragraphIndex: paragraphIndex,
            text: text,
            contextSentence: context,
            isWholeParagraph: text == paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}
