import SwiftUI
import UIKit

@MainActor
protocol ProductTourSheetMonitor: AnyObject {
    var isSheetSettled: Bool { get }
    func observeSheetMotion(_ listener: @escaping @MainActor () -> Void) -> ProductTourRegistration
}

struct ProductTourStrings {
    var title: @MainActor (_ stepKey: String) -> String
    var body: @MainActor (_ stepKey: String) -> String
    var progress: @MainActor (_ current: Int, _ total: Int) -> String
    var skip: String
    var next: String
    var finish: String
    var tryIt: @MainActor (_ stepKey: String) -> String
}

struct ProductTourAppearance {
    var accent: Color = AppColor.accent
    var accentInk: Color = AppColor.accentInk
    var surface: Color = AppColor.surface
    var text: Color = AppColor.text
    var secondaryText: Color = AppColor.textSecondary
    var tertiaryText: Color = AppColor.textTertiary
    var mascot: Image?
    var dim: Color = .black.opacity(0.55)
    var shadow: Color = Color(red: 0x5B / 255, green: 0x5B / 255, blue: 0xD6 / 255).opacity(0.34)
}

/// Read by `ProductTourWindow.hitTest`: SwiftUI draws the layer inside one hosting view, so the
/// window has to decide itself which touches the tour takes.
@MainActor
final class ProductTourHitRegions {
    static let shared = ProductTourHitRegions()

    private(set) var isActive = false
    private(set) var bubble: CGRect?
    private(set) var hole: CGRect?
    private(set) var blocksOutsideHole = false
    private(set) var allowedHoles: [CGRect] = []
    private(set) var blocksUnderlyingContent = false

    func update(hole: CGRect?, blocksOutsideHole: Bool) {
        isActive = true
        self.hole = hole
        self.blocksOutsideHole = blocksOutsideHole
        allowedHoles = hole.map { [$0] } ?? []
        blocksUnderlyingContent = blocksOutsideHole
    }

    func update(allowedHoles: [CGRect], blocksUnderlyingContent: Bool) {
        isActive = true
        hole = allowedHoles.first
        blocksOutsideHole = blocksUnderlyingContent
        self.allowedHoles = allowedHoles
        self.blocksUnderlyingContent = blocksUnderlyingContent
    }

    func blockAll() {
        update(allowedHoles: [], blocksUnderlyingContent: true)
    }

    func updateBubble(_ frame: CGRect?) {
        bubble = frame
    }

    func reset() {
        isActive = false
        bubble = nil
        hole = nil
        blocksOutsideHole = false
        allowedHoles = []
        blocksUnderlyingContent = false
    }

    func capturesTouch(at point: CGPoint) -> Bool {
        guard isActive else { return false }
        if let bubble, bubble.contains(point) { return true }
        guard blocksUnderlyingContent else { return false }
        if allowedHoles.contains(where: { $0.contains(point) }) { return false }
        return true
    }
}

/// Drawn in `ProductTourWindow`; everything is placed in window coordinates.
struct ProductTourOverlay<Event: Sendable>: View {
    @ObservedObject var controller: ProductTourController<Event>
    let strings: ProductTourStrings
    var appearance = ProductTourAppearance()
    var layoutDirection: LayoutDirection = .leftToRight
    var targets: ProductTourTargets = .shared
    var sheets: (any ProductTourSheetMonitor)?
    var hitRegions: ProductTourHitRegions = .shared
    var blocksAllTouches = false

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let size = CGSize(
                width: proxy.size.width + insets.leading + insets.trailing,
                height: proxy.size.height + insets.top + insets.bottom
            )
            ZStack(alignment: .topLeading) {
                if let running = controller.running, !controller.isSuspended {
                    RunningProductTour(
                        controller: controller,
                        running: running,
                        size: size,
                        safeAreaTop: insets.top,
                        strings: strings,
                        appearance: appearance,
                        bubbleDirection: layoutDirection,
                        targets: targets,
                        sheets: sheets,
                        hitRegions: hitRegions
                    )
                } else if controller.running != nil || blocksAllTouches {
                    let _ = hitRegions.blockAll()
                    let _ = hitRegions.updateBubble(nil)
                } else {
                    let _ = hitRegions.reset()
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .ignoresSafeArea()
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct TourHole: Equatable {
    static let padding: CGFloat = 6

    var rect: CGRect
    var radius: CGFloat

    init(_ frame: ProductTourFrame) {
        let inner = min(frame.radius, min(frame.rect.width, frame.rect.height) / 2)
        rect = frame.rect.insetBy(dx: -Self.padding, dy: -Self.padding)
        radius = inner + Self.padding
    }
}

private enum TourTiming {
    static let move: TimeInterval = 0.26
    static let moveAnimation = Animation.timingCurve(0.455, 0.03, 0.515, 0.955, duration: move)
    static let fade = Animation.easeInOut(duration: move)
    static let revealFade = Animation.easeInOut(duration: 0.3)
    static let measureEvery: Duration = .milliseconds(250)
    static let optionalGrace: Duration = .milliseconds(500)
}

private enum BubbleMetrics {
    static let maxWidth: CGFloat = 420
    static let estimatedHeight: CGFloat = 200
    static let mascotSize: CGFloat = 44
}

nonisolated enum ProductTourBubblePlacement {
    static func undimmedTop(
        hint: CGRect,
        canvasHeight: CGFloat,
        safeAreaTop: CGFloat,
        estimatedHeight: CGFloat,
        spacing: CGFloat
    ) -> CGFloat {
        let minimumTop = safeAreaTop + spacing
        let maximumTop = max(minimumTop, canvasHeight - estimatedHeight - spacing)
        let below = hint.maxY + spacing
        if below <= maximumTop { return below }

        let above = hint.minY - spacing - estimatedHeight
        return min(max(above, minimumTop), maximumTop)
    }
}

private struct RunningProductTour<Event: Sendable>: View {
    let controller: ProductTourController<Event>
    let running: ProductTourController<Event>.Running
    let size: CGSize
    let safeAreaTop: CGFloat
    let strings: ProductTourStrings
    let appearance: ProductTourAppearance
    let bubbleDirection: LayoutDirection
    let targets: ProductTourTargets
    let sheets: (any ProductTourSheetMonitor)?
    let hitRegions: ProductTourHitRegions

    @State private var measured: (step: String, frame: ProductTourFrame?)?
    @State private var hint: (step: String, frame: ProductTourFrame?)?
    @State private var bubbleHint: (step: String, frame: ProductTourFrame)?
    @State private var followUpHint: (step: String, frame: ProductTourFrame?)?
    @State private var interactionFrames: (step: String, frames: [ProductTourFrame])?

    private var step: ProductTourStep<Event> { running.step }

    var body: some View {
        let frame = measured?.step == step.key ? measured?.frame : nil
        let measuredHole = frame.map(TourHole.init)
        let settles = step.settlesInSheet
        let hole = measuredHole
        let primaryHintFrame = hint?.step == step.key ? hint?.frame : nil
        let secondaryHintFrame = followUpHint?.step == step.key ? followUpHint?.frame : nil
        let activeHintFrame = secondaryHintFrame ?? primaryHintFrame
        let activeGesture = secondaryHintFrame == nil ? step.hint : step.followUpHint
        let bubbleHintFrame = bubbleHint?.step == step.key ? bubbleHint?.frame : activeHintFrame
        let extras = interactionFrames?.step == step.key ? interactionFrames?.frames ?? [] : []
        let allowedFrames = [frame, activeHintFrame].compactMap { $0 } + extras
        let allowedHoles = step.waitsForNext ? [] : allowedFrames.map { TourHole($0).rect }

        ZStack(alignment: .topLeading) {
            if step.target == nil || hole != nil {
                let _ = hitRegions.update(allowedHoles: allowedHoles, blocksUnderlyingContent: true)
                spotlight(hole: hole, settles: settles)
                hintLayer(gesture: activeGesture, frame: activeHintFrame)
                bubbleLayer(
                    hole: hole,
                    hintFrame: bubbleHintFrame?.rect,
                    hasGestureHint: activeGesture != nil,
                    settles: settles
                )
                    .id(step.key)
                    .transition(.opacity.animation(TourTiming.fade))
            } else {
                let _ = hitRegions.blockAll()
                let _ = hitRegions.updateBubble(nil)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .task(id: step.key) { await trackTarget(of: step) }
        .task(id: step.key) { await trackHint(step.hint, of: step, slot: .primary) }
        .task(id: step.key) { await trackHint(step.followUpHint, of: step, slot: .followUp) }
        .task(id: step.key) { await trackInteractionTargets(of: step) }
        .onChange(of: step.key) { _ in
            UIAccessibility.post(notification: .layoutChanged, argument: nil)
        }
    }

    // MARK: Dimming

    @ViewBuilder
    private func spotlight(hole: TourHole?, settles: Bool) -> some View {
        if step.dims, let hole {
            let revealsAfterScroll = step.reveals
            if revealsAfterScroll {
                RevealedTourSpotlight(
                    hole: hole,
                    size: size,
                    dim: appearance.dim,
                    ring: appearance.accent
                )
                .id("revealed-\(step.key)")
            } else {
                TourSpotlight(
                    hole: hole,
                    size: size,
                    dim: appearance.dim,
                    ring: appearance.accent,
                    animates: !settles
                )
                .id(settles ? "settled-\(step.key)" : "spotlight")
                .transition(settles ? .opacity.animation(TourTiming.fade) : .identity)
            }
        } else if step.dims {
            appearance.dim
                .frame(width: size.width, height: size.height)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func hintLayer(
        gesture: ProductTourStep<Event>.Hint?,
        frame: ProductTourFrame?
    ) -> some View {
        if let gesture, let frame {
            switch gesture {
            case .tap:
                ProductTourSingleTapHint(frame: frame, color: appearance.accent)
            case .doubleTap:
                ProductTourTapHint(frame: frame, color: appearance.accent)
            case .pressDrag:
                ProductTourPressDragHint(frame: frame, color: appearance.accent)
            }
        }
    }

    // MARK: Bubble

    private func bubbleLayer(
        hole: TourHole?,
        hintFrame: CGRect?,
        hasGestureHint: Bool,
        settles: Bool
    ) -> some View {
        let width = min(size.width - AppSpacing.four * 2, BubbleMetrics.maxWidth)
        let above: Bool = {
            guard let hole else { return false }
            return settles
                ? hole.rect.minY - safeAreaTop >= BubbleMetrics.estimatedHeight
                : hole.rect.midY >= size.height / 2
        }()
        let alignment: Alignment
        var top: CGFloat = 0
        var bottom: CGFloat = 0
        if !step.dims {
            alignment = .top
            if let hintFrame {
                top = ProductTourBubblePlacement.undimmedTop(
                    hint: hintFrame,
                    canvasHeight: size.height,
                    safeAreaTop: safeAreaTop,
                    estimatedHeight: BubbleMetrics.estimatedHeight,
                    spacing: AppSpacing.three + (hasGestureHint ? AppSpacing.six : 0)
                )
            } else {
                top = safeAreaTop + AppSpacing.two
            }
        } else if let hole {
            if above {
                alignment = .bottom
                bottom = size.height - hole.rect.minY + AppSpacing.three
            } else {
                alignment = .top
                top = hole.rect.maxY + AppSpacing.three
            }
        } else {
            alignment = .center
        }

        return bubble
            .frame(width: width)
            .background {
                GeometryReader { proxy in
                    let frame = proxy.frame(in: .global)
                    Color.clear
                        .onAppear { hitRegions.updateBubble(frame) }
                        .onChange(of: frame) { hitRegions.updateBubble($0) }
                }
            }
            .padding(.top, top)
            .padding(.bottom, bottom)
            .frame(width: size.width, height: size.height, alignment: alignment)
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: AppSpacing.two) {
            HStack(spacing: AppSpacing.three) {
                if let mascot = appearance.mascot {
                    mascot
                        .resizable()
                        .scaledToFit()
                        .frame(width: BubbleMetrics.mascotSize, height: BubbleMetrics.mascotSize)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(strings.progress(running.index + 1, running.total))
                        .appText(AppType.caption)
                        .foregroundStyle(appearance.tertiaryText)
                    Text(strings.title(step.key))
                        .appText(AppType.headline)
                        .foregroundStyle(appearance.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(strings.body(step.key))
                .appText(AppType.subhead, lineHeight: 21)
                .foregroundStyle(appearance.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: AppSpacing.three) {
                Button {
                    AppHaptics.play(.light)
                    controller.skip()
                } label: {
                    Text(strings.skip)
                        .appText(AppType.subhead)
                        .foregroundStyle(appearance.tertiaryText)
                        .padding(AppSpacing.two)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(-AppSpacing.two)
                Spacer(minLength: 0)
                primaryAction
            }
            .padding(.top, AppSpacing.two)
        }
        .padding(AppSpacing.four)
        .background(appearance.surface, in: RoundedRectangle(cornerRadius: AppRadius.cardLarge, style: .continuous))
        .shadow(color: appearance.shadow, radius: 24, y: 8)
        .environment(\.layoutDirection, bubbleDirection)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    @ViewBuilder
    private var primaryAction: some View {
        if step.waitsForNext {
            Button(running.isLast ? strings.finish : strings.next) {
                AppHaptics.play(.selection)
                controller.next()
            }
            .buttonStyle(TourPrimaryButtonStyle(fill: appearance.accent, ink: appearance.accentInk))
        } else if let target = step.target, targets.hasAction(target) {
            Button(strings.tryIt(step.key)) {
                AppHaptics.play(.selection)
                targets.tryIt(target)
            }
            .buttonStyle(TourPrimaryButtonStyle(fill: appearance.accent, ink: appearance.accentInk))
        } else {
            Text(strings.tryIt(step.key))
                .appText(AppType.footnote, weight: .semibold)
                .foregroundStyle(appearance.tertiaryText)
        }
    }

    // MARK: Measuring

    private func publish(_ frame: ProductTourFrame?, for key: String) {
        if let measured, measured.step == key {
            switch (measured.frame, frame) {
            case (nil, nil): return
            case let (current?, next?) where current.isClose(to: next): return
            default: break
            }
        }
        measured = (key, frame)
    }

    private func trackTarget(of step: ProductTourStep<Event>) async {
        guard let target = step.target else { return }
        let key = step.key
        let tracker = SettleTracker()
        defer { tracker.stop() }

        let measure: @MainActor () async -> Void = {
            let next = await targets.measure(target)
            guard tracker.isActive else { return }
            guard step.settlesInSheet else {
                publish(next, for: key)
                return
            }
            let after = ProductTourSettleGate.observe(tracker.gate, .init(
                now: Date().timeIntervalSinceReferenceDate,
                frame: next,
                sheetSettled: sheets?.isSheetSettled ?? true,
                targetReady: targets.isReady(target)
            ))
            guard after != tracker.gate else { return }
            tracker.gate = after
            if let frame = after.shownFrame { publish(frame, for: key) }
        }

        if step.reveals { await targets.reveal(target) }
        guard !Task.isCancelled else { return }

        if step.settlesInSheet {
            tracker.registrations.append(targets.observeReadiness { id in
                guard id == target else { return }
                Task { await measure() }
            })
            if let sheets {
                tracker.registrations.append(sheets.observeSheetMotion { Task { await measure() } })
            }
        }
        if step.isOptional {
            tracker.optionalCheck = Task { @MainActor in
                try? await Task.sleep(for: TourTiming.optionalGrace)
                guard tracker.isActive else { return }
                let frame = await targets.measure(target)
                guard tracker.isActive, frame == nil, controller.running?.step.key == key else { return }
                controller.next()
            }
        }

        while !Task.isCancelled {
            await measure()
            try? await Task.sleep(for: TourTiming.measureEvery)
        }
    }

    private enum HintSlot {
        case primary
        case followUp
    }

    private func trackHint(
        _ gesture: ProductTourStep<Event>.Hint?,
        of step: ProductTourStep<Event>,
        slot: HintSlot
    ) async {
        guard let target = gesture?.target else { return }
        let key = step.key
        let tracker = SettleTracker()
        defer { tracker.stop() }
        let measure: @MainActor () async -> Void = {
            let frame = await targets.measure(target)
            guard tracker.isActive else { return }
            switch slot {
            case .primary:
                if let frame { bubbleHint = (key, frame) }
                if hint?.step != key || hint?.frame != frame { hint = (key, frame) }
            case .followUp:
                if followUpHint?.step != key || followUpHint?.frame != frame {
                    followUpHint = (key, frame)
                }
            }
        }
        tracker.registrations.append(targets.observeReadiness { id in
            guard id == target else { return }
            Task { await measure() }
        })
        while !Task.isCancelled {
            await measure()
            try? await Task.sleep(for: TourTiming.measureEvery)
        }
    }

    private func trackInteractionTargets(of step: ProductTourStep<Event>) async {
        guard !step.interactionTargets.isEmpty else { return }
        let key = step.key
        let tracker = SettleTracker()
        defer { tracker.stop() }
        let measure: @MainActor () async -> Void = {
            var frames: [ProductTourFrame] = []
            for target in step.interactionTargets {
                if let frame = await targets.measure(target) { frames.append(frame) }
            }
            guard tracker.isActive else { return }
            let current = interactionFrames?.step == key ? interactionFrames?.frames ?? [] : []
            guard !Self.frames(current, areCloseTo: frames) else { return }
            interactionFrames = (key, frames)
        }
        let targetSet = Set(step.interactionTargets)
        tracker.registrations.append(targets.observeReadiness { id in
            guard targetSet.contains(id) else { return }
            Task { await measure() }
        })
        while !Task.isCancelled {
            await measure()
            try? await Task.sleep(for: TourTiming.measureEvery)
        }
    }

    private static func frames(_ lhs: [ProductTourFrame], areCloseTo rhs: [ProductTourFrame]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { $0.isClose(to: $1) }
    }
}

@MainActor
private final class SettleTracker {
    var gate = ProductTourSettleGate.State.start
    var registrations: [ProductTourRegistration] = []
    var optionalCheck: Task<Void, Never>?
    private(set) var isActive = true

    func stop() {
        isActive = false
        registrations.forEach { $0.cancel() }
        registrations.removeAll()
        optionalCheck?.cancel()
    }
}

private struct TourSpotlight: View {
    let hole: TourHole
    let size: CGSize
    let dim: Color
    let ring: Color
    let animates: Bool

    private static let ringWidth: CGFloat = 2

    var body: some View {
        ZStack(alignment: .topLeading) {
            TourDimShape(hole: hole.rect, radius: hole.radius)
                .fill(dim, style: FillStyle(eoFill: true))
            RoundedRectangle(cornerRadius: hole.radius, style: .circular)
                .strokeBorder(ring, lineWidth: Self.ringWidth)
                .frame(width: hole.rect.width, height: hole.rect.height)
                .offset(x: hole.rect.minX, y: hole.rect.minY)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(animates ? TourTiming.moveAnimation : nil, value: hole)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct RevealedTourSpotlight: View {
    let hole: TourHole
    let size: CGSize
    let dim: Color
    let ring: Color

    @State private var isVisible = false

    var body: some View {
        TourSpotlight(hole: hole, size: size, dim: dim, ring: ring, animates: false)
            .opacity(isVisible ? 1 : 0)
            .animation(TourTiming.revealFade, value: isVisible)
            .onAppear { isVisible = true }
    }
}

private nonisolated struct TourDimShape: Shape {
    var hole: CGRect
    var radius: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>> {
        get {
            AnimatablePair(
                AnimatablePair(hole.minX, hole.minY),
                AnimatablePair(AnimatablePair(hole.width, hole.height), radius)
            )
        }
        set {
            hole = CGRect(
                x: newValue.first.first,
                y: newValue.first.second,
                width: newValue.second.first.first,
                height: newValue.second.first.second
            )
            radius = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        let corner = min(radius, hole.width / 2, hole.height / 2)
        path.addRoundedRect(in: hole, cornerSize: CGSize(width: corner, height: corner), style: .circular)
        return path
    }
}

private struct TourPrimaryButtonStyle: ButtonStyle {
    let fill: Color
    let ink: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .appText(AppType.subhead, weight: .semibold)
            .foregroundStyle(ink)
            .lineLimit(1)
            .padding(.horizontal, AppSpacing.four)
            .frame(minWidth: 96, minHeight: 40)
            .background(fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}
