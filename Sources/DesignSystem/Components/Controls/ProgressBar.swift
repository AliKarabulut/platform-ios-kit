import SwiftUI

struct ProgressBar: View {
    let value: Double
    let accessibilityLabel: String
    var segments: (Double, Double, Double)?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(AppColor.fillSecondary)
                if let segments {
                    let total = max(segments.0 + segments.1 + segments.2, 1)
                    HStack(spacing: 0) {
                        Rectangle().fill(AppColor.success)
                            .frame(width: proxy.size.width * segments.0 / total)
                        Rectangle().fill(AppColor.accent)
                            .frame(width: proxy.size.width * segments.1 / total)
                        Rectangle().fill(AppColor.textQuaternary)
                            .frame(width: proxy.size.width * segments.2 / total)
                    }
                } else {
                    Capsule()
                        .fill(AppColor.accent)
                        .frame(width: proxy.size.width * normalized)
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue("\(Int((normalized * 100).rounded()))%")
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var normalized: Double {
        min(1, max(0, value))
    }
}
