import CoreGraphics
import Foundation

/// A plain copy of one Accessibility element and its subtree, as far as HoverDock reads it. The app makes
/// these from the Dock process; tests load them from fixtures recorded on a real Mac.
public struct AXNodeSnapshot: Codable, Sendable, Equatable {
    public var role: String?
    public var subrole: String?
    public var title: String?
    public var url: URL?
    public var frame: CGRect?
    public var isApplicationRunning: Bool?
    public var children: [AXNodeSnapshot]?

    public init(
        role: String? = nil, subrole: String? = nil, title: String? = nil, url: URL? = nil, frame: CGRect? = nil,
        isApplicationRunning: Bool? = nil, children: [AXNodeSnapshot]? = nil
    ) {
        self.role = role
        self.subrole = subrole
        self.title = title
        self.url = url
        self.frame = frame
        self.isApplicationRunning = isApplicationRunning
        self.children = children
    }
}

/// One item in the Dock.
public struct DockItem: Sendable, Hashable, CustomStringConvertible {
    public enum Kind: Sendable, Hashable {
        case application
        case folder
        case file
        case url
        case trash
        case separator
        case minimizedWindow
        case other(String)

        init(subrole: String?) {
            switch subrole {
            case "AXApplicationDockItem": self = .application
            case "AXFolderDockItem": self = .folder
            case "AXFileDockItem": self = .file
            case "AXURLDockItem": self = .url
            case "AXTrashDockItem": self = .trash
            case "AXSeparatorDockItem": self = .separator
            case "AXMinimizedWindowDockItem": self = .minimizedWindow
            default: self = .other(subrole ?? "none")
            }
        }
    }

    public var kind: Kind
    public var title: String
    /// The application bundle for application items.
    public var url: URL?
    /// Top-left global coordinates. Changes while the Dock magnifies, so it is not part of identity.
    public var frame: CGRect
    public var isRunning: Bool

    public init(kind: Kind, title: String, url: URL?, frame: CGRect, isRunning: Bool) {
        self.kind = kind
        self.title = title
        self.url = url
        self.frame = frame
        self.isRunning = isRunning
    }

    /// Reads a Dock item; `nil` when it isn't one (wrong role or no frame).
    public init?(snapshot: AXNodeSnapshot) {
        guard snapshot.role == "AXDockItem", let frame = snapshot.frame else { return nil }
        self.init(
            kind: Kind(subrole: snapshot.subrole),
            title: snapshot.title ?? "",
            url: snapshot.url?.standardizedFileURL,
            frame: frame,
            isRunning: snapshot.isApplicationRunning ?? false
        )
    }

    /// Whether HoverDock shows a strip for this item: running applications only. Folders, the Trash and
    /// minimised-window tiles keep the Dock's own behaviour.
    public var isPreviewable: Bool { kind == .application && isRunning && url != nil }

    /// Two readings of the same icon are equal even when magnification moved or grew it.
    public static func == (lhs: DockItem, rhs: DockItem) -> Bool {
        lhs.kind == rhs.kind && lhs.title == rhs.title && lhs.url == rhs.url
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(title)
        hasher.combine(url)
    }

    public var description: String { "DockItem(\(kind))" }
}

/// Checks that the Dock's Accessibility tree has the shape HoverDock relies on: an application element
/// whose children include one list of Dock items, some of them applications. If it doesn't, HoverDock
/// turns previews off and says so in its menu, instead of guessing.
public enum DockStructure {
    public enum Problem: Error, Equatable, Sendable {
        case noItemList
        case emptyItemList
        case unexpectedItems
        case noApplicationItems

        public var explanation: String {
            switch self {
            case .noItemList: "The Dock has no item list HoverDock can read."
            case .emptyItemList: "The Dock's item list is empty."
            case .unexpectedItems: "The Dock's items are not in the form HoverDock expects."
            case .noApplicationItems: "The Dock lists no apps HoverDock can read."
            }
        }
    }

    /// How long to wait before looking for the Dock's list again after `failures` failed tries, or nil to
    /// stop until the Dock restarts: half a second at first, then doubling, for about half a minute.
    public static func retryDelay(afterFailures failures: Int) -> TimeInterval? {
        (0..<6).contains(failures) ? 0.5 * TimeInterval(1 << failures) : nil
    }

    /// Returns the index of the Dock's item list among the application element's children.
    public static func locateItemList(in children: [AXNodeSnapshot]) -> Result<Int, Problem> {
        guard let index = children.firstIndex(where: { $0.role == "AXList" }) else { return .failure(.noItemList) }
        let items = children[index].children ?? []
        guard !items.isEmpty else { return .failure(.emptyItemList) }
        let dockItems = items.compactMap(DockItem.init(snapshot:))
        // Allow the odd unknown element, but most children must be Dock items.
        guard dockItems.count * 10 >= items.count * 9 else { return .failure(.unexpectedItems) }
        guard dockItems.contains(where: { $0.kind == .application && $0.url != nil }) else {
            return .failure(.noApplicationItems)
        }
        return .success(index)
    }
}
