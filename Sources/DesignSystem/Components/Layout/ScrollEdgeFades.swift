import SwiftUI

struct EdgeFade: View {
    let edge: VerticalEdge
    var from: Double = 0.9
    var color: Color = AppColor.background

    var body: some View {
        LinearGradient(
            colors: [color.opacity(from), color.opacity(0)],
            startPoint: edge == .top ? .top : .bottom,
            endPoint: edge == .top ? .bottom : .top
        )
    }

    static func revealed(scrolledBy scrollY: CGFloat) -> CGFloat {
        let share = min(max(scrollY / AppScreenMetrics.edgeFade, 0), 1)
        return (share * 10).rounded() / 10
    }
}

extension View {
    func scrollEdgeFades(color: Color = AppColor.background, top: Bool = true, bottom: Bool = true) -> some View {
        modifier(ScrollEdgeFadesModifier(color: color, top: top, bottom: bottom))
    }
}

private struct ScrollEdgeFadesModifier: ViewModifier {
    let color: Color
    let top: Bool
    let bottom: Bool

    @State private var reveal: CGFloat = 0

    func body(content: Content) -> some View {
        content
            // Beside the scroll view, never inside its content: there it would scroll away.
            .background {
                if top {
                    ScrollOffsetObserver(onScroll: { scrollY in
                        let next = EdgeFade.revealed(scrolledBy: scrollY)
                        if next != reveal { reveal = next }
                    })
                }
            }
            .overlay(alignment: .top) {
                if top {
                    EdgeFade(edge: .top, from: 1, color: color)
                        .frame(height: AppScreenMetrics.edgeFade)
                        .opacity(reveal)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                if bottom {
                    GeometryReader { proxy in
                        let inset = proxy.safeAreaInsets.bottom
                        EdgeFade(edge: .bottom, color: color)
                            .frame(height: inset > 0 ? inset : AppScreenMetrics.edgeFade)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .ignoresSafeArea(.container, edges: .bottom)
                    }
                    .allowsHitTesting(false)
                }
            }
    }
}
