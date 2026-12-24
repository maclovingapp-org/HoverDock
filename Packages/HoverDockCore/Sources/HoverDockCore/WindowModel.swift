import CoreGraphics
import Foundation

/// One window as the Accessibility API reports it. `index` is its position in the app's window list, so
/// the app can find the live element again to raise, close or minimise it.
public struct AXWindowSnapshot: Codable, Sendable, Equatable {
    public var index: Int
    public var title: String
    public var frame: CGRect
    public var subrole: String?
    public var isMinimized: Bool
    public var isMain: Bool
    public var isFullScreen: Bool
    public var hasCloseButton: Bool
    public var hasMinimizeButton: Bool

    public init(
        index: Int, title: String, frame: CGRect, subrole: String? = "AXStandardWindow", isMinimized: Bool = false,
        isMain: Bool = false, isFullScreen: Bool = false, hasCloseButton: Bool = true, hasMinimizeButton: Bool = true
    ) {
        self.index = index
        self.title = title
        self.frame = frame
        self.subrole = subrole
        self.isMinimized = isMinimized
        self.isMain = isMain
        self.isFullScreen = isFullScreen
        self.hasCloseButton = hasCloseButton
        self.hasMinimizeButton = hasMinimizeButton
    }
}

/// One window as the window server reports it (`CGWindowListCopyWindowInfo`), front to back.
/// `title` is only there when HoverDock has Screen Recording.
public struct CGWindowSnapshot: Codable, Sendable, Equatable {
    public var id: UInt32
    public var pid: Int32
    public var layer: Int
    public var bounds: CGRect
    public var isOnScreen: Bool
    public var title: String?
    public var alpha: Double

    public init(id: UInt32, pid: Int32, layer: Int = 0, bounds: CGRect, isOnScreen: Bool, title: String? = nil, alpha: Double = 1) {
        self.id = id
        self.pid = pid
        self.layer = layer
        self.bounds = bounds
        self.isOnScreen = isOnScreen
        self.title = title
        self.alpha = alpha
    }
}

/// Where a window is, relative to what the person is looking at.
public enum WindowLocation: Sendable, Equatable, Hashable {
    /// On the current Space, on the Dock's display.
    case here
    /// On the current Space, on another display.
    case otherDisplay(String)
    case minimized
    /// The app is hidden.
    case hidden
    /// On another Space (only known with Screen Recording, which gives the window server's titles).
    case otherSpace

    /// The short note under a card's title, or `nil` when the window is right here.
    public var note: String? {
        switch self {
        case .here: nil
        case let .otherDisplay(name): "On \(name)"
        case .minimized: "Minimized"
        case .hidden: "App hidden"
        case .otherSpace: "On another Space"
        }
    }
}

/// A window as a card in the strip.
public struct PreviewWindow: Identifiable, Sendable, Equatable {
    public var id: String
    /// Position in the app's Accessibility window list, when HoverDock can act on it directly.
    public var axIndex: Int?
    /// The window server's number, for thumbnails.
    public var windowID: UInt32?
    public var title: String
    public var frame: CGRect
    public var location: WindowLocation
    public var isMain: Bool
    public var canClose: Bool
    public var canMinimize: Bool

    public init(
        id: String, axIndex: Int?, windowID: UInt32?, title: String, frame: CGRect, location: WindowLocation,
        isMain: Bool = false, canClose: Bool = true, canMinimize: Bool = true
    ) {
        self.id = id
        self.axIndex = axIndex
        self.windowID = windowID
        self.title = title
        self.frame = frame
        self.location = location
        self.isMain = isMain
        self.canClose = canClose
        self.canMinimize = canMinimize
    }

    /// A window that can be shown full size where it is (the peek).
    public var canPeek: Bool { location == .here || isOtherDisplay }

    private var isOtherDisplay: Bool {
        if case .otherDisplay = location { return true }
        return false
    }
}

/// Merges the Accessibility list (which HoverDock can act on, but which only covers the current Space and
/// minimised windows) with the window server's list (which has window numbers for thumbnails, and with
/// Screen Recording also titles of windows on other Spaces).
///
/// Order: windows on this Space front to back, then windows on other Spaces, then minimised windows.
public enum WindowMerger {
    public struct Options: Sendable, Equatable {
        public var includeMinimized: Bool
        public var includeOtherSpaces: Bool

        public init(includeMinimized: Bool = true, includeOtherSpaces: Bool = true) {
            self.includeMinimized = includeMinimized
            self.includeOtherSpaces = includeOtherSpaces
        }
    }

    /// Windows smaller than this are panels, toolbars and helpers rather than documents.
    public static let minimumSize = CGSize(width: 120, height: 80)
    static let frameTolerance: CGFloat = 2
    /// Subroles of windows people switch to. Floating palettes and system dialogs stay out.
    static let windowSubroles: Set<String> = ["AXStandardWindow", "AXDialog"]

    public static func merge(
        ax: [AXWindowSnapshot],
        cg: [CGWindowSnapshot],
        appName: String,
        appIsHidden: Bool,
        dockDisplay: DisplayInfo?,
        displays: [DisplayInfo],
        options: Options = Options()
    ) -> [PreviewWindow] {
        var serverWindows = cg.filter { $0.layer == 0 && $0.alpha > 0 }
        var visible: [PreviewWindow] = []
        var minimized: [PreviewWindow] = []

        for window in ax where isDocumentWindow(window) {
            if window.isMinimized && !options.includeMinimized { continue }
            let match = takeMatch(for: window, from: &serverWindows)
            let title = window.title.isEmpty ? (match?.title.flatMap { $0.isEmpty ? nil : $0 } ?? appName) : window.title
            let location: WindowLocation
            if window.isMinimized {
                location = .minimized
            } else if appIsHidden {
                location = .hidden
            } else if let dockDisplay, let display = DisplayInfo.display(for: window.frame, in: displays), display.id != dockDisplay.id {
                location = .otherDisplay(display.name)
            } else {
                location = .here
            }
            let card = PreviewWindow(
                id: match.map { "w\($0.id)" } ?? "ax\(window.index)",
                axIndex: window.index,
                windowID: match?.id,
                title: title,
                frame: window.frame,
                location: location,
                isMain: window.isMain,
                canClose: window.hasCloseButton,
                canMinimize: window.hasMinimizeButton && !window.isMinimized
            )
            if window.isMinimized { minimized.append(card) } else { visible.append(card) }
        }

        var elsewhere: [PreviewWindow] = []
        if options.includeOtherSpaces && !appIsHidden {
            for window in serverWindows where !window.isOnScreen && isLikelyDocument(window) {
                guard let title = window.title, !title.isEmpty else { continue }
                elsewhere.append(PreviewWindow(
                    id: "w\(window.id)", axIndex: nil, windowID: window.id, title: title, frame: window.bounds,
                    location: .otherSpace, canClose: false, canMinimize: false
                ))
            }
        }
        return visible + elsewhere + minimized
    }

    static func isDocumentWindow(_ window: AXWindowSnapshot) -> Bool {
        guard let subrole = window.subrole, windowSubroles.contains(subrole) else { return false }
        return window.frame.width >= minimumSize.width && window.frame.height >= minimumSize.height && isPlaceable(window.frame)
    }

    /// Apps report their own frames, and AppKit raises an exception for a window placed at one that isn't
    /// a real position.
    static func isPlaceable(_ frame: CGRect) -> Bool {
        [frame.minX, frame.minY, frame.width, frame.height].allSatisfy { $0.isFinite && abs($0) < 100_000 }
    }

    static func isLikelyDocument(_ window: CGWindowSnapshot) -> Bool {
        window.bounds.width >= minimumSize.width && window.bounds.height >= minimumSize.height
    }

    /// Finds the window server's entry for an Accessibility window: same frame (within a point or two),
    /// and the same title when both have one. Each server window matches at most once.
    static func takeMatch(for window: AXWindowSnapshot, from candidates: inout [CGWindowSnapshot]) -> CGWindowSnapshot? {
        let sameFrame = candidates.indices.filter { close(candidates[$0].bounds, window.frame) }
        let titled = sameFrame.filter { candidates[$0].title == window.title }
        let pick: Int?
        if let first = titled.first {
            pick = first
        } else if let first = sameFrame.first(where: { candidates[$0].title == nil || window.title.isEmpty }) {
            pick = first
        } else if sameFrame.count == 1, window.isMinimized {
            // Minimised windows keep their old frame; titles can differ in case or punctuation.
            pick = sameFrame.first
        } else {
            pick = nil
        }
        guard let pick else { return nil }
        return candidates.remove(at: pick)
    }

    static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= frameTolerance && abs(a.minY - b.minY) <= frameTolerance
            && abs(a.width - b.width) <= frameTolerance && abs(a.height - b.height) <= frameTolerance
    }
}
