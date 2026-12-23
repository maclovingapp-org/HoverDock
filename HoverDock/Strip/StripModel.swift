import AppKit
import HoverDockCore
import Observation

/// What a strip shows. The controller fills it; `StripView` draws it.
@MainActor
@Observable
final class StripModel {
    enum Mode: Equatable {
        case thumbnails
        /// Titles only, because Screen Recording isn't allowed.
        case titlesNoPermission
        /// Titles only, because the person turned thumbnails off.
        case titlesByChoice

        var showsThumbnails: Bool { self == .thumbnails }
    }

    struct Actions {
        var raise: (PreviewWindow) -> Void = { _ in }
        var close: (PreviewWindow) -> Void = { _ in }
        var minimize: (PreviewWindow) -> Void = { _ in }
        var newWindow: () -> Void = {}
        var hover: (PreviewWindow?) -> Void = { _ in }
        /// A middle click landed on the strip; `card` is nil when it missed every card (Debug journal).
        var middleClick: (PreviewWindow?) -> Void = { _ in }
    }

    var appName = ""
    var appIcon: NSImage?
    var cards: [PreviewWindow] = []
    var thumbnails: [String: NSImage] = [:]
    var layout = StripLayout.compute(windowCount: 0, edge: .bottom, thumbnails: true, cardSize: .medium, available: CGSize(width: 1000, height: 800))
    var edge: DockEdge = .bottom
    var mode: Mode = .thumbnails
    var newWindowTitle: String?
    var hoveredCardID: String?
    /// Cards whose close was pressed, drawn faded until the window is gone.
    var closingIDs: Set<String> = []
    var textScale: CGFloat = 1
    @ObservationIgnored var actions = Actions()
    /// Card frames in the strip's coordinate space, for middle-click hit testing.
    @ObservationIgnored var cardFrames: [String: CGRect] = [:]

    var countText: String {
        cards.count == 1 ? "1 window" : "\(cards.count) windows"
    }

    func card(at point: CGPoint) -> PreviewWindow? {
        cards.first { cardFrames[$0.id]?.contains(point) == true }
    }
}
