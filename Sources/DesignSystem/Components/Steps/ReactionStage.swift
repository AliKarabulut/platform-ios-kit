import SwiftUI

/// Where a mascot's glasses are, so `ReactionStage` can sweep a glint across the lenses. Points
/// are fractions of the artwork's side, measured from its centre (−0.5…0.5; y grows downwards).
struct MascotLenses: Equatable {
    let centers: [CGPoint]
    let diameter: CGFloat
}

/// A small stage above a flow's primary action: the product's mascot breathing (and, with
/// `lenses`, a glint crossing its glasses every few seconds) beside a badge that names the current
/// step's answer. Whenever `reactionKey` changes (a new step, a new answer) the mascot squashes and
/// hops back up past its rest and two sparkles flash, so each choice gets a visible reply.
///
/// Decorative only: hidden from VoiceOver, and not drawn at accessibility text sizes (the room is
/// the step's). Under Reduce Motion the artwork stands still and nothing reacts.
struct ReactionStage<Artwork: View>: View {
    let badgeIcon: String
    let badgeValue: String
    let reactionKey: String
    var lenses: MascotLenses?
    @ViewBuilder let artwork: () -> Artwork

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var isResponding = true
    @State private var showsSparkles = false
    @State private var responseTask: Task<Void, Never>?

    @ViewBuilder var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            EmptyView()
        } else {
            ZStack {
                Ellipse()
                    .fill(AppColor.accent.opacity(0.12))
                    .frame(width: compact ? 96 : 132, height: compact ? 18 : 24)
                    .blur(radius: compact ? 7 : 9)
                    .offset(y: compact ? 17 : 25)

                Group {
                    if StepMotion.isDecorativeMotionAllowed(reduceMotion: reduceMotion) {
                        MascotIdleMotion(lenses: lenses, artwork: artwork)
                    } else {
                        artwork()
                    }
                }
                .frame(width: mascotSize, height: mascotSize)
                .scaleEffect(x: isResponding ? 1 : 1.08, y: isResponding ? 1 : 0.84, anchor: .bottom)
                .rotationEffect(.degrees(isResponding ? 0 : -7), anchor: .bottom)
                .offset(y: isResponding ? 0 : 6)

                if !reduceMotion {
                    sparkles
                }

                badge
                    .offset(x: compact ? 45 : 58, y: compact ? -12 : -20)
                    .scaleEffect(isResponding ? 1 : 0.78, anchor: .bottomLeading)
                    .opacity(isResponding ? 1 : 0.35)
            }
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 56 : 82)
            .accessibilityHidden(true)
            .onAppear(perform: react)
            .onChange(of: reactionKey) { _ in react() }
            .onDisappear {
                responseTask?.cancel()
                responseTask = nil
            }
        }
    }

    private var badge: some View {
        HStack(spacing: 6) {
            Image(systemName: badgeIcon)
                .font(.system(size: compact ? 11 : 12, weight: .bold))
            Text(badgeValue)
                .font((compact ? Font.caption2 : Font.caption).weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(AppColor.accent)
        .padding(.horizontal, compact ? AppSpacing.two : AppSpacing.three)
        .frame(minHeight: compact ? 28 : 34)
        .background(AppColor.surfaceRaised, in: Capsule())
        .overlay { Capsule().stroke(AppColor.accent.opacity(0.42), lineWidth: 1) }
        .shadow(color: AppColor.accent.opacity(0.14), radius: 8, y: 3)
    }

    private var sparkles: some View {
        ZStack {
            Image(systemName: "sparkle")
                .font(.system(size: compact ? 9 : 12, weight: .bold))
                .offset(x: compact ? -35 : -47, y: compact ? -17 : -25)
            Image(systemName: "sparkles")
                .font(.system(size: compact ? 10 : 13, weight: .semibold))
                .offset(x: compact ? 30 : 41, y: compact ? 17 : 24)
        }
        .foregroundStyle(AppColor.accent)
        .scaleEffect(showsSparkles ? 1 : 0.35)
        .rotationEffect(.degrees(showsSparkles ? 0 : -18))
        .opacity(showsSparkles ? 0.9 : 0)
        .allowsHitTesting(false)
    }

    private var compact: Bool { verticalSizeClass == .compact }
    private var mascotSize: CGFloat { compact ? 50 : 70 }

    private func react() {
        responseTask?.cancel()
        guard StepMotion.isDecorativeMotionAllowed(reduceMotion: reduceMotion) else {
            isResponding = true
            showsSparkles = false
            responseTask = nil
            return
        }
        isResponding = false
        showsSparkles = false
        responseTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            // An under-damped spring: the mascot squashes, then springs up past its rest and settles,
            // so every answer gets a visible little hop.
            withAnimation(.spring(response: 0.42, dampingFraction: 0.5)) {
                isResponding = true
                showsSparkles = true
            }
            try? await Task.sleep(for: .milliseconds(620))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                showsSparkles = false
            }
        }
    }
}

/// Keeps the artwork intact and adds only subtle, code-driven life: a 2.6 s breath and, when the
/// lenses are known, a glint every 4.1 s.
private struct MascotIdleMotion<Artwork: View>: View {
    let lenses: MascotLenses?
    let artwork: () -> Artwork

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                let elapsed = context.date.timeIntervalSinceReferenceDate
                let breath = sin(elapsed * .pi * 2 / 2.6)
                let glintCycle = elapsed.truncatingRemainder(dividingBy: 4.1)
                let glintProgress = min(max((glintCycle - 1.35) / 0.62, 0), 1)
                let glintOpacity = glintCycle >= 1.35 && glintCycle <= 1.97 ? sin(glintProgress * .pi) * 0.52 : 0

                ZStack {
                    artwork()
                    if let lenses {
                        glint(lenses, side: side, progress: glintProgress, opacity: glintOpacity)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .scaleEffect(1 + max(0, breath) * 0.012, anchor: .bottom)
                .rotationEffect(.degrees(breath * 0.45), anchor: .bottom)
                .offset(y: breath * -0.8)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func glint(_ lenses: MascotLenses, side: CGFloat, progress: Double, opacity: Double) -> some View {
        let xs = lenses.centers.map(\.x)
        let startX = (xs.min() ?? 0) - lenses.diameter / 2
        let endX = (xs.max() ?? 0) + lenses.diameter / 2
        let y = lenses.centers.map(\.y).reduce(0, +) / CGFloat(max(lenses.centers.count, 1))
        return RoundedRectangle(cornerRadius: side * 0.025)
            .fill(LinearGradient(colors: [.clear, Color.white.opacity(0.95), .clear], startPoint: .top, endPoint: .bottom))
            .frame(width: side * 0.055, height: side * lenses.diameter * 1.2)
            .rotationEffect(.degrees(18))
            .offset(x: side * (startX + (endX - startX) * progress), y: side * y)
            .frame(width: side, height: side)
            .mask {
                ZStack {
                    ForEach(Array(lenses.centers.enumerated()), id: \.offset) { _, center in
                        Circle()
                            .frame(width: side * lenses.diameter, height: side * lenses.diameter)
                            .offset(x: side * center.x, y: side * center.y)
                    }
                }
                .frame(width: side, height: side)
            }
            .opacity(opacity)
    }
}
