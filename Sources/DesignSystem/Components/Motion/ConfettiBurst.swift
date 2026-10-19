import SwiftUI

/// A one-shot burst of confetti for a finished flow (a completed setup, a won round). Pieces are
/// thrown up and outwards from `origin` (unit point of the view), tumble, fall under gravity and
/// fade out within `duration`. The pieces are a fixed pseudo-random set, so a burst looks the same
/// every time and costs no state per piece; the timeline stops when the burst is over.
///
/// Decorative only: hidden from VoiceOver and touch-transparent. Nothing is drawn under Reduce
/// Motion or while UIKit animations are off.
struct ConfettiBurst: View {
    let colors: [Color]
    var origin: UnitPoint = UnitPoint(x: 0.5, y: 0.42)
    var pieceCount = 90
    var duration: TimeInterval = 2.4

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?
    @State private var finished = false

    var body: some View {
        // The motion check runs when the burst appears, never while the body is built: a body can
        // be evaluated inside a UIKit pass that has animations switched off for the moment.
        Color.clear
            .overlay {
                if let start, !finished {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                        Canvas { canvas, size in
                            draw(in: &canvas, size: size, elapsed: context.date.timeIntervalSince(start))
                        }
                    }
                }
            }
            .task {
                guard StepMotion.isDecorativeMotionAllowed(reduceMotion: reduceMotion), !colors.isEmpty else { return }
                start = Date()
                try? await Task.sleep(for: .seconds(duration))
                finished = true
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func draw(in canvas: inout GraphicsContext, size: CGSize, elapsed: TimeInterval) {
        guard elapsed >= 0, elapsed < duration else { return }
        let t = CGFloat(elapsed)
        let gravity: CGFloat = 900
        let drag: CGFloat = 1.6
        let start = CGPoint(x: size.width * origin.x, y: size.height * origin.y)
        let fade = elapsed > duration * 0.7 ? 1 - (elapsed - duration * 0.7) / (duration * 0.3) : 1

        for index in 0 ..< pieceCount {
            let r = Self.random(index)
            // Thrown in a cone around straight up, faster pieces higher.
            let angle = -CGFloat.pi / 2 + (r[0] - 0.5) * 2.3
            let speed: CGFloat = 520 + r[1] * 620
            let decay = (1 - exp(-drag * t)) / drag
            let x = start.x + cos(angle) * speed * decay + sin(t * (2 + r[2] * 3) + r[3] * 6) * 14
            let y = start.y + sin(angle) * speed * decay + 0.5 * gravity * t * t * 0.55
            guard y < size.height + 30 else { continue }

            let width: CGFloat = 6 + r[4] * 5
            let height: CGFloat = r[5] > 0.7 ? width : width * 1.7
            let spin = Angle.radians(Double(t) * (4 + Double(r[6]) * 8) + Double(r[7]) * 6)
            let flip = abs(cos(t * (5 + r[2] * 6) + r[3] * 3))

            var piece = canvas
            piece.opacity = fade
            piece.translateBy(x: x, y: y)
            piece.rotate(by: spin)
            piece.scaleBy(x: max(0.15, flip), y: 1)
            let rect = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
            let shape = r[5] > 0.7 ? Path(ellipseIn: rect) : Path(roundedRect: rect, cornerRadius: 1.5)
            piece.fill(shape, with: .color(colors[index % colors.count]))
        }
    }

    /// Eight stable values in 0…1 for piece `index` (a small integer hash, not a generator).
    private static func random(_ index: Int) -> [CGFloat] {
        (0 ..< 8).map { lane in
            var value = UInt64(truncatingIfNeeded: index &* 2_654_435_761 &+ lane &* 40_503 &+ 1)
            value ^= value >> 13
            value = value &* 0x5BD1_E995
            value ^= value >> 15
            return CGFloat(value % 10_000) / 10_000
        }
    }
}
