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
    /// The gap between rows: roomy under covers with captions, tighter between plain tiles.
    var rowSpacing: CGFloat = AppSpacing.five
    @ViewBuilder let tile: (Item) -> Tile

    var body: some View {
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: rowSpacing) {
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

/// Deals a rail's items into rows column by column (the first column holds items 0 and 1), so the
/// reading order runs down each column and then across; a short list stays on one row.
nonisolated enum ShelfRows {
    static let oneRowMaximum = 4

    static func rows<T>(of items: [T], count: Int = 2) -> [[T]] {
        guard count > 1, items.count > oneRowMaximum else { return [items] }
        var rows = Array(repeating: [T](), count: count)
        for (index, item) in items.enumerated() {
            rows[index % count].append(item)
        }
        return rows
    }
}
