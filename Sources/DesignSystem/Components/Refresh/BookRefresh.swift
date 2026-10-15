import SwiftUI
import UIKit

/// The system refresh control still does the pulling and holds the content down while refreshing;
/// its spinner is made transparent and the book is drawn above the scroll view instead.
extension View {
    func bookRefreshable(
        accessibilityLabel: String,
        indicatorTopInset: CGFloat = 0,
        action: @escaping @MainActor () async -> Void
    ) -> some View {
        modifier(BookRefreshModifier(
            accessibilityLabel: accessibilityLabel,
            indicatorTopInset: indicatorTopInset,
            action: action
        ))
    }
}

private struct ScrolledPastTopActionKey: EnvironmentKey {
    static let defaultValue: (@MainActor (Bool) -> Void)? = nil
}

extension EnvironmentValues {
    var scrolledPastTopAction: (@MainActor (Bool) -> Void)? {
        get { self[ScrolledPastTopActionKey.self] }
        set { self[ScrolledPastTopActionKey.self] = newValue }
    }
}

private let compactScrollOffset: CGFloat = 24

private struct BookRefreshModifier: ViewModifier {
    let accessibilityLabel: String
    let indicatorTopInset: CGFloat
    let action: @MainActor () async -> Void

    private static let minimumVisible: Duration = .milliseconds(650)

    @Environment(\.scrolledPastTopAction) private var scrolledPastTopAction
    @State private var pullDistance: CGFloat = 0
    @State private var refreshing = false

    func body(content: Content) -> some View {
        content
            .refreshable { await run() }
            .background(
                ScrollViewPullObserver(
                    onPull: { pullDistance = $0 },
                    onScrolledPastTop: scrolledPastTopAction
                )
            )
            .overlay(alignment: .top) {
                BookPencilRefreshIndicator(
                    pullDistance: pullDistance,
                    refreshing: refreshing,
                    accessibilityLabel: accessibilityLabel
                )
                .padding(.top, indicatorTopInset)
                .allowsHitTesting(false)
            }
    }

    private func run() async {
        guard !refreshing else { return }
        refreshing = true
        AppHaptics.play(.selection)
        async let refresh: Void = action()
        async let minimum: Void = { try? await Task.sleep(for: Self.minimumVisible) }()
        _ = await (refresh, minimum)
        refreshing = false
    }
}

// MARK: - Indicator

private nonisolated struct SVGStroke: Sendable {
    let data: String
    let length: CGFloat
    let width: CGFloat
}

private enum BookPencilGeometry {
    static let pullThreshold: CGFloat = 82
    static let writingCycle: Double = 1.5

    static let bookStrokes: [SVGStroke] = [
        .init(data: "M44 16 C36 11 25 10 13 13 L13 46 C25 43 36 44 44 49 Z", length: 130, width: 2),
        .init(data: "M44 16 C52 11 63 10 75 13 L75 46 C63 43 52 44 44 49 Z", length: 130, width: 2),
        .init(data: "M44 16 L44 49", length: 33, width: 1.5),
        .init(data: "M19 22 H37 M19 29 H35 M19 36 H37", length: 52, width: 1.7),
    ]

    static let pencilStrokes: [SVGStroke] = [
        .init(
            data: "M21.174 6.812 A1 1 0 0 0 17.188 2.825 L3.842 16.174 A2 2 0 0 0 3.342 17.004 L2.021 21.356 A.5.5 0 0 0 2.644 21.978 L6.997 20.658 A2 2 0 0 0 7.827 20.161 Z",
            length: 59,
            width: 2.4
        ),
        .init(data: "M15 5 L19 9", length: 5.7, width: 2.4),
    ]

    static let writingLines = ["M49 22 H70", "M49 29 H70", "M49 36 H70"]

    static func strokeFractions(_ strokes: [SVGStroke], progress: CGFloat) -> [CGFloat] {
        let total = strokes.reduce(0) { $0 + $1.length }
        var start: CGFloat = 0
        return strokes.map { stroke in
            defer { start += stroke.length }
            return clamp((progress * total - start) / stroke.length)
        }
    }

    static func clamp(_ value: CGFloat) -> CGFloat { min(1, max(0, value)) }
}

private nonisolated struct SVGShape: Shape {
    let data: String
    var scale: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        var path = Path()
        SVGPathData.append(data, to: &path)
        return path.applying(CGAffineTransform(scaleX: scale, y: scale))
    }
}

private struct BookPencilRefreshIndicator: View {
    let pullDistance: CGFloat
    let refreshing: Bool
    let accessibilityLabel: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var writingStartedAt = Date()

    private typealias G = BookPencilGeometry

    var body: some View {
        TimelineView(.animation(paused: !refreshing || reduceMotion)) { timeline in
            drawing(writing: writingProgress(at: timeline.date))
        }
        .frame(width: 88, height: 58)
        .offset(y: -18 + 26 * (refreshing ? 1 : pullProgress))
        .onChange(of: refreshing) { isRefreshing in
            if isRefreshing { writingStartedAt = Date() }
        }
        .accessibilityElement()
        .accessibilityHidden(!refreshing)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var pullProgress: CGFloat { G.clamp(pullDistance / G.pullThreshold) }
    private var bookProgress: CGFloat { refreshing ? 1 : G.clamp(pullProgress / 0.78) }
    private var pencilProgress: CGFloat { refreshing ? 1 : G.clamp((pullProgress - 0.78) / 0.22) }

    private func writingProgress(at date: Date) -> CGFloat {
        guard refreshing else { return 0 }
        if reduceMotion { return 1 }
        let elapsed = max(0, date.timeIntervalSince(writingStartedAt))
        return CGFloat(elapsed.truncatingRemainder(dividingBy: G.writingCycle) / G.writingCycle)
    }

    private func drawing(writing: CGFloat) -> some View {
        let bookFractions = G.strokeFractions(G.bookStrokes, progress: bookProgress)
        let pencilFractions = G.strokeFractions(G.pencilStrokes, progress: pencilProgress)
        let scaled = writing * 3
        let line = min(2, floor(scaled))
        let lineProgress = G.clamp(scaled - line)
        let pencilScale: CGFloat = 17 / 24

        return ZStack(alignment: .topLeading) {
            ForEach(G.bookStrokes.indices, id: \.self) { index in
                let stroke = G.bookStrokes[index]
                SVGShape(data: stroke.data)
                    .trim(from: 0, to: bookFractions[index])
                    .stroke(AppColor.textSecondary, style: roundStroke(stroke.width))
            }
            ForEach(G.writingLines.indices, id: \.self) { index in
                SVGShape(data: G.writingLines[index])
                    .trim(from: 0, to: G.clamp(writing * 3 - CGFloat(index)))
                    .stroke(AppColor.accent, style: roundStroke(1.8))
            }
            ZStack(alignment: .topLeading) {
                ForEach(G.pencilStrokes.indices, id: \.self) { index in
                    let stroke = G.pencilStrokes[index]
                    SVGShape(data: stroke.data, scale: pencilScale)
                        .trim(from: 0, to: pencilFractions[index])
                        .stroke(AppColor.accent, style: roundStroke(stroke.width * pencilScale))
                }
            }
            .frame(width: 17, height: 17, alignment: .topLeading)
            .offset(x: 47 + lineProgress * 20, y: 7 + line * 7)
        }
        .frame(width: 88, height: 58, alignment: .topLeading)
    }

    private func roundStroke(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }
}

// MARK: - Scroll view bridge

private struct ScrollViewPullObserver: UIViewRepresentable {
    let onPull: @MainActor (CGFloat) -> Void
    let onScrolledPastTop: (@MainActor (Bool) -> Void)?

    func makeUIView(context: Context) -> PullObserverView {
        let view = PullObserverView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.onPull = onPull
        view.onScrolledPastTop = onScrolledPastTop
        return view
    }

    func updateUIView(_ view: PullObserverView, context: Context) {
        view.onPull = onPull
        view.onScrolledPastTop = onScrolledPastTop
    }

    static func dismantleUIView(_ view: PullObserverView, coordinator: ()) {
        view.detach()
    }
}

private final class PullObserverView: UIView {
    var onPull: (@MainActor (CGFloat) -> Void)?
    var onScrolledPastTop: (@MainActor (Bool) -> Void)?
    private weak var scrollView: UIScrollView?
    private var observation: NSKeyValueObservation?
    private var lastReported: CGFloat = -1

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { detach() } else { attachSoon() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if scrollView == nil { attachSoon() }
    }

    func detach() {
        observation?.invalidate()
        observation = nil
        scrollView = nil
    }

    private func attachSoon() {
        DispatchQueue.main.async { [weak self] in self?.attach() }
    }

    private func attach() {
        guard scrollView == nil, window != nil, let found = findScrollView() else { return }
        scrollView = found
        observation = found.observe(\.contentOffset, options: [.initial, .new]) { [weak self] scrollView, _ in
            MainActor.assumeIsolated { self?.scrolled(scrollView) }
        }
    }

    private func scrolled(_ scrollView: UIScrollView) {
        if let control = scrollView.refreshControl, control.tintColor != .clear {
            control.tintColor = .clear
        }
        let offset = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        if scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating {
            onScrolledPastTop?(offset > compactScrollOffset)
        }
        let pull = max(0, -offset)
        guard pull != lastReported else { return }
        lastReported = pull
        onPull?(pull)
    }

    private func findScrollView() -> UIScrollView? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let target = convert(bounds, to: nil)
        var ancestor = superview
        for _ in 0..<6 {
            guard let current = ancestor else { return nil }
            if let match = Self.scrollView(in: current, matching: target, depth: 4, excluding: self) {
                return match
            }
            ancestor = current.superview
        }
        return nil
    }

    private static func scrollView(
        in view: UIView,
        matching target: CGRect,
        depth: Int,
        excluding excluded: UIView
    ) -> UIScrollView? {
        for subview in view.subviews where subview !== excluded {
            if let scrollView = subview as? UIScrollView {
                let frame = scrollView.convert(scrollView.bounds, to: nil)
                if abs(frame.minX - target.minX) < 1, abs(frame.minY - target.minY) < 1,
                   abs(frame.width - target.width) < 1, abs(frame.height - target.height) < 1 {
                    return scrollView
                }
            }
            if depth > 0, let match = scrollView(in: subview, matching: target, depth: depth - 1, excluding: excluded) {
                return match
            }
        }
        return nil
    }
}
