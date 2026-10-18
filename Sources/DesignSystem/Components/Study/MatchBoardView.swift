import SwiftUI
import UIKit

/// A match board's look. The defaults are the platform's tokens; an app passes its own.
struct MatchBoardStyle {
    var tileRadius: CGFloat = AppRadius.cardLarge
    var tileCornerStyle: RoundedCornerStyle = .circular
    var tileGap: CGFloat = AppSpacing.two
    var tileBorder: CGFloat = 1.5
    var tileRole: AppType.Role = AppType.headline
    var tileWeight: Font.Weight?
    var timerRole: AppType.Role = AppType.largeTitle
    var counterRole: AppType.Role = AppType.label
    var surface: Color = AppColor.surface
    var border: Color = AppColor.separator
    var text: Color = AppColor.text
    var selectedSurface: Color = AppColor.accentSoft
    var selectedBorder: Color = AppColor.accent
    var selectedText: Color = AppColor.accent
    var wrongSurface: Color = AppColor.dangerSoft
    var wrongBorder: Color = AppColor.danger
    var wrongText: Color = AppColor.danger
    var timerColor: Color = AppColor.text
    var counterColor: Color = AppColor.textTertiary
}

/// A match round over a board of pairs: a status row (an optional leading control, the live timer
/// that starts at the first tap, the matched-pairs counter) above every pair's term and meaning as
/// shuffled tiles. A matched pair leaves the board; a wrong pair shakes, costs its tiles their point
/// and adds a penalty second. `onPairMatched` reports each pair as it leaves, `onComplete` the whole
/// board once the last pair has.
///
/// The counter's text comes from the caller (`counter(matched, total, penaltySeconds)`); a tile's
/// visible and spoken text is its pair's term or meaning.
struct MatchBoardView<Leading: View>: View {
    let style: MatchBoardStyle
    let counter: (_ matched: Int, _ total: Int, _ penaltySeconds: Int) -> String
    let onPairMatched: (@MainActor (MatchResult) -> Void)?
    let onComplete: @MainActor (_ results: [MatchResult], _ stats: MatchStats) -> Void
    let leading: Leading

    @State private var game: MatchGame
    @State private var startedAt: Date?
    @State private var completed = false
    /// A counter, not a flag: `onChange` must fire when the same tile is wrong twice in a row.
    @State private var shake: [Int: Int] = [:]

    private static var mismatchDuration: Double { 0.42 }

    init(
        pairs: [MatchGame.Pair],
        style: MatchBoardStyle = MatchBoardStyle(),
        shuffle: ([MatchGame.Tile]) -> [MatchGame.Tile] = { $0.shuffled() },
        counter: @escaping (_ matched: Int, _ total: Int, _ penaltySeconds: Int) -> String,
        onPairMatched: (@MainActor (MatchResult) -> Void)? = nil,
        onComplete: @escaping @MainActor (_ results: [MatchResult], _ stats: MatchStats) -> Void,
        @ViewBuilder leading: () -> Leading
    ) {
        self.style = style
        self.counter = counter
        self.onPairMatched = onPairMatched
        self.onComplete = onComplete
        self.leading = leading()
        _game = State(initialValue: MatchGame(pairs: pairs, shuffle: shuffle))
    }

    var body: some View {
        VStack(spacing: AppSpacing.four) {
            header
            GeometryReader { proxy in
                board(in: proxy.size)
            }
            .frame(minHeight: 0)
        }
    }

    private var header: some View {
        HStack(spacing: AppSpacing.four) {
            leading
            MatchLiveTimer(
                startedAt: startedAt,
                isRunning: startedAt != nil && !game.isComplete,
                role: style.timerRole,
                color: style.timerColor
            )
            .frame(maxWidth: .infinity)

            Text(counter(game.results.count, game.pairs.count, game.penaltySeconds))
                .appText(style.counterRole)
                .foregroundStyle(style.counterColor)
                .monospacedDigit()
                .frame(minWidth: 64, alignment: .trailing)
                .accessibilityIdentifier("study.match.counter")
        }
    }

    @ViewBuilder private func board(in size: CGSize) -> some View {
        // The window, not the screen: on iPad the app can run in a resized or split window.
        let screen = AppWindow.size ?? size
        let columns = MatchBoard.columns(width: screen.width, height: screen.height)
        let rows = max(1, Int((Double(game.tiles.count) / Double(columns)).rounded(.up)))
        let tileWidth = (size.width - style.tileGap * CGFloat(columns - 1)) / CGFloat(columns)
        let tileHeight = (size.height - style.tileGap * CGFloat(rows - 1)) / CGFloat(rows)
        if tileWidth > 0, tileHeight > 0 {
            ZStack(alignment: .topLeading) {
                ForEach(Array(game.tiles.enumerated()), id: \.element.id) { index, tile in
                    MatchTileView(
                        tile: tile,
                        selected: game.selected.contains(index),
                        wrong: game.isWrong(index),
                        shake: shake[index] ?? 0,
                        width: tileWidth,
                        height: tileHeight,
                        style: style
                    ) { choose(index) }
                    .offset(
                        x: CGFloat(index % columns) * (tileWidth + style.tileGap),
                        y: CGFloat(index / columns) * (tileHeight + style.tileGap)
                    )
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
    }

    private func choose(_ index: Int) {
        guard !game.isComplete else { return }
        if startedAt == nil, !game.isEvaluating { startedAt = Date() }
        let outcome = game.choose(index)
        switch outcome {
        case .ignored:
            return
        case .selected, .deselected:
            AppHaptics.play(.selection)
        case .matched:
            AppHaptics.play(.selection)
            AppHaptics.play(.success)
            if let result = game.results.last { onPairMatched?(result) }
            completeIfDone()
        case let .mismatched(first, second):
            AppHaptics.play(.selection)
            AppHaptics.play(.error)
            shake[first, default: 0] += 1
            shake[second, default: 0] += 1
            Task {
                try? await Task.sleep(for: .seconds(Self.mismatchDuration))
                game.settleMismatch(first: first, second: second)
            }
        }
    }

    private func completeIfDone() {
        guard game.isComplete, !completed else { return }
        completed = true
        let elapsed = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        onComplete(game.results, game.stats(elapsedSeconds: elapsed))
    }
}

extension MatchBoardView where Leading == EmptyView {
    init(
        pairs: [MatchGame.Pair],
        style: MatchBoardStyle = MatchBoardStyle(),
        shuffle: ([MatchGame.Tile]) -> [MatchGame.Tile] = { $0.shuffled() },
        counter: @escaping (_ matched: Int, _ total: Int, _ penaltySeconds: Int) -> String,
        onPairMatched: (@MainActor (MatchResult) -> Void)? = nil,
        onComplete: @escaping @MainActor (_ results: [MatchResult], _ stats: MatchStats) -> Void
    ) {
        self.init(
            pairs: pairs,
            style: style,
            shuffle: shuffle,
            counter: counter,
            onPairMatched: onPairMatched,
            onComplete: onComplete
        ) { EmptyView() }
    }
}

private struct MatchLiveTimer: View {
    let startedAt: Date?
    let isRunning: Bool
    let role: AppType.Role
    let color: Color
    @State private var frozen: Double = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.05)) { context in
            let elapsed = isRunning ? startedAt.map { context.date.timeIntervalSince($0) } ?? 0 : frozen
            Text(String(format: "%.2f", elapsed))
                .appText(role)
                .foregroundStyle(color)
                .monospacedDigit()
                .multilineTextAlignment(.center)
        }
        .onChange(of: isRunning) { running in
            if !running, let startedAt { frozen = Date().timeIntervalSince(startedAt) }
        }
        .accessibilityHidden(true)
    }
}

private struct MatchTileView: View {
    let tile: MatchGame.Tile
    let selected: Bool
    let wrong: Bool
    let shake: Int
    let width: CGFloat
    let height: CGFloat
    let style: MatchBoardStyle
    let onPress: @MainActor () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var stateScale: CGFloat = 1

    var body: some View {
        let background = wrong ? style.wrongSurface : selected ? style.selectedSurface : style.surface
        let borderColor = wrong ? style.wrongBorder : selected ? style.selectedBorder : style.border
        let textColor = wrong ? style.wrongText : selected ? style.selectedText : style.text
        let wideSize = MatchTileText.fontSize(tile.text, innerWidth: width - AppSpacing.three * 2 - style.tileBorder * 2)
        let padding = wideSize < MatchTileText.fontMax ? AppSpacing.one : AppSpacing.three
        let fontSize = MatchTileText.fontSize(tile.text, innerWidth: width - padding * 2 - style.tileBorder * 2)
        let lineHeight = (fontSize * 1.3).rounded()
        let maxLines = max(2, Int((height - AppSpacing.five * 2) / lineHeight))
        let shape = RoundedRectangle(cornerRadius: style.tileRadius, style: style.tileCornerStyle)

        Button(action: onPress) {
            Text(tile.text)
                .appText(style.tileRole, size: fontSize, weight: style.tileWeight, lineHeight: lineHeight)
                .foregroundStyle(textColor)
                .multilineTextAlignment(.center)
                .lineLimit(maxLines)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, padding)
                .padding(.vertical, AppSpacing.five)
                .frame(width: width, height: height)
                .background(background, in: shape)
                .overlay(shape.stroke(borderColor, lineWidth: style.tileBorder))
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.24 : 0.07), radius: 3, y: 1)
                .contentShape(shape)
        }
        .buttonStyle(MatchTilePressStyle())
        .scaleEffect(stateScale)
        .opacity(tile.matched ? 0 : 1)
        .animation(.easeOut(duration: 0.24), value: tile.matched)
        .allowsHitTesting(!tile.matched)
        .accessibilityLabel(tile.text)
        .accessibilityAddTraits(selected ? .isSelected : [])
        // `study.match.tile.<pair id>-term` / `-meaning`: a UI test pairs tiles without reading them.
        .accessibilityIdentifier("study.match.tile.\(tile.id)")
        .accessibilityHidden(tile.matched)
        .onChange(of: tile.matched) { matched in
            if matched { withAnimation(.easeOut(duration: 0.22)) { stateScale = 0.86 } }
        }
        .onChange(of: shake) { _ in shakeOnce() }
    }

    private func shakeOnce() {
        Task {
            withAnimation(.linear(duration: 0.07)) { stateScale = 0.94 }
            try? await Task.sleep(for: .milliseconds(70))
            withAnimation(.linear(duration: 0.07)) { stateScale = 1.04 }
            try? await Task.sleep(for: .milliseconds(70))
            withAnimation(.linear(duration: 0.07)) { stateScale = 0.97 }
            try? await Task.sleep(for: .milliseconds(70))
            withAnimation(.spring(response: 0.18, dampingFraction: 0.7)) { stateScale = 1 }
        }
    }
}

private struct MatchTilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: configuration.isPressed ? 0.08 : 0.11), value: configuration.isPressed)
    }
}
