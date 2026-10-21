import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A source block supplies a stable ordering key independently of a product's content model.
nonisolated struct AppTextBlock: Equatable, Sendable {
    let index: Int
    let text: String
}

/// Native double-tap lookup and press/drag selection extracted from the first reader.
struct AppSelectableText: UIViewRepresentable {
    let paragraph: AppTextBlock
    var role: AppType.Role = AppType.body
    var weight: UIFont.Weight = .regular
    var foregroundColor: UIColor = UIColor(AppColor.text)
    var selectionTint: UIColor = UIColor(AppColor.accent)
    let translateLabel: String
    let onSelect: @MainActor (AppTextSelection) -> Void
    @Environment(\.appTextSelectionController) private var selectionController
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> UITextView {
        let view = Self.makeTextView()
        view.delegate = context.coordinator

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.didDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        // Recognised alongside the text view's own double tap, which selects the word.
        doubleTap.delegate = context.coordinator
        view.addGestureRecognizer(doubleTap)

        let touches = AppTextTouchPresenceRecognizer(
            began: { [weak coordinator = context.coordinator] in coordinator?.parent.selectionController?.textTouchBegan() },
            ended: { [weak coordinator = context.coordinator] in coordinator?.parent.selectionController?.textTouchEnded() }
        )
        touches.delegate = context.coordinator
        view.addGestureRecognizer(touches)
        return view
    }

    static func makeTextView() -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    /// A non-scrolling UITextView reports its unwrapped one-line size as its intrinsic size, so
    /// SwiftUI must ask it for the height at the width it actually offers, or every paragraph is
    /// cut to its first line.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return Self.fittingSize(of: uiView, width: width)
    }

    static func fittingSize(of view: UITextView, width: CGFloat) -> CGSize {
        let fitted = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(fitted.height))
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        view.tintColor = selectionTint
        let next = attributedText
        // Reassigning attributedText while dragging resets UIKit's selection handles.
        if view.attributedText?.isEqual(to: next) != true {
            let sameText = view.text == paragraph.text
            let selected = sameText ? view.selectedRange : NSRange(location: 0, length: 0)
            view.attributedText = next
            if selected.location != NSNotFound, NSMaxRange(selected) <= next.length {
                view.selectedRange = selected
            }
        }
        view.semanticContentAttribute = layoutDirection == .rightToLeft ? .forceRightToLeft : .forceLeftToRight
        view.accessibilityLabel = paragraph.text
    }

    var attributedText: NSAttributedString {
        let scale = AppType.scale(for: dynamicTypeSize, textStyle: role.textStyle)
        let font = UIFont.systemFont(ofSize: role.size * scale, weight: weight)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = max(0, role.lineHeight * scale - font.lineHeight)
        style.alignment = layoutDirection == .rightToLeft ? .right : .left
        style.baseWritingDirection = .natural
        return NSAttributedString(string: paragraph.text, attributes: [
            .font: font, .foregroundColor: foregroundColor,
            .paragraphStyle: style, .kern: role.tracking,
        ])
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var parent: AppSelectableText
        private var isOpeningLookup = false

        init(parent: AppSelectableText) { self.parent = parent }

        nonisolated func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool { true }

        @objc func didDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? UITextView else { return }
            let point = recognizer.location(in: view)
            guard let position = view.closestPosition(to: point),
                  let range = view.tokenizer.rangeEnclosingPosition(position, with: .word, inDirection: UITextDirection.storage(.forward))
            else { return }
            guard view.selectionRects(for: range).contains(where: { $0.rect.insetBy(dx: -2, dy: -2).contains(point) }) else { return }
            let start = view.offset(from: view.beginningOfDocument, to: range.start)
            let length = view.offset(from: range.start, to: range.end)
            let word = NSRange(location: start, length: length)
            parent.selectionController?.clearAll()
            Self.clear(view)
            let source = parent.paragraph.text as NSString
            guard NSMaxRange(word) <= source.length else { return }
            let text = source.substring(with: word).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            isOpeningLookup = true
            // UIKit may finish its own double-tap selection after our recognizer.
            Task { @MainActor [weak self, weak view] in
                await Task.yield()
                if let view { Self.clear(view) }
                self?.isOpeningLookup = false
            }
            var selection = AppTextSelection(paragraphIndex: parent.paragraph.index, paragraph: parent.paragraph.text, range: word, text: text)
            selection.translationOperation = .lexical
            parent.onSelect(selection)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !isOpeningLookup else { return }
            parent.selectionController?.selectionChanged(in: textView, paragraph: parent.paragraph)
        }

        func textView(
            _ textView: UITextView,
            editMenuForTextIn range: NSRange,
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            guard parent.selectionController != nil else {
                let action = UIAction(title: parent.translateLabel, image: UIImage(systemName: "translate")) { [weak self, weak textView] _ in
                    guard let self, let textView,
                          let selection = AppTextSelectionController.selection(in: textView, paragraph: self.parent.paragraph)
                    else { return }
                    Self.clear(textView)
                    self.parent.onSelect(selection)
                }
                return UIMenu(children: [action] + suggestedActions)
            }
            return UIMenu(children: [])
        }

        private static func clear(_ textView: UITextView) {
            textView.selectedRange = NSRange(location: 0, length: 0)
            textView.resignFirstResponder()
        }
    }
}

private final class AppTextTouchPresenceRecognizer: UIGestureRecognizer {
    private let began: @MainActor () -> Void
    private let ended: @MainActor () -> Void
    private var touchCount = 0

    init(began: @escaping @MainActor () -> Void, ended: @escaping @MainActor () -> Void) {
        self.began = began
        self.ended = ended
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if touchCount == 0 { began() }
        touchCount += touches.count
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches.count)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches.count)
    }

    override func reset() {
        super.reset()
        if touchCount > 0 { lift(touchCount) }
    }

    private func lift(_ count: Int) {
        guard touchCount > 0 else { return }
        touchCount = max(0, touchCount - count)
        guard touchCount == 0 else { return }
        ended()
        // Never recognises, so it never blocks the view's other gestures.
        state = .failed
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
