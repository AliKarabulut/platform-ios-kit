import SwiftUI

nonisolated enum ProductTourInterpolation {
    static func value(_ value: Double, _ input: [Double], _ output: [Double]) -> Double {
        guard let first = input.first, let last = input.last, input.count == output.count else { return output.first ?? 0 }
        if value <= first { return output[0] }
        if value >= last { return output[output.count - 1] }
        for index in 1..<input.count where value <= input[index] {
            let start = input[index - 1]
            let end = input[index]
            guard end > start else { return output[index] }
            let fraction = (value - start) / (end - start)
            return output[index - 1] + (output[index] - output[index - 1]) * fraction
        }
        return output[output.count - 1]
    }
}

private enum HintMetrics {
    static let fingerSize: CGFloat = 34
    static let ringSize: CGFloat = 46
    static let ringWidth: CGFloat = 2.5
    /// Where the tip of 👆 sits inside its glyph box, as a share of the font size.
    static let fingertip = CGPoint(x: 0.38, y: 0.1)
}

private struct HintClock<Content: View>: View {
    let cycle: TimeInterval
    @ViewBuilder let content: (_ progress: Double?) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    var body: some View {
        if reduceMotion {
            content(nil)
        } else {
            TimelineView(.animation) { context in
                let elapsed = max(0, context.date.timeIntervalSince(start))
                content(elapsed.truncatingRemainder(dividingBy: cycle) / cycle)
            }
        }
    }
}

private struct HintFinger: View {
    var body: some View {
        Text(verbatim: "👆")
            .font(.system(size: HintMetrics.fingerSize))
            .fixedSize()
    }
}

struct ProductTourTapHint: View {
    let frame: ProductTourFrame
    let color: Color

    private static let cycle: TimeInterval = 2.2
    private static let taps: [Double] = [0.16, 0.3]
    private static let ringLife = 0.3

    var body: some View {
        let rect = frame.rect
        let center = CGPoint(x: rect.midX, y: rect.midY)
        HintClock(cycle: Self.cycle) { progress in
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(color)
                    .frame(width: rect.width + 8, height: rect.height + 4)
                    .opacity(wordOpacity(progress))
                    .offset(x: rect.minX - 4, y: rect.minY - 2)

                if let progress {
                    ForEach(Self.taps, id: \.self) { tap in
                        ring(center: center, life: ProductTourInterpolation.value(progress, [tap, tap + Self.ringLife], [0, 1]))
                    }
                } else {
                    Circle()
                        .strokeBorder(color, lineWidth: HintMetrics.ringWidth)
                        .frame(width: HintMetrics.ringSize, height: HintMetrics.ringSize)
                        .opacity(0.5)
                        .offset(x: center.x - HintMetrics.ringSize / 2, y: center.y - HintMetrics.ringSize / 2)
                }

                let finger = fingerState(progress)
                HintFinger()
                    .scaleEffect(finger.scale)
                    .offset(y: finger.translateY)
                    .opacity(finger.opacity)
                    .offset(
                        x: center.x - HintMetrics.fingerSize * HintMetrics.fingertip.x,
                        y: center.y - HintMetrics.fingerSize * HintMetrics.fingertip.y
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func ring(center: CGPoint, life: Double) -> some View {
        Circle()
            .strokeBorder(color, lineWidth: HintMetrics.ringWidth)
            .frame(width: HintMetrics.ringSize, height: HintMetrics.ringSize)
            .scaleEffect(ProductTourInterpolation.value(life, [0, 1], [0.3, 1.7]))
            .opacity(ProductTourInterpolation.value(life, [0, 0.15, 1], [0, 0.8, 0]))
            .offset(x: center.x - HintMetrics.ringSize / 2, y: center.y - HintMetrics.ringSize / 2)
    }

    private func wordOpacity(_ progress: Double?) -> Double {
        guard let t = progress else { return 0.22 }
        let first = Self.taps[0], second = Self.taps[1]
        return ProductTourInterpolation.value(
            t,
            [0, 0.08, first, first + 0.06, second, second + 0.1, 0.66, 0.8],
            [0, 0.14, 0.14, 0.34, 0.2, 0.34, 0.2, 0]
        )
    }

    private func fingerState(_ progress: Double?) -> (translateY: CGFloat, scale: CGFloat, opacity: Double) {
        guard let t = progress else { return (4, 1, 1) }
        let first = Self.taps[0], second = Self.taps[1]
        let translateY = ProductTourInterpolation.value(
            t,
            [0, 0.1, first - 0.03, first, first + 0.05, second - 0.03, second, second + 0.05, 0.62, 0.8, 1],
            [18, 8, 8, 0, 8, 8, 0, 8, 8, 18, 18]
        )
        let scale = ProductTourInterpolation.value(
            t,
            [first - 0.03, first, first + 0.05, second - 0.03, second, second + 0.05],
            [1, 0.88, 1, 1, 0.88, 1]
        )
        let opacity = ProductTourInterpolation.value(t, [0, 0.08, 0.66, 0.8], [0, 1, 1, 0])
        return (translateY, scale, opacity)
    }
}

struct ProductTourSingleTapHint: View {
    let frame: ProductTourFrame
    let color: Color

    private static let cycle: TimeInterval = 1.8
    private static let tap = 0.28
    private static let ringLife = 0.34

    var body: some View {
        let rect = frame.rect
        let center = CGPoint(x: rect.midX, y: rect.midY)
        HintClock(cycle: Self.cycle) { progress in
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: min(frame.radius, rect.height / 2))
                    .fill(color)
                    .frame(width: rect.width + 8, height: rect.height + 4)
                    .opacity(highlightOpacity(progress))
                    .offset(x: rect.minX - 4, y: rect.minY - 2)

                if let progress {
                    let life = ProductTourInterpolation.value(
                        progress,
                        [Self.tap, Self.tap + Self.ringLife],
                        [0, 1]
                    )
                    Circle()
                        .strokeBorder(color, lineWidth: HintMetrics.ringWidth)
                        .frame(width: HintMetrics.ringSize, height: HintMetrics.ringSize)
                        .scaleEffect(ProductTourInterpolation.value(life, [0, 1], [0.3, 1.7]))
                        .opacity(ProductTourInterpolation.value(life, [0, 0.15, 1], [0, 0.8, 0]))
                        .offset(
                            x: center.x - HintMetrics.ringSize / 2,
                            y: center.y - HintMetrics.ringSize / 2
                        )
                } else {
                    Circle()
                        .strokeBorder(color, lineWidth: HintMetrics.ringWidth)
                        .frame(width: HintMetrics.ringSize, height: HintMetrics.ringSize)
                        .opacity(0.5)
                        .offset(
                            x: center.x - HintMetrics.ringSize / 2,
                            y: center.y - HintMetrics.ringSize / 2
                        )
                }

                let finger = fingerState(progress)
                HintFinger()
                    .scaleEffect(finger.scale)
                    .offset(y: finger.translateY)
                    .opacity(finger.opacity)
                    .offset(
                        x: center.x - HintMetrics.fingerSize * HintMetrics.fingertip.x,
                        y: center.y - HintMetrics.fingerSize * HintMetrics.fingertip.y
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func highlightOpacity(_ progress: Double?) -> Double {
        guard let progress else { return 0.2 }
        return ProductTourInterpolation.value(
            progress,
            [0, 0.12, Self.tap, Self.tap + 0.08, 0.72, 0.88],
            [0, 0.12, 0.3, 0.18, 0.18, 0]
        )
    }

    private func fingerState(_ progress: Double?) -> (translateY: CGFloat, scale: CGFloat, opacity: Double) {
        guard let progress else { return (4, 1, 1) }
        let translateY = ProductTourInterpolation.value(
            progress,
            [0, 0.12, Self.tap, Self.tap + 0.08, 0.72, 0.88, 1],
            [18, 8, 0, 8, 8, 18, 18]
        )
        let scale = ProductTourInterpolation.value(
            progress,
            [Self.tap - 0.04, Self.tap, Self.tap + 0.08],
            [1, 0.88, 1]
        )
        let opacity = ProductTourInterpolation.value(progress, [0, 0.1, 0.72, 0.88], [0, 1, 1, 0])
        return (translateY, scale, opacity)
    }
}

struct ProductTourPressDragHint: View {
    let frame: ProductTourFrame
    let color: Color

    private static let cycle: TimeInterval = 3.2
    private static let press = 0.14
    private static let held = 0.34
    private static let dragged = 0.66
    private static let lift = 0.72
    private static let gone = 0.86

    var body: some View {
        let rect = frame.rect
        let firstWidth = frame.firstWidth ?? rect.width
        let lastWidth = frame.lastWidth ?? rect.width
        let startX = rect.minX + firstWidth / 2
        let dragDistance = rect.maxX - lastWidth / 2 - startX
        let centerY = rect.midY

        HintClock(cycle: Self.cycle) { progress in
            ZStack(alignment: .topLeading) {
                let selection = selectionState(progress, firstWidth: firstWidth, fullWidth: rect.width)
                RoundedRectangle(cornerRadius: 6)
                    .fill(color)
                    .frame(width: selection.width, height: rect.height + 4)
                    .opacity(selection.opacity)
                    .offset(x: rect.minX - 4, y: rect.minY - 2)

                let hold = holdState(progress)
                Circle()
                    .strokeBorder(color, lineWidth: HintMetrics.ringWidth)
                    .frame(width: HintMetrics.ringSize, height: HintMetrics.ringSize)
                    .scaleEffect(hold.scale)
                    .opacity(hold.opacity)
                    .offset(x: startX - HintMetrics.ringSize / 2, y: centerY - HintMetrics.ringSize / 2)

                let finger = fingerState(progress, dragDistance: dragDistance)
                HintFinger()
                    .scaleEffect(finger.scale)
                    .offset(x: finger.translateX, y: finger.translateY)
                    .opacity(finger.opacity)
                    .offset(
                        x: startX - HintMetrics.fingerSize * HintMetrics.fingertip.x,
                        y: centerY - HintMetrics.fingerSize * HintMetrics.fingertip.y
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func fingerState(_ progress: Double?, dragDistance: CGFloat) -> (translateX: CGFloat, translateY: CGFloat, scale: CGFloat, opacity: Double) {
        guard let t = progress else { return (0, 4, 1, 1) }
        let translateX = ProductTourInterpolation.value(t, [Self.held, Self.dragged], [0, dragDistance])
        let translateY = ProductTourInterpolation.value(
            t,
            [0, 0.1, Self.press, Self.lift - 0.02, Self.lift + 0.04, Self.gone],
            [18, 8, 0, 0, 8, 18]
        )
        let scale = ProductTourInterpolation.value(t, [0.1, Self.press, Self.lift - 0.02, Self.lift], [1, 0.88, 0.88, 1])
        let opacity = ProductTourInterpolation.value(t, [0, 0.08, Self.lift + 0.04, Self.gone], [0, 1, 1, 0])
        return (translateX, translateY, scale, opacity)
    }

    private func holdState(_ progress: Double?) -> (scale: CGFloat, opacity: Double) {
        guard let t = progress else { return (1, 0) }
        let opacity = ProductTourInterpolation.value(
            t,
            [Self.press, Self.press + 0.04, Self.held - 0.02, Self.held],
            [0, 0.8, 0.8, 0]
        )
        let scale = ProductTourInterpolation.value(t, [Self.press, Self.held], [1.6, 0.7])
        return (scale, opacity)
    }

    private func selectionState(_ progress: Double?, firstWidth: CGFloat, fullWidth: CGFloat) -> (width: CGFloat, opacity: Double) {
        guard let t = progress else { return (fullWidth + 8, 0.22) }
        let opacity = ProductTourInterpolation.value(
            t,
            [Self.held - 0.04, Self.held, Self.lift + 0.04, Self.gone],
            [0, 0.3, 0.3, 0]
        )
        let width = ProductTourInterpolation.value(t, [Self.held, Self.dragged], [firstWidth + 8, fullWidth + 8])
        return (width, opacity)
    }
}
