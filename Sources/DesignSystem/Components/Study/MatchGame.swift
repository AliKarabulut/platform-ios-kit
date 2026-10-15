import Foundation

/// One matched pair of a match board: `isCorrect` is false when either of its tiles took part in a
/// wrong pair first.
nonisolated struct MatchResult: Equatable, Sendable {
    let pairID: String
    let isCorrect: Bool
}

/// A finished board's figures. A wrong pair costs one error and one penalty second, which the
/// duration includes.
nonisolated struct MatchStats: Equatable, Sendable {
    let durationSeconds: Int
    let errorCount: Int
    let matchedPairs: Int
    let penaltySeconds: Int
    let scorePercent: Int
}

/// The rules of a match board: every pair's term and meaning dealt as shuffled tiles; two tapped
/// tiles that spell a remaining pair leave the board, two that do not are wrong for a moment
/// (`settleMismatch`) and lose their point.
nonisolated struct MatchGame: Equatable, Sendable {
    struct Pair: Equatable, Sendable {
        let id: String
        let term: String
        let meaning: String
    }

    struct Tile: Equatable, Identifiable, Sendable {
        let id: String
        let pairID: String
        let text: String
        var matched = false
        var hasPoint = true
    }

    enum Outcome: Equatable, Sendable {
        case selected
        case deselected
        case matched(pairID: String)
        case mismatched(first: Int, second: Int)
        case ignored
    }

    let pairs: [Pair]
    private(set) var tiles: [Tile]
    private(set) var selected: [Int] = []
    private(set) var remaining: [Pair]
    private(set) var results: [MatchResult] = []
    private(set) var errorCount = 0
    private(set) var penaltySeconds = 0
    private(set) var isEvaluating = false

    init(pairs: [Pair], shuffle: ([Tile]) -> [Tile] = { $0.shuffled() }) {
        self.pairs = pairs
        remaining = pairs
        tiles = shuffle(pairs.flatMap { pair in
            [
                Tile(id: "\(pair.id)-term", pairID: pair.id, text: pair.term),
                Tile(id: "\(pair.id)-meaning", pairID: pair.id, text: pair.meaning),
            ]
        })
    }

    var isComplete: Bool { !pairs.isEmpty && results.count == pairs.count }

    mutating func choose(_ index: Int) -> Outcome {
        guard tiles.indices.contains(index), !tiles[index].matched, !isEvaluating else { return .ignored }
        if selected.contains(index) {
            selected.removeAll { $0 == index }
            return .deselected
        }
        let first = selected.last
        selected.append(index)
        guard let first else { return .selected }
        let firstTile = tiles[first], secondTile = tiles[index]
        if let pair = Self.pair(in: remaining, first: firstTile, second: secondTile) {
            tiles[first].matched = true
            tiles[index].matched = true
            remaining.removeAll { $0.id == pair.id }
            results.append(MatchResult(pairID: pair.id, isCorrect: firstTile.hasPoint && secondTile.hasPoint))
            selected.removeAll { $0 == first || $0 == index }
            return .matched(pairID: pair.id)
        }
        isEvaluating = true
        return .mismatched(first: first, second: index)
    }

    mutating func settleMismatch(first: Int, second: Int) {
        for index in [first, second] where tiles.indices.contains(index) {
            tiles[index].hasPoint = false
        }
        selected.removeAll { $0 == first || $0 == second }
        errorCount += 1
        penaltySeconds += 1
        isEvaluating = false
    }

    func isWrong(_ index: Int) -> Bool {
        guard let position = selected.firstIndex(of: index) else { return false }
        let partnerPosition = position % 2 == 1 ? position - 1 : position + 1
        guard selected.indices.contains(partnerPosition) else { return false }
        return Self.pair(in: remaining, first: tiles[index], second: tiles[selected[partnerPosition]]) == nil
    }

    func stats(elapsedSeconds: Double) -> MatchStats {
        let clean = results.filter(\.isCorrect).count
        return MatchStats(
            durationSeconds: max(1, Int((elapsedSeconds + Double(penaltySeconds)).rounded())),
            errorCount: errorCount,
            matchedPairs: results.count,
            penaltySeconds: penaltySeconds,
            scorePercent: pairs.isEmpty ? 0 : Int((Double(clean) / Double(pairs.count) * 100).rounded())
        )
    }

    /// The remaining pair two tiles spell, preferring one of the tiles' own pairs: two pairs may
    /// share a text, and either reading is a match.
    static func pair(in remaining: [Pair], first: Tile, second: Tile) -> Pair? {
        func spells(_ pair: Pair) -> Bool {
            (pair.term == first.text && pair.meaning == second.text)
                || (pair.term == second.text && pair.meaning == first.text)
        }
        return remaining.first { ($0.id == first.pairID || $0.id == second.pairID) && spells($0) }
            ?? remaining.first(where: spells)
    }
}

/// How many pairs a board holds and how its tiles are laid out.
nonisolated enum MatchBoard {
    /// Six pairs on a phone, ten on a tablet (a screen whose shorter side is at least 600 pt).
    static func pairLimit(shortestSide: CGFloat) -> Int { shortestSide >= 600 ? 10 : 6 }

    static func columns(width: CGFloat, height: CGFloat) -> Int {
        min(width, height) >= 600 ? (width > height ? 5 : 4) : 3
    }

    /// `count` questions split into boards of at most `limit` pairs, in order and as even as
    /// possible, so no board is left with a pair or two (14 at 6 → 5, 5, 4).
    static func groups(count: Int, limit: Int) -> [Range<Int>] {
        guard count > 0 else { return [] }
        let limit = max(1, limit)
        let boards = (count + limit - 1) / limit
        let base = count / boards, extra = count % boards
        var start = 0
        return (0 ..< boards).map { board in
            let size = base + (board < extra ? 1 : 0)
            defer { start += size }
            return start ..< start + size
        }
    }
}

/// A tile's text size: as large as `fontMax` while its longest unbreakable run fits one line.
nonisolated enum MatchTileText {
    static let characterEm: CGFloat = 0.52
    static let fontMax: CGFloat = 17
    static let fontMin: CGFloat = 10

    /// The longest run of characters a line cannot break: words split at whitespace, and after a
    /// hyphen.
    static func longestUnbreakable(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace })
            .flatMap { word -> [Int] in
                var parts: [Int] = []
                var current = 0
                for scalar in word.unicodeScalars {
                    current += 1
                    if scalar == "-" { parts.append(current); current = 0 }
                }
                if current > 0 { parts.append(current) }
                return parts
            }
            .max() ?? 0
    }

    static func fontSize(_ text: String, innerWidth: CGFloat) -> CGFloat {
        let longest = longestUnbreakable(text)
        guard longest > 0, innerWidth > 0 else { return fontMax }
        let fitting = (innerWidth / (CGFloat(longest) * characterEm)).rounded(.down)
        return max(fontMin, min(fontMax, fitting))
    }
}
