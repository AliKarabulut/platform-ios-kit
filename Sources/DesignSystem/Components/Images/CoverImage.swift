import SwiftUI

nonisolated enum CoverShape: Sendable {
    case book
    case set

    var aspectRatio: CGFloat {
        switch self {
        case .book: 2 / 3
        case .set: 16 / 9
        }
    }
}

nonisolated enum CoverSize: CGFloat, Sendable {
    case extraSmall = 48
    case small = 56
    case medium = 88
    case large = 112
    case extraLarge = 152
}

nonisolated struct CoverDimensions: Equatable, Sendable {
    let width: CGFloat
    let height: CGFloat
}

nonisolated struct CoverLockGeometry: Equatable, Sendable {
    let diameter: CGFloat
    let symbolSize: CGFloat
    let inset: CGFloat
}

nonisolated enum CoverGeometry {
    static func dimensions(size: CoverSize? = nil, width: CGFloat? = nil, shape: CoverShape = .book) -> CoverDimensions? {
        guard let resolvedWidth = width ?? size?.rawValue, resolvedWidth.isFinite, resolvedWidth > 0 else {
            return nil
        }
        return CoverDimensions(width: resolvedWidth, height: (resolvedWidth / shape.aspectRatio).rounded())
    }

    static func radius(width: CGFloat?) -> CGFloat {
        guard let width else { return 10 }
        if width <= 48 { return 6 }
        if width <= 72 { return 8 }
        if width <= 120 { return 10 }
        return 12
    }

    static func lock(width: CGFloat?) -> CoverLockGeometry {
        if let width, width <= 56 {
            return CoverLockGeometry(diameter: 18, symbolSize: 10, inset: 3)
        }
        if width == nil || width.map({ $0 <= 120 }) == true {
            return CoverLockGeometry(diameter: 22, symbolSize: 12, inset: 5)
        }
        return CoverLockGeometry(diameter: 26, symbolSize: 14, inset: 6)
    }

}

struct CoverImage: View {
    let url: URL?
    var size: CoverSize?
    var width: CGFloat?
    var shape: CoverShape = .book
    var isLocked = false
    var accessibilityLabel: String?

    var body: some View {
        Group {
            if let dimensions {
                cover(width: dimensions.width, height: dimensions.height)
                    .frame(width: dimensions.width, height: dimensions.height)
            } else {
                GeometryReader { proxy in
                    cover(width: proxy.size.width, height: proxy.size.height)
                }
                .aspectRatio(shape.aspectRatio, contentMode: .fit)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(accessibilityLabel == nil)
        .accessibilityLabel(accessibilityLabel ?? "")
    }

    private var dimensions: CoverDimensions? {
        CoverGeometry.dimensions(size: size, width: width, shape: shape)
    }

    private var resolvedWidth: CGFloat? {
        width ?? size?.rawValue
    }

    private var radius: CGFloat {
        CoverGeometry.radius(width: resolvedWidth)
    }

    private func cover(width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .topTrailing) {
            RemoteImage(url: url)
            if isLocked {
                plusBadge
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .overlay {
            RoundedRectangle(cornerRadius: radius)
                .stroke(AppColor.separator, lineWidth: 0.5)
        }
    }

    private var plusBadge: some View {
        let geometry = CoverGeometry.lock(width: resolvedWidth)
        return Image(systemName: "crown.fill")
            .font(.system(size: geometry.symbolSize, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(width: geometry.diameter, height: geometry.diameter)
            .background(AppColor.warning, in: Circle())
            .padding(geometry.inset)
            .accessibilityHidden(true)
    }
}
