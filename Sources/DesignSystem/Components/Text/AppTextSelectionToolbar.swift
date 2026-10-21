import SwiftUI
import UIKit

@MainActor
final class AppTextSelectionController: ObservableObject {
    struct Toolbar: Equatable {
        let selection: AppTextSelection
        var anchor: CGRect?
    }

    static let scrollSettle: Duration = .milliseconds(150)

    @Published private(set) var toolbar: Toolbar?
    @Published private(set) var isTouchingText = false
    private weak var textView: UITextView?
    private var paragraph: AppTextBlock?
    private lazy var settle = TrailingDebouncer<Void>(delay: Self.scrollSettle) { [weak self] _ in
        self?.placeToolbar()
    }
    var onToolbarCleared: (@MainActor () -> Void)?
    func selectionChanged(in view: UITextView, paragraph: AppTextBlock) {
        guard let selection = Self.selection(in: view, paragraph: paragraph) else {
            if view === textView { dropToolbar() }
            return
        }
        if let previous = textView, previous !== view { Self.clear(previous) }
        if toolbar == nil { AppHaptics.play(.selection) }
        textView = view
        self.paragraph = paragraph
        toolbar = Toolbar(selection: selection, anchor: isTouchingText ? nil : Self.anchor(in: view))
    }

    func textTouchBegan() {
        guard !isTouchingText else { return }
        isTouchingText = true
        settle.cancel()
        if toolbar?.anchor != nil { toolbar?.anchor = nil }
    }

    func textTouchEnded() {
        guard isTouchingText else { return }
        isTouchingText = false
        placeToolbar()
    }

    func clearAll() {
        settle.cancel()
        isTouchingText = false
        if let textView { Self.clear(textView) }
        dropToolbar()
    }

    func selectWholeParagraph() {
        guard let textView, let paragraph else { return }
        let length = (textView.text as NSString).length
        guard length > 0 else { return }
        textView.selectedRange = NSRange(location: 0, length: length)
        selectionChanged(in: textView, paragraph: paragraph)
    }

    func readingDidScroll() {
        guard toolbar != nil else { return }
        if toolbar?.anchor != nil { toolbar?.anchor = nil }
        settle.send(())
    }

    private func placeToolbar() {
        guard !isTouchingText, var current = toolbar, let textView else { return }
        current.anchor = Self.anchor(in: textView)
        toolbar = current
    }

    private func dropToolbar() {
        textView = nil
        paragraph = nil
        guard toolbar != nil else { return }
        toolbar = nil
        onToolbarCleared?()
    }

    private static func clear(_ view: UITextView) {
        view.selectedRange = NSRange(location: 0, length: 0)
        view.resignFirstResponder()
    }

    private static func anchor(in view: UITextView) -> CGRect? {
        guard view.window != nil, let range = view.selectedTextRange else { return nil }
        let rects = view.selectionRects(for: range).map(\.rect).filter { $0.width > 0 && $0.height > 0 }
        guard let last = rects.max(by: { $0.maxY < $1.maxY || ($0.maxY == $1.maxY && $0.maxX < $1.maxX) }) else { return nil }
        return view.convert(last, to: nil)
    }

    static func selection(in view: UITextView, paragraph: AppTextBlock) -> AppTextSelection? {
        let range = view.selectedRange
        guard view.text == paragraph.text, range.location != NSNotFound, range.location >= 0, range.length > 0 else { return nil }
        let source = paragraph.text as NSString
        guard NSMaxRange(range) <= source.length else { return nil }
        let aligned = wordAligned(range, in: source)
        let selected = source.substring(with: aligned).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selected.isEmpty else { return nil }
        return AppTextSelection(paragraphIndex: paragraph.index, paragraph: paragraph.text, range: aligned, text: selected)
    }

    /// Widens a range whose ends fall inside a word to that word's edges, so a selection cut at
    /// "She loves boo" is looked up as "She loves books" and never as a truncated word.
    static func wordAligned(_ range: NSRange, in source: NSString) -> NSRange {
        let start = range.location, end = NSMaxRange(range)
        var alignedStart = start, alignedEnd = end
        source.enumerateSubstrings(
            in: NSRange(location: 0, length: source.length),
            options: [.byWords, .substringNotRequired]
        ) { _, word, _, stop in
            if word.location >= end { stop.pointee = true; return }
            if word.location < start, start < NSMaxRange(word) { alignedStart = word.location }
            if word.location < end, end < NSMaxRange(word) { alignedEnd = NSMaxRange(word) }
        }
        return NSRange(location: alignedStart, length: alignedEnd - alignedStart)
    }
}

private struct AppTextSelectionControllerKey: EnvironmentKey {
    static let defaultValue: AppTextSelectionController? = nil
}

extension EnvironmentValues {
    var appTextSelectionController: AppTextSelectionController? {
        get { self[AppTextSelectionControllerKey.self] }
        set { self[AppTextSelectionControllerKey.self] = newValue }
    }
}

struct AppTextSelectionToolbar: View {
    static let height: CGFloat = 52
    static let nominalWidth: CGFloat = 280

    let isListening: Bool
    let isLoadingListen: Bool
    let localize: @MainActor (_ key: String, _ fallback: String) -> String
    let onTranslate: @MainActor () -> Void
    let onListen: @MainActor () -> Void
    let onWholeParagraph: @MainActor () -> Void
    let onCancel: @MainActor () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 0) {
            button(localize("translate", "Translate"), symbol: "translate", tint: AppColor.accent, action: onTranslate)
                .accessibilityIdentifier("text-selection.translate")
            divider
            button(localize(isListening && !isLoadingListen ? "stop" : "listen", isListening && !isLoadingListen ? "Stop" : "Listen"),
                   symbol: isListening && !isLoadingListen ? "stop.fill" : "speaker.wave.2",
                   tint: AppColor.accent, isLoading: isLoadingListen, action: onListen)
                .accessibilityValue(isLoadingListen ? localize("loadingAudio", "Loading…") : "")
                .accessibilityAddTraits(isListening && !isLoadingListen ? .isSelected : [])
                .accessibilityIdentifier("text-selection.listen")
            divider
            button(localize("all", "Whole paragraph"), symbol: "selection.pin.in.out",
                   tint: AppColor.accent, action: onWholeParagraph)
                .accessibilityIdentifier("text-selection.all")
            divider
            button(localize("cancel", "Cancel"), symbol: "xmark", tint: AppColor.accent, action: onCancel)
                .accessibilityIdentifier("text-selection.cancel")
        }
        .padding(.horizontal, AppSpacing.one)
        .frame(minHeight: Self.height)
        .background(AppColor.surfaceRaised, in: Capsule())
        .overlay(Capsule().strokeBorder(AppColor.separator, lineWidth: 1 / UIScreen.main.scale))
        .shadow(color: .black.opacity(0.07), radius: 3, x: 0, y: 1)
    }

    private var divider: some View {
        Rectangle()
            .fill(AppColor.separator)
            .frame(width: 1 / UIScreen.main.scale, height: 22)
    }

    private func button(
        _ label: String,
        symbol: String,
        tint: Color,
        isLoading: Bool = false,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button {
            AppHaptics.play(.light)
            action()
        } label: {
            VStack(spacing: 2) {
                ActionStatusIcon(systemImage: symbol, isLoading: isLoading, iconSize: 15)
                    .frame(width: 15, height: 15)
                    .frame(width: 28, height: 20)
                if !dynamicTypeSize.isAccessibilitySize {
                    Text(label)
                        .appText(AppType.caption, size: 11, weight: .semibold, lineHeight: 13)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .contentShape(Capsule())
        }
        .buttonStyle(FadeButtonStyle(pressedOpacity: 0.55))
        .disabled(isLoading)
        .accessibilityLabel(label)
    }
}

struct AppTextSelectionToolbarLayer<Toolbar: View>: View {
    let anchor: CGRect?
    @ViewBuilder let toolbar: () -> Toolbar
    @State private var toolbarSize = CGSize(width: AppTextSelectionToolbar.nominalWidth, height: AppTextSelectionToolbar.height)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The placement is in screen coordinates, so the layer is forced left-to-right and only the
    /// toolbar's own row gets the interface direction back.
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            if let anchor, let origin = Self.origin(anchor: anchor, viewport: frame, width: min(360, max(0, frame.width - 16)), height: toolbarSize.height) {
                toolbar()
                    .environment(\.layoutDirection, layoutDirection)
                    .frame(width: min(360, max(0, frame.width - 16)))
                    .fixedSize(horizontal: false, vertical: true)
                    .background {
                        GeometryReader { measured in
                            Color.clear
                                .onAppear { toolbarSize = measured.size }
                                .onChange(of: measured.size) { toolbarSize = $0 }
                        }
                    }
                    .offset(x: origin.x - frame.minX, y: origin.y - frame.minY)
                    .transition(.opacity.animation(reduceMotion ? nil : .easeOut(duration: 0.12)))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    static func origin(anchor: CGRect, viewport: CGRect, width: CGFloat, height: CGFloat) -> CGPoint? {
        guard anchor.maxY > viewport.minY, anchor.minY < viewport.maxY else { return nil }
        let x = min(max(anchor.maxX + 12, viewport.minX + 8), viewport.maxX - width - 8)
        let above = anchor.minY - height - 10
        let y = above >= viewport.minY + 8
            ? above
            : min(anchor.maxY + 10, viewport.maxY - height - 8)
        return CGPoint(x: max(viewport.minX + 8, x), y: y)
    }
}
