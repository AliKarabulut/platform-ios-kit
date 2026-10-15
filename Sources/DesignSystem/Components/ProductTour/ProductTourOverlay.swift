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
    var tryIt: String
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

    func update(hole: CGRect?, blocksOutsideHole: Bool) {
        isActive = true
        self.hole = hole
        self.blocksOutsideHole = blocksOutsideHole
    }

    func updateBubble(_ frame: CGRect?) {
        bubble = frame
    }

    func reset() {
        isActive = false
        bubble = nil
        hole = nil
        blocksOutsideHole = false
    }

    func capturesTouch(at point: CGPoint) -> Bool {
        guard isActive else { return false }
        if let bubble, bubble.contains(point) { return true }
        guard blocksOutsideHole else { return false }
        if let hole, hole.contains(point) { return false }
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

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let size = CGSize(
                width: proxy.size.width + insets.leading + insets.trailing,
                height: proxy.size.height + insets.top + insets.bottom
            )
            ZStack(alignment: .topLeading) {
                if let running = controller.running {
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
    static let measureEvery: Duration = .milliseconds(250)
    static let optionalGrace: Duration = .milliseconds(500)
}

private enum BubbleMetrics {
    static let maxWidth: CGFloat = 420
    static let estimatedHeight: CGFloat = 180
    static let mascotSize: CGFloat = 44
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
    @State private var keptHole: TourHole?

    private var step: ProductTourStep<Event> { running.step }

    var body: some View {
        let frame = measured?.step == step.key ? measured?.frame : nil
        let measuredHole = frame.map(TourHole.init)
        let settles = step.settlesInSheet
        let hole = measuredHole ?? (step.target != nil && !settles ? keptHole : nil)

        ZStack(alignment: .topLeading) {
            if step.target == nil || hole != nil {
                let _ = hitRegions.update(hole: hole?.rect, blocksOutsideHole: step.dims)
                spotlight(hole: hole, settles: settles)
                hintLayer
                bubbleLayer(hole: hole, settles: settles)
                    .id(step.key)
                    .transition(.opacity.animation(TourTiming.fade))
            } else {
                let _ = hitRegions.update(hole: nil, blocksOutsideHole: false)
                let _ = hitRegions.updateBubble(nil)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .task(id: step.key) { await trackTarget(of: step) }
        .task(id: step.key) { await trackHint(of: step) }
        .onChange(of: step.key) { _ in
            UIAccessibility.post(notification: .layoutChanged, argument: nil)
        }
    }

    // MARK: Dimming

    @ViewBuilder
    private func spotlight(hole: TourHole?, settles: Bool) -> some View {
        if step.dims, let hole {
            TourSpotlight(hole: hole, size: size, dim: appearance.dim, ring: appearance.accent, animates: !settles)
                .id(settles ? "settled-\(step.key)" : "spotlight")
                .transition(settles ? .opacity.animation(TourTiming.fade) : .identity)
        } else if step.dims {
            appearance.dim
                .frame(width: size.width, height: size.height)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var hintLayer: some View {
        if let gesture = step.hint, hint?.step == step.key, let frame = hint?.frame {
            switch gesture {
            case .doubleTap:
                ProductTourTapHint(frame: frame, color: appearance.accent)
            case .pressDrag:
                ProductTourPressDragHint(frame: frame, color: appearance.accent)
            }
        }
    }

    // MARK: Bubble

    private func bubbleLayer(hole: TourHole?, settles: Bool) -> some View {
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
            top = safeAreaTop + AppSpacing.two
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
            Button(strings.tryIt) {
                AppHaptics.play(.selection)
                targets.tryIt(target)
            }
            .buttonStyle(TourPrimaryButtonStyle(fill: appearance.accent, ink: appearance.accentInk))
        } else {
            Text(strings.tryIt)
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
        if let frame {
            let next = TourHole(frame)
            if keptHole != next { keptHole = next }
        }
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

    private func trackHint(of step: ProductTourStep<Event>) async {
        guard let target = step.hint?.target else { return }
        let key = step.key
        let tracker = SettleTracker()
        defer { tracker.stop() }
        let measure: @MainActor () async -> Void = {
            let frame = await targets.measure(target)
            guard tracker.isActive else { return }
            if hint?.step != key || hint?.frame != frame { hint = (key, frame) }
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
