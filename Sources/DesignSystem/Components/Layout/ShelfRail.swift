import SwiftUI

nonisolated enum ShelfGeometry {
    static let gap: CGFloat = AppSpacing.three

    static func visibleCovers(columns: Int) -> CGFloat {
        columns <= 2 ? 2.5 : CGFloat(columns) + 0.2
    }

    static func itemWidth(contentWidth: CGFloat) -> CGFloat {
        let visible = visibleCovers(columns: ShelfLayout.columns(forContentWidth: contentWidth))
        return width(contentWidth: contentWidth, visible: visible)
    }

    static func setItemWidth(contentWidth: CGFloat) -> CGFloat {
        width(contentWidth: contentWidth, visible: ShelfLayout.setRailVisible(forContentWidth: contentWidth))
    }

    private static func width(contentWidth: CGFloat, visible: CGFloat) -> CGFloat {
        max(0, ((contentWidth - gap * visible.rounded(.down)) / visible).rounded(.down))
    }
}

struct ShelfRail<Item: Identifiable, Tile: View>: View {
    let rows: [[Item]]
    @ViewBuilder let tile: (Item) -> Tile

    var body: some View {
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: AppSpacing.five) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: ShelfGeometry.gap) {
                        ForEach(row) { item in
                            tile(item)
                        }
                    }
                }
            }
            .padding(.horizontal, AppSpacing.four)
            .padding(.top, AppSpacing.one)
        }
        .scrollIndicators(.hidden)
        // A horizontal scroll view takes any height it is offered; the rail keeps its rows' height.
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, -AppSpacing.four)
    }
}
