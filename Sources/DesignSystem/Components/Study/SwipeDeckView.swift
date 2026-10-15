import SwiftUI

/// A request to throw the top card out as if swiped: the deck's buttons send one, a counter so the
/// same answer twice in a row is still a change.
struct SwipeFling: Equatable {
    private(set) var count = 0
    private(set) var isKnown = false

    mutating func request(_ known: Bool) {
        isKnown = known
        count += 1
    }
}

/// When a drag throws the card out, and which way.
nonisolated enum SwipeGesture {
    /// A drag this far (pt) throws the card out on release.
    static let triggerDistance: CGFloat = 64
    /// A flick: the drag's predicted end lies this far beyond where it was let go…
    static let flickVelocity: CGFloat = 225
    /// …after at least this much movement.
    static let flickDistance: CGFloat = 24

    /// The answer a released drag stands for: `true` for "know" (towards `forward`, +1 in a
    /// left-to-right layout and -1 in a right-to-left one), `false` for "don't know", `nil` when
    /// the card springs back.
    static func decision(translation: CGFloat, predictedEnd: CGFloat, forward: CGFloat) -> Bool? {
        let fast = abs(predictedEnd - translation) >= flickVelocity
        guard abs(translation) >= triggerDistance || (fast && abs(translation) >= flickDistance) else { return nil }
        return translation * forward > 0
    }
}

/// A swipe deck's look. The defaults are the platform's tokens; an app passes its own.
struct SwipeDeckStyle {
    var cornerRadius: CGFloat = 24
    var cornerStyle: RoundedCornerStyle = .circular
    var surface: Color = AppColor.surfaceRaised
    var border: Color?
    var borderWidth: CGFloat = 1
    var shadowColor: Color = Color(red: 0x1A / 255, green: 0x1A / 255, blue: 0x4D / 255).opacity(0.12)
    var shadowRadius: CGFloat = 12
    var shadowY: CGFloat = 8
    var horizontalPadding: CGFloat = AppSpacing.six
    var verticalPadding: CGFloat = AppSpacing.seven
    /// The card's share of the deck's width, and its tallest height.
    var widthFraction: CGFloat = 0.86
    var maximumHeight: CGFloat = 460
    var stampRole: AppType.Role = AppType.label
    var stampRadius: CGFloat = AppRadius.field
    var knownColor: Color = AppColor.success
    var unknownColor: Color = AppColor.danger
    var controlsTopPadding: CGFloat = AppSpacing.six
}

/// The deck's words: the stamps a drag shows and the card's spoken hint.
struct SwipeDeckText {
    let known: String
    let unknown: String
    /// VoiceOver's hint on the card ("tap to see the meaning").
    let revealHint: String
}

/// A named VoiceOver action on the card (the card speaks as one element, so a control inside its
/// face is reached through one of these).
struct SwipeDeckAccessibilityAction {
    let name: String
    let action: @MainActor () -> Void
}

/// What the deck's controls may do: throw the top card out as "know" or "don't know".
struct SwipeDeckControls {
    let answer: @MainActor (_ known: Bool) -> Void
}

/// A swipe study round: the current card on top of a fanned stack (the next card, then a blank),
/// turned over by a tap, dragged right for "know" and left for "don't know" (mirrored in a
/// right-to-left layout) with a stamp that grows with the drag, thrown out past the trigger distance
/// or with a flick, sprung back otherwise. The controls under the deck (`SwipeDeckButtons`, or the
/// app's own) throw the card out the same way, so every answer is reachable without a gesture.
///
/// `onAnswer` runs after the card has left; the deck waits for it, then springs the card back if
/// the caller is still showing the same item (the answer was not recorded). The caller moves on by
/// passing the next `item`.
struct SwipeDeckView<Item: Identifiable, Front: View, Back: View, Controls: View>: View {
    let item: Item
    let upcoming: Item?
    /// Cards left after the current one (the stack shows a blank under the next card from two).
    let remainingAfter: Int
    let text: SwipeDeckText
    var style = SwipeDeckStyle()
    let accessibilityLabel: (_ item: Item, _ revealed: Bool) -> String
    var accessibilityActions: [SwipeDeckAccessibilityAction] = []
    var onTurn: @MainActor () -> Void = {}
    var onFlingStart: @MainActor () -> Void = {}
    let onAnswer: @MainActor (_ known: Bool) async -> Void
    let front: (_ item: Item, _ isTurned: Bool) -> Front
    let back: (_ item: Item) -> Back
    let controls: (SwipeDeckControls) -> Controls

    @Environment(\.layoutDirection) private var layoutDirection
    @State private var leavingID: Item.ID?
    @State private var fling = SwipeFling()

    private var leaving: Bool { leavingID == item.id }

    var body: some View {
        VStack(spacing: AppSpacing.three) {
            GeometryReader { proxy in
                let width = proxy.size.width * style.widthFraction
                let height = min(proxy.size.height * 0.9, style.maximumHeight)
                ZStack {
                    ForEach(stack, id: \.key) { entry in
                        SwipeStackCard(role: entry.role, entering: entry.entering, style: style) {
                            if let card = entry.item { front(card, false) }
                        }
                    }
                    SwipeTopCard(
                        itemKey: "\(item.id)",
                        leaving: leaving,
                        forward: layoutDirection == .rightToLeft ? -1 : 1,
                        fling: fling,
                        text: text,
                        style: style,
                        widthFraction: style.widthFraction,
                        accessibilityLabel: { accessibilityLabel(item, $0) },
                        accessibilityActions: accessibilityActions,
                        onTurn: onTurn,
                        onFlingStart: {
                            onFlingStart()
                            leavingID = item.id
                        },
                        onExited: { isKnown in
                            AppHaptics.play(.medium)
                            Task {
                                await onAnswer(isKnown)
                                leavingID = nil
                            }
                        },
                        front: { front(item, $0) },
                        back: back(item)
                    )
                    .id("top-\(item.id)")
                }
                .frame(width: width, height: height)
                // Gestures and offsets stay in screen terms; RTL is applied through `forward` only.
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(minHeight: 0)

            controls(SwipeDeckControls { fling.request($0) })
                .padding(.top, style.controlsTopPadding)
        }
    }

    private var stack: [SwipeStackEntry<Item>] {
        var entries: [SwipeStackEntry<Item>] = []
        if !leaving {
            if let upcoming { entries.append(.init(key: "card-\(upcoming.id)", role: 1, item: upcoming, entering: false)) }
            if remainingAfter >= 2 { entries.append(.init(key: "blank-\(item.id)", role: 2, item: nil, entering: false)) }
        } else {
            if let upcoming { entries.append(.init(key: "card-\(upcoming.id)", role: 0, item: upcoming, entering: false)) }
            if remainingAfter >= 2 { entries.append(.init(key: "blank-\(item.id)", role: 1, item: nil, entering: false)) }
            if let upcoming, remainingAfter >= 3 {
                entries.append(.init(key: "blank-\(upcoming.id)", role: 2, item: nil, entering: true))
            }
        }
        return entries.sorted { $0.role > $1.role }
    }
}

/// The platform's controls for a swipe deck: "don't know" and "know" buttons and, optionally, the
/// round's tally under them.
struct SwipeDeckButtons: View {
    let knownTitle: String
    let unknownTitle: String
    var tally: String?
    let controls: SwipeDeckControls

    var body: some View {
        VStack(spacing: AppSpacing.three) {
            HStack(spacing: AppSpacing.three) {
                PrimaryButton(title: unknownTitle, systemImage: "xmark", variant: .danger) {
                    controls.answer(false)
                }
                .accessibilityIdentifier("study.swipe.unknown")
                PrimaryButton(title: knownTitle, systemImage: "checkmark", variant: .success) {
                    controls.answer(true)
                }
                .accessibilityIdentifier("study.swipe.known")
            }
            if let tally {
                Text(tally)
                    .appText(AppType.footnote)
                    .foregroundStyle(AppColor.textTertiary)
                    .multilineTextAlignment(.center)
            }
        }
    }
}

private struct SwipeStackEntry<Item> {
    let key: String
    let role: Int
    let item: Item?
    let entering: Bool
}

private struct SwipePose: Equatable {
    let rotate: Double
    let y: CGFloat
    let scale: CGFloat
    let surface: Double

    static func role(_ role: Int) -> SwipePose {
        switch role {
        case 0: SwipePose(rotate: 0, y: 0, scale: 1, surface: 1)
        case 1: SwipePose(rotate: -4, y: 16, scale: 0.98, surface: 0.8)
        default: SwipePose(rotate: 3, y: 30, scale: 0.96, surface: 0.6)
        }
    }

    static let entering = SwipePose(rotate: 6, y: 44, scale: 0.9, surface: 0)
}

private enum SwipeMetrics {
    static let outDuration = 0.22
    static let flipDuration = 0.32
    static let stackDuration = 0.32
}

private struct SwipeFace: ViewModifier {
    let style: SwipeDeckStyle

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: style.cornerRadius, style: style.cornerStyle)
        content
            .padding(.horizontal, style.horizontalPadding)
            .padding(.vertical, style.verticalPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The shadow goes on the background shape; on the content it would shadow the text too.
            .background {
                shape
                    .fill(style.surface)
                    .shadow(color: style.shadowColor, radius: style.shadowRadius, y: style.shadowY)
            }
            .overlay {
                if let border = style.border { shape.strokeBorder(border, lineWidth: style.borderWidth) }
            }
    }
}

/// `Animatable` so the face switch happens at the edge-on moment of the turn, not at its start.
private struct SwipeFlipFace: ViewModifier, Animatable {
    var angle: Double
    let isFront: Bool

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        let shown = isFront ? angle < 90 : angle >= 90
        content
            .rotation3DEffect(.degrees(isFront ? angle : angle + 180), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
    }
}

private struct SwipeStackCard<Content: View>: View {
    let role: Int
    let entering: Bool
    let style: SwipeDeckStyle
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pose: SwipePose?

    var body: some View {
        let current = pose ?? (entering ? .entering : .role(role))
        ZStack {
            content().opacity(current == .role(0) ? 1 : 0)
        }
        .modifier(SwipeFace(style: style))
        .opacity(current.surface)
        .scaleEffect(current.scale)
        .rotationEffect(.degrees(current.rotate))
        .offset(y: current.y)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { move(to: role) }
        .onChange(of: role) { move(to: $0) }
    }

    private func move(to role: Int) {
        if pose == nil { pose = entering ? .entering : .role(role) }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: SwipeMetrics.stackDuration)) {
            pose = .role(role)
        }
    }
}

private struct SwipeTopCard<Front: View, Back: View>: View {
    let itemKey: String
    let leaving: Bool
    let forward: CGFloat
    let fling: SwipeFling
    let text: SwipeDeckText
    let style: SwipeDeckStyle
    let widthFraction: CGFloat
    let accessibilityLabel: (_ revealed: Bool) -> String
    let accessibilityActions: [SwipeDeckAccessibilityAction]
    let onTurn: @MainActor () -> Void
    let onFlingStart: @MainActor () -> Void
    let onExited: @MainActor (_ isKnown: Bool) -> Void
    let front: (_ isTurned: Bool) -> Front
    let back: Back

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var translation: CGSize = .zero
    @State private var locked = false
    @State private var revealed = false
    @State private var turnedHere = false
    @State private var flip: Double = 0
    @State private var wasLeaving = false

    var body: some View {
        GeometryReader { proxy in
            let exitDistance = max(proxy.size.width * 1.2 / widthFraction, 480)
            ZStack {
                front(turnedHere)
                    .modifier(SwipeFace(style: style))
                    .modifier(SwipeFlipFace(angle: flip, isFront: true))
                back
                    .modifier(SwipeFace(style: style))
                    .modifier(SwipeFlipFace(angle: flip, isFront: false))
                stamps
            }
            .contentShape(RoundedRectangle(cornerRadius: style.cornerRadius, style: style.cornerStyle))
            .onTapGesture { if !locked { turn() } }
            .gesture(drag(exitDistance: exitDistance))
            .rotationEffect(.degrees(Double(max(-8, min(8, translation.width / 260 * 8)))))
            .offset(translation)
            .opacity(1 - 0.8 * min(1, abs(translation.width) / exitDistance))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel(revealed))
            .accessibilityHint(text.revealHint)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { turn() }
            .modifier(SwipeNamedActions(actions: accessibilityActions))
            .accessibilityIdentifier("study.swipe.card")
            .onChange(of: fling) { request in
                guard !locked else { return }
                locked = true
                throwOut(isKnown: request.isKnown, endY: 0, exitDistance: exitDistance)
            }
        }
        .onChange(of: leaving) { isLeaving in
            if isLeaving {
                wasLeaving = true
                return
            }
            guard wasLeaving else { return }
            wasLeaving = false
            withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) { translation = .zero }
            locked = false
        }
    }

    private var stamps: some View {
        let progress = translation.width * forward / SwipeGesture.triggerDistance
        let knownStamp = stamp(text.known, color: style.knownColor, rotation: 8)
            .opacity(Double(max(0, min(1, progress))))
        let unknownStamp = stamp(text.unknown, color: style.unknownColor, rotation: -8)
            .opacity(Double(max(0, min(1, -progress))))
        return HStack(alignment: .top) {
            if forward > 0 { unknownStamp } else { knownStamp }
            Spacer()
            if forward > 0 { knownStamp } else { unknownStamp }
        }
        .padding(.horizontal, 24)
        .padding(.top, 30)
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }

    private func stamp(_ title: String, color: Color, rotation: Double) -> some View {
        Text(title)
            .appText(style.stampRole)
            .foregroundStyle(color)
            .padding(AppSpacing.two)
            .overlay(RoundedRectangle(cornerRadius: style.stampRadius).stroke(color, lineWidth: 2))
            .rotationEffect(.degrees(rotation))
    }

    private func drag(exitDistance: CGFloat) -> some Gesture {
        // Global space: in the card's own space the drag would fight the offset and tilt it drives.
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                guard !locked else { return }
                translation = value.translation
            }
            .onEnded { value in
                guard !locked else { return }
                if let isKnown = SwipeGesture.decision(
                    translation: value.translation.width,
                    predictedEnd: value.predictedEndTranslation.width,
                    forward: forward
                ) {
                    locked = true
                    let endY = value.translation.height + (value.predictedEndTranslation.height - value.translation.height) * 0.32
                    throwOut(isKnown: isKnown, endY: endY, exitDistance: exitDistance)
                } else {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) { translation = .zero }
                }
            }
    }

    private func throwOut(isKnown: Bool, endY: CGFloat, exitDistance: CGFloat) {
        onFlingStart()
        let target = CGSize(width: (isKnown ? exitDistance : -exitDistance) * forward, height: endY)
        withAnimation(.easeInOut(duration: SwipeMetrics.outDuration)) { translation = target }
        Task {
            try? await Task.sleep(for: .seconds(SwipeMetrics.outDuration))
            onExited(isKnown)
        }
    }

    private func turn() {
        onTurn()
        turnedHere = true
        revealed.toggle()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: SwipeMetrics.flipDuration)) {
            flip = revealed ? 180 : 0
        }
    }
}

private struct SwipeNamedActions: ViewModifier {
    let actions: [SwipeDeckAccessibilityAction]

    func body(content: Content) -> some View {
        actions.reduce(AnyView(content)) { view, action in
            AnyView(view.accessibilityAction(named: action.name) { action.action() })
        }
    }
}
