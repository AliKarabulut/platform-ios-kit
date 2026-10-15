import Foundation

nonisolated enum ShelfLayout {
    static let minimumColumns = 2

    private static let breakpoints: [(minimumWidth: CGFloat, columns: Int)] = [
        (700, 5),
        (560, 4),
        (350, 3),
    ]

    static func contentColumnWidth(
        windowWidth: CGFloat,
        maximumContentWidth: CGFloat = AppLayout.maximumContentWidth,
        padding: CGFloat = AppSpacing.four
    ) -> CGFloat {
        max(0, min(windowWidth, maximumContentWidth) - padding * 2)
    }

    static func columns(forContentWidth width: CGFloat) -> Int {
        for breakpoint in breakpoints where width >= breakpoint.minimumWidth {
            return breakpoint.columns
        }
        return minimumColumns
    }

    static func itemWidth(contentWidth width: CGFloat, columns: Int, gap: CGFloat) -> CGFloat {
        guard columns > 0 else { return 0 }
        return ((width - gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
    }

    static func setColumns(forContentWidth width: CGFloat) -> Int {
        let book = columns(forContentWidth: width)
        if book <= 2 { return 1 }
        if book <= 4 { return 2 }
        return 3
    }

    /// Wide book cards (cover beside the details) sit two to a row once a tablet has room.
    static func bookCardColumns(forContentWidth width: CGFloat) -> Int {
        columns(forContentWidth: width) >= 4 ? 2 : 1
    }

    static func setRailVisible(forContentWidth width: CGFloat) -> CGFloat {
        let book = columns(forContentWidth: width)
        if book <= 2 { return 1.2 }
        if book == 3 { return 1.4 }
        return book == 4 ? 2.3 : 2.4
    }
}
