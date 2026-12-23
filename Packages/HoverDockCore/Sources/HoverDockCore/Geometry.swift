import CoreGraphics

// All geometry in HoverDockCore uses global screen coordinates with the origin at the top-left of the
// primary display and y growing downwards, as the Accessibility API and the window server report them.
// The app converts to AppKit's bottom-left coordinates only when it places a window.

/// The screen edge the Dock sits on. macOS has no top Dock.
public enum DockEdge: String, Sendable, Codable, CaseIterable {
    case bottom, left, right

    /// Whether cards run along a row (bottom Dock) or a column (side Dock).
    public var isHorizontal: Bool { self == .bottom }

    /// Works out the edge from the Dock's item list and the display it is on. A bottom Dock is wider than
    /// tall; a side Dock is taller than wide and sits nearer one side of its display.
    public static func detect(listFrame: CGRect, screenFrame: CGRect) -> DockEdge {
        if listFrame.width >= listFrame.height { return .bottom }
        return listFrame.midX < screenFrame.midX ? .left : .right
    }
}

/// A display as HoverDock needs it: an identifier, the name System Settings shows, its frame, and how
/// much of its top the menu bar takes.
public struct DisplayInfo: Sendable, Codable, Hashable, Identifiable {
    public var id: UInt32
    public var name: String
    public var frame: CGRect
    public var menuBarHeight: CGFloat

    public init(id: UInt32, name: String, frame: CGRect, menuBarHeight: CGFloat = 0) {
        self.id = id
        self.name = name
        self.frame = frame
        self.menuBarHeight = menuBarHeight
    }

    /// The part of the display a strip may use: everything but the menu bar.
    public var usableFrame: CGRect {
        CGRect(x: frame.minX, y: frame.minY + menuBarHeight, width: frame.width, height: frame.height - menuBarHeight)
    }

    /// The display that holds most of `rect`, or the one nearest to its centre when none overlaps it.
    public static func display(for rect: CGRect, in displays: [DisplayInfo]) -> DisplayInfo? {
        guard !displays.isEmpty else { return nil }
        let best = displays.max { area($0.frame.intersection(rect)) < area($1.frame.intersection(rect)) }
        if let best, area(best.frame.intersection(rect)) > 0 { return best }
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        return displays.min { distance($0.frame, centre) < distance($1.frame, centre) }
    }

    private static func area(_ r: CGRect) -> CGFloat { r.isNull || r.isEmpty ? 0 : r.width * r.height }

    private static func distance(_ r: CGRect, _ p: CGPoint) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// The Dock's own settings that change where a strip has to go.
public struct DockPreferences: Sendable, Equatable, Codable {
    public var autohide: Bool
    public var magnification: Bool
    /// Icon size in points (`tilesize`).
    public var tileSize: CGFloat
    /// Magnified icon size in points (`largesize`).
    public var largeSize: CGFloat

    public init(autohide: Bool = false, magnification: Bool = false, tileSize: CGFloat = 48, largeSize: CGFloat = 0) {
        self.autohide = autohide
        self.magnification = magnification
        self.tileSize = tileSize
        self.largeSize = largeSize
    }

    /// How far a magnified icon can reach past the Dock's resting edge.
    public var magnificationReach: CGFloat {
        guard magnification, largeSize > tileSize else { return 0 }
        return largeSize - tileSize
    }
}

/// Where the strip goes: centred on the hovered icon, just past the Dock's edge, and always on screen.
public enum StripPlacement {
    /// The gap between the Dock's edge and the strip.
    public static let gap: CGFloat = 6
    /// The closest a strip comes to a display edge or the menu bar.
    public static let margin: CGFloat = 8

    public static func frame(
        size: CGSize,
        item: CGRect,
        list: CGRect,
        edge: DockEdge,
        display: DisplayInfo,
        preferences: DockPreferences = DockPreferences()
    ) -> CGRect {
        let bounds = display.usableFrame.insetBy(dx: margin, dy: margin)
        var origin = CGPoint.zero
        switch edge {
        case .bottom:
            let dockTop = min(list.minY, item.minY)
            let reach = max(0, preferences.magnificationReach - max(0, list.minY - item.minY))
            origin.y = dockTop - gap - reach - size.height
            origin.x = item.midX - size.width / 2
        case .left:
            let dockRight = max(list.maxX, item.maxX)
            let reach = max(0, preferences.magnificationReach - max(0, item.maxX - list.maxX))
            origin.x = dockRight + gap + reach
            origin.y = item.midY - size.height / 2
        case .right:
            let dockLeft = min(list.minX, item.minX)
            let reach = max(0, preferences.magnificationReach - max(0, list.minX - item.minX))
            origin.x = dockLeft - gap - reach - size.width
            origin.y = item.midY - size.height / 2
        }
        var rect = CGRect(origin: origin, size: size)
        rect.origin.x = clamp(rect.origin.x, bounds.minX, bounds.maxX - rect.width)
        rect.origin.y = clamp(rect.origin.y, bounds.minY, bounds.maxY - rect.height)
        return rect.integral
    }

    /// The longest strip that fits beside a Dock on this display, along the Dock's axis.
    public static func maximumLength(edge: DockEdge, display: DisplayInfo) -> CGFloat {
        let bounds = display.usableFrame.insetBy(dx: margin, dy: margin)
        return edge.isHorizontal ? bounds.width : bounds.height
    }

    private static func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        guard high >= low else { return low }
        return min(max(value, low), high)
    }
}

public extension CGRect {
    /// Converts between top-left global coordinates and AppKit's bottom-left ones. The conversion is its
    /// own inverse; `primaryHeight` is the height of the display with the menu bar (the first screen).
    func flippedVertically(primaryHeight: CGFloat) -> CGRect {
        CGRect(x: minX, y: primaryHeight - maxY, width: width, height: height)
    }
}
