import SwiftUI

struct ProgressRing<Center: View>: View {
    let size: CGFloat
    let strokeWidth: CGFloat
    let progress: Double
    let colors: [Color]
    var segments: [Double]?
    var accessibilityLabel: String?
    @ViewBuilder let center: () -> Center

    var body: some View {
        ZStack {
            Circle()
                .stroke(AppColor.fillSecondary, lineWidth: strokeWidth)
            if let segments {
                ForEach(Array(segmentRanges(segments).enumerated()), id: \.offset) { index, range in
                    Circle()
                        .trim(from: range.lowerBound, to: range.upperBound)
                        .stroke(color(at: index), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
            } else {
                Circle()
                    .trim(from: 0, to: normalizedProgress)
                    .stroke(color(at: 0), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
            center()
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(accessibilityLabel == nil)
        .accessibilityLabel(accessibilityLabel ?? "")
        .accessibilityValue(accessibilityLabel == nil ? "" : "\(Int((normalizedProgress * 100).rounded()))%")
    }

    private var normalizedProgress: Double {
        min(1, max(0, progress))
    }

    private func color(at index: Int) -> Color {
        colors.indices.contains(index) ? colors[index] : AppColor.accent
    }

    private func segmentRanges(_ segments: [Double]) -> [ClosedRange<Double>] {
        let total = segments.reduce(0, +)
        guard total > 0 else { return [] }
        var offset = 0.0
        return segments.map { segment in
            let start = offset
            offset += segment / total
            return start ... min(1, offset)
        }
    }
}
