import Foundation

nonisolated enum LegalMarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case unorderedList([String])
    case orderedList([String])
}

nonisolated struct LegalInlineRun: Equatable, Sendable {
    let text: String
    var isBold = false
    var isItalic = false
    var link: URL?
}

nonisolated enum LegalMarkdown {
    static func parse(_ source: String) -> [LegalMarkdownBlock] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var result: [LegalMarkdownBlock] = []
        var paragraph: [String] = []
        var listKind: Bool?
        var listItems: [String] = []

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            result.append(.paragraph(paragraph.joined(separator: " ")))
            paragraph.removeAll(keepingCapacity: true)
        }
        func flushList() {
            guard let ordered = listKind else { return }
            result.append(ordered ? .orderedList(listItems) : .unorderedList(listItems))
            listKind = nil
            listItems.removeAll(keepingCapacity: true)
        }
        func flush() {
            flushParagraph()
            flushList()
        }

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flush()
                continue
            }
            if listKind != nil,
               rawLine.prefix(while: { $0 == " " || $0 == "\t" }).count >= 2,
               !listItems.isEmpty {
                listItems[listItems.count - 1] += " \(line)"
                continue
            }
            if let heading = heading(in: line) {
                flush()
                result.append(.heading(level: heading.level, text: heading.text))
                continue
            }
            if let item = unorderedItem(in: line) {
                flushParagraph()
                if listKind != false { flushList(); listKind = false }
                listItems.append(item)
                continue
            }
            if let item = orderedItem(in: line) {
                flushParagraph()
                if listKind != true { flushList(); listKind = true }
                listItems.append(item)
                continue
            }
            flushList()
            paragraph.append(line)
        }
        flush()
        return result
    }

    static func parseInline(_ source: String) -> [LegalInlineRun] {
        let pattern = #"\*\*([^*]+)\*\*|\[([^\]]+)\]\(([^)\s]+)\)|(?<![\w*])_([^_]+)_(?!\w)|(?<![\w*])\*([^*]+)\*(?!\w)"#
        guard let expression = try? NSRegularExpression(pattern: pattern) else {
            return [LegalInlineRun(text: source)]
        }
        let range = NSRange(source.startIndex..., in: source)
        let matches = expression.matches(in: source, range: range)
        var runs: [LegalInlineRun] = []
        var cursor = source.startIndex
        for match in matches {
            guard let fullRange = Range(match.range(at: 0), in: source) else { continue }
            if cursor < fullRange.lowerBound {
                runs.append(LegalInlineRun(text: String(source[cursor ..< fullRange.lowerBound])))
            }
            if let bold = capture(1, match: match, source: source) {
                runs.append(LegalInlineRun(text: bold, isBold: true))
            } else if let label = capture(2, match: match, source: source),
                      let destination = capture(3, match: match, source: source) {
                runs.append(LegalInlineRun(text: label, link: safeURL(destination)))
            } else if let italic = capture(4, match: match, source: source)
                        ?? capture(5, match: match, source: source) {
                runs.append(LegalInlineRun(text: italic, isItalic: true))
            }
            cursor = fullRange.upperBound
        }
        if cursor < source.endIndex {
            runs.append(LegalInlineRun(text: String(source[cursor...])))
        }
        return runs.isEmpty ? [LegalInlineRun(text: source)] : runs
    }

    private static func heading(in line: String) -> (level: Int, text: String)? {
        let hashes = line.prefix(while: { $0 == "#" }).count
        guard (1 ... 3).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return (hashes, line.dropFirst(hashes + 1).trimmingCharacters(in: .whitespaces))
    }

    private static func unorderedItem(in line: String) -> String? {
        guard line.count >= 2, (line.hasPrefix("- ") || line.hasPrefix("* ")) else { return nil }
        return String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
    }

    private static func orderedItem(in line: String) -> String? {
        guard let marker = line.firstIndex(where: { $0 == "." || $0 == ")" }),
              marker < line.endIndex,
              !line[..<marker].isEmpty,
              line[..<marker].allSatisfy(\.isNumber) else { return nil }
        let afterMarker = line.index(after: marker)
        guard afterMarker < line.endIndex, line[afterMarker] == " " else { return nil }
        return String(line[line.index(after: afterMarker)...]).trimmingCharacters(in: .whitespaces)
    }

    private static func capture(
        _ index: Int,
        match: NSTextCheckingResult,
        source: String
    ) -> String? {
        guard match.range(at: index).location != NSNotFound,
              let range = Range(match.range(at: index), in: source) else { return nil }
        return String(source[range])
    }

    private static func safeURL(_ value: String) -> URL? {
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              ["https", "http", "mailto"].contains(scheme) else { return nil }
        return url
    }
}
