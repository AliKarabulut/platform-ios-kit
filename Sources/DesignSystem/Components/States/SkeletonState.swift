import SwiftUI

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
    var width: CGFloat?
    let height: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(AppColor.fillSecondary)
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
