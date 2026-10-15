import SwiftUI

struct SegmentedProgressBar: View {
    struct Segment: Equatable {
        let value: Double
        let color: Color
    }

    let segments: [Segment]
    var height: CGFloat = 5
    var animated = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    segment.color.frame(width: width(of: segment, in: proxy.size.width))
                }
            }
        }
        .frame(height: height)
        .background(AppColor.fillSecondary, in: Capsule())
        .clipShape(Capsule())
        .onAppear {
            guard animated, !reduceMotion else {
                grown = true
                return
            }
            withAnimation(.spring(response: 0.8, dampingFraction: 0.85).delay(0.1)) { grown = true }
        }
        .animation(animated && !reduceMotion ? .spring(response: 0.6, dampingFraction: 0.85) : nil, value: segments)
    }

    private func width(of segment: Segment, in total: CGFloat) -> CGFloat {
        let sum = segments.reduce(0) { $0 + $1.value }
        guard sum > 0, grown || !animated else { return 0 }
        return total * CGFloat(segment.value / sum)
    }
}
