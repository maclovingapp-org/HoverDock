import CoreGraphics

/// The measurements of a strip. The views draw with these, and `StripLayout` sizes the panel from the
/// same numbers, so the panel always fits its content exactly.
public struct StripMetrics: Sendable, Equatable {
    /// The thumbnail well inside a card's mat.
    public var well: CGSize
    public var mat: CGFloat = 6
    public var labelGap: CGFloat = 6
    public var labelHeight: CGFloat = 42
    public var cardSpacing: CGFloat = 14
    public var padding: CGFloat = 12
    public var headerHeight: CGFloat = 20
    public var headerGap: CGFloat = 10
    /// Rows in the title-only list.
    public var rowWidth: CGFloat = 272
    public var rowHeight: CGFloat = 40
    public var rowSpacing: CGFloat = 4
    /// The quiet card for an app without windows.
    public var emptyCardSize = CGSize(width: 272, height: 92)

    /// `textScale` grows the text-bearing parts (label tabs, rows, the header) for larger text.
    public init(cardSize: CardSize, textScale: CGFloat = 1) {
        switch cardSize {
        case .small: well = CGSize(width: 144, height: 90)
        case .medium: well = CGSize(width: 192, height: 120)
        case .large: well = CGSize(width: 248, height: 155)
        }
        let scale = max(1, textScale)
        labelHeight = (labelHeight * scale).rounded()
        rowHeight = (rowHeight * scale).rounded()
        headerHeight = (headerHeight * scale).rounded()
        rowWidth = (rowWidth * min(scale, 1.2)).rounded()
        emptyCardSize = CGSize(width: rowWidth, height: (emptyCardSize.height * scale).rounded())
    }

    /// A thumbnail card: the mounted thumbnail with its label tab underneath.
    public var cardSize: CGSize {
        CGSize(width: well.width + mat * 2, height: well.height + mat * 2 + labelGap + labelHeight)
    }
}

/// How a strip lays out its cards, and how big its panel is.
public struct StripLayout: Sendable, Equatable {
    public enum Arrangement: Sendable, Equatable {
        /// Thumbnail cards side by side (bottom Dock).
        case row
        /// Thumbnail cards stacked (side Dock).
        case column
        /// Titles only, as a list (no Screen Recording, or thumbnails turned off).
        case list
        /// The app has no windows.
        case empty
    }

    public var arrangement: Arrangement
    public var size: CGSize
    /// Whether the cards don't all fit and the strip scrolls along its axis.
    public var scrolls: Bool
    public var metrics: StripMetrics

    public static func compute(
        windowCount: Int, edge: DockEdge, thumbnails: Bool, cardSize: CardSize, available: CGSize, textScale: CGFloat = 1
    ) -> StripLayout {
        let m = StripMetrics(cardSize: cardSize, textScale: textScale)
        let chrome = m.padding * 2
        let headerBlock = m.headerHeight + m.headerGap

        if windowCount == 0 {
            let size = CGSize(width: m.emptyCardSize.width + chrome, height: m.emptyCardSize.height + chrome + headerBlock)
            return StripLayout(arrangement: .empty, size: fit(size, available), scrolls: false, metrics: m)
        }

        let n = CGFloat(windowCount)
        if !thumbnails {
            let content = n * m.rowHeight + (n - 1) * m.rowSpacing
            let wanted = CGSize(width: m.rowWidth + chrome, height: content + chrome + headerBlock)
            let size = fit(wanted, available)
            return StripLayout(arrangement: .list, size: size, scrolls: size.height < wanted.height, metrics: m)
        }

        let card = m.cardSize
        if edge.isHorizontal {
            let wanted = CGSize(width: n * card.width + (n - 1) * m.cardSpacing + chrome, height: card.height + chrome + headerBlock)
            let size = fit(wanted, available)
            return StripLayout(arrangement: .row, size: size, scrolls: size.width < wanted.width, metrics: m)
        } else {
            let wanted = CGSize(width: card.width + chrome, height: n * card.height + (n - 1) * m.cardSpacing + chrome + headerBlock)
            let size = fit(wanted, available)
            return StripLayout(arrangement: .column, size: size, scrolls: size.height < wanted.height, metrics: m)
        }
    }

    private static func fit(_ size: CGSize, _ available: CGSize) -> CGSize {
        CGSize(width: min(size.width, max(available.width, 120)), height: min(size.height, max(available.height, 80)))
    }
}

public extension StripPlacement {
    /// The room beside the Dock a strip may fill on this display.
    static func availableSize(edge: DockEdge, item: CGRect, list: CGRect, display: DisplayInfo, preferences: DockPreferences) -> CGSize {
        let bounds = display.usableFrame.insetBy(dx: margin, dy: margin)
        let reach = preferences.magnificationReach
        switch edge {
        case .bottom:
            let dockTop = min(list.minY, item.minY) - gap - reach
            return CGSize(width: bounds.width, height: max(0, dockTop - bounds.minY))
        case .left:
            let dockRight = max(list.maxX, item.maxX) + gap + reach
            return CGSize(width: max(0, bounds.maxX - dockRight), height: bounds.height)
        case .right:
            let dockLeft = min(list.minX, item.minX) - gap - reach
            return CGSize(width: max(0, dockLeft - bounds.minX), height: bounds.height)
        }
    }
}
