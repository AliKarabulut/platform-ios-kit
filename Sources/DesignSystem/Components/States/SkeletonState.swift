import SwiftUI
import UIKit

struct SkeletonPulse<Content: View>: View {
    let accessibilityLabel: String
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDimmed = false

    var body: some View {
        content()
            .opacity(isDimmed ? 0.48 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.72).repeatForever(autoreverses: true)) {
                    isDimmed = true
                }
            }
            .skeletonGracePeriod()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

struct SkeletonState: View {
    enum Variant {
        case list
        case detail
        case compact
    }

    var variant: Variant = .list
    let accessibilityLabel: String

    private let thumbnailWidth = CoverSize.small.rawValue

    var body: some View {
        SkeletonPulse(accessibilityLabel: accessibilityLabel) {
            GeometryReader { proxy in
                let width = proxy.size.width
                VStack(alignment: .leading, spacing: AppSpacing.four) {
                    SkeletonBlock(width: width * 0.42, height: 24, cornerRadius: AppRadius.field)
                    if variant != .compact {
                        SkeletonBlock(
                            height: variant == .detail ? 210 : 132,
                            cornerRadius: variant == .detail ? AppRadius.cardLarge : AppRadius.card
                        )
                    }
                    ForEach(0 ..< rowCount, id: \.self) { _ in
                        HStack(spacing: AppSpacing.three) {
                            SkeletonBlock(
                                width: thumbnailWidth,
                                height: CoverGeometry.dimensions(size: .small)?.height ?? 84,
                                cornerRadius: CoverGeometry.radius(width: thumbnailWidth)
                            )
                            let copyWidth = max(0, width - thumbnailWidth - AppSpacing.three)
                            VStack(alignment: .leading, spacing: AppSpacing.two) {
                                SkeletonBlock(width: copyWidth * 0.86, height: 14, cornerRadius: 7)
                                SkeletonBlock(width: copyWidth * 0.54, height: 11, cornerRadius: 5.5)
                            }
                        }
                        .frame(minHeight: 68)
                    }
                }
            }
            .frame(height: contentHeight)
            .frame(minHeight: variant == .compact ? 180 : 340, alignment: .top)
        }
    }

    private var rowCount: Int {
        variant == .compact ? 2 : 3
    }

    private var contentHeight: CGFloat {
        let rowHeight = max(68, CoverGeometry.dimensions(size: .small)?.height ?? 84)
        var blocks: [CGFloat] = [24]
        if variant != .compact {
            blocks.append(variant == .detail ? 210 : 132)
        }
        blocks.append(contentsOf: Array(repeating: rowHeight, count: rowCount))
        return blocks.reduce(0, +) + CGFloat(blocks.count - 1) * AppSpacing.four
    }
}

struct SkeletonBlock: View {
    @Environment(\.isSkeletonMask) private var isMask
    var width: CGFloat?
    let height: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(isMask ? Color.white : AppColor.fillSecondary)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .frame(width: width, height: height)
    }
}

/// A load that finishes quickly never shows its skeleton: it fades in only once the wait has
/// lasted long enough to be noticed, so a cached screen doesn't flash grey placeholders for a
/// frame or two on the way in.
private struct SkeletonGracePeriod: ViewModifier {
    static let delay: Duration = .milliseconds(200)
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .task {
                try? await Task.sleep(for: Self.delay)
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.18)) { isVisible = true }
            }
    }
}

extension View {
    func skeletonGracePeriod() -> some View {
        modifier(SkeletonGracePeriod())
    }
}

/// Immediate placeholders for a page transition. A shared light band crosses only the supplied
/// placeholder shapes; the base stays visible even before the first animation frame.
struct SkeletonShimmer<Content: View>: View {
    let accessibilityLabel: String
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var isVisible = false

    private var animates: Bool {
        isVisible && scenePhase == .active && !reduceMotion && UIView.areAnimationsEnabled
    }

    var body: some View {
        content()
            .overlay {
                if animates {
                    GeometryReader { proxy in
                        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                            let cycle = context.date.timeIntervalSinceReferenceDate
                                .truncatingRemainder(dividingBy: 1.5) / 1.5
                            let progress = layoutDirection == .rightToLeft ? 1 - cycle : cycle
                            let bandWidth = proxy.size.width * 0.7
                            LinearGradient(
                                colors: [.clear, .white.opacity(colorScheme == .dark ? 0.22 : 0.65), .clear],
                                startPoint: .leading, endPoint: .trailing
                            )
                            .frame(width: bandWidth, height: proxy.size.height)
                            .offset(x: (proxy.size.width + bandWidth) * progress - bandWidth)
                        }
                    }
                    .mask(content().environment(\.isSkeletonMask, true))
                    .accessibilityHidden(true)
                }
            }
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// A text-sized placeholder with a bounded fractional width and the host's actual type role.
struct SkeletonTextLine: View {
    var widthFraction: CGFloat = 1
    var role: AppType.Role = AppType.body
    var alignment: Alignment = .leading
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let height = role.lineHeight * AppType.scale(for: dynamicTypeSize, textStyle: role.textStyle)
        GeometryReader { proxy in
            SkeletonBlock(
                width: proxy.size.width * min(1, max(0, widthFraction)),
                height: height, cornerRadius: min(6, height / 2)
            )
            .frame(maxWidth: .infinity, alignment: alignment)
        }
        .frame(height: height)
    }
}

/// An opaque mask keeps the shimmer legible even when the host's placeholder fill is translucent.
/// Aspect-ratio artwork placeholders can use this shape without a fixed block height.
struct SkeletonShape: View {
    let cornerRadius: CGFloat
    @Environment(\.isSkeletonMask) private var isMask

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(isMask ? Color.white : AppColor.fillSecondary)
    }
}

private struct SkeletonMaskKey: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    var isSkeletonMask: Bool {
        get { self[SkeletonMaskKey.self] }
        set { self[SkeletonMaskKey.self] = newValue }
    }
}
