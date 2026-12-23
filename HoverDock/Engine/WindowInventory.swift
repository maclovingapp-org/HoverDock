import AppKit
import ApplicationServices
import HoverDockCore

/// One app's windows, ready for a strip: the cards, the live Accessibility elements behind them, and the
/// app's New Window command when it has no windows.
struct AppWindows: Sendable {
    var pid: pid_t
    var appName: String
    var bundleID: String?
    var bundleURL: URL?
    var isHidden: Bool
    var cards: [PreviewWindow]
    /// The app's Accessibility windows, indexed by `PreviewWindow.axIndex`.
    var elements: [AXElement]
    /// The menu item that opens a new window, when the app has none open and offers one.
    var newWindow: NewWindowAction?

    struct NewWindowAction: Sendable {
        var title: String
        var item: AXElement
    }

    func element(for card: PreviewWindow) -> AXElement? {
        guard let i = card.axIndex, elements.indices.contains(i) else { return nil }
        return elements[i]
    }
}

/// Reads an app's windows from Accessibility and the window server, off the main thread.
enum WindowInventory {
    struct Request: Sendable {
        var pid: pid_t
        var appName: String
        var bundleID: String?
        var bundleURL: URL?
        var isHidden: Bool
        var dockDisplay: DisplayInfo?
        var displays: [DisplayInfo]
        var options: WindowMerger.Options
    }

    @concurrent
    static func load(_ request: Request) async -> AppWindows {
        let app = AXElement.application(request.pid)
        let elements = app.elements(kAXWindowsAttribute)
        let snapshots = elements.enumerated().map { index, element in snapshot(element, index: index) }
        let server = serverWindows(pid: request.pid)
        let cards = WindowMerger.merge(
            ax: snapshots, cg: server, appName: request.appName, appIsHidden: request.isHidden,
            dockDisplay: request.dockDisplay, displays: request.displays, options: request.options
        )
        var result = AppWindows(
            pid: request.pid, appName: request.appName, bundleID: request.bundleID, bundleURL: request.bundleURL,
            isHidden: request.isHidden, cards: cards, elements: elements, newWindow: nil
        )
        if cards.isEmpty { result.newWindow = newWindowCommand(app) }
        return result
    }

    static func snapshot(_ window: AXElement, index: Int) -> AXWindowSnapshot {
        let v = window.values([
            kAXTitleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXSubroleAttribute, kAXMinimizedAttribute,
            kAXMainAttribute, AXName.fullScreen, kAXCloseButtonAttribute, kAXMinimizeButtonAttribute,
        ])
        let origin = v[1].flatMap(AXElement.point) ?? .zero
        let size = v[2].flatMap(AXElement.size) ?? .zero
        return AXWindowSnapshot(
            index: index,
            title: (v[0] as? String) ?? "",
            frame: CGRect(origin: origin, size: size),
            subrole: v[3] as? String,
            isMinimized: (v[4] as? NSNumber)?.boolValue ?? false,
            isMain: (v[5] as? NSNumber)?.boolValue ?? false,
            isFullScreen: (v[6] as? NSNumber)?.boolValue ?? false,
            hasCloseButton: v[7] != nil,
            hasMinimizeButton: v[8] != nil
        )
    }

    /// The window server's list for one app, front to back. Titles are there only with Screen Recording.
    static func serverWindows(pid: pid_t) -> [CGWindowSnapshot] {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard (info[kCGWindowOwnerPID as String] as? Int32) == pid,
                  let number = info[kCGWindowNumber as String] as? UInt32,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { return nil }
            return CGWindowSnapshot(
                id: number, pid: pid,
                layer: info[kCGWindowLayer as String] as? Int ?? 0,
                bounds: bounds,
                isOnScreen: info[kCGWindowIsOnscreen as String] as? Bool ?? false,
                title: info[kCGWindowName as String] as? String,
                alpha: info[kCGWindowAlpha as String] as? Double ?? 1
            )
        }
    }

    /// The app's own New Window command: the enabled Command-N item in its File menu.
    static func newWindowCommand(_ app: AXElement) -> AppWindows.NewWindowAction? {
        guard let menuBar = app.element(kAXMenuBarAttribute) else { return nil }
        let topLevel = menuBar.elements(kAXChildrenAttribute)
        guard topLevel.count > 1, let fileMenu = topLevel[1].elements(kAXChildrenAttribute).first else { return nil }
        let menuTitle = topLevel[1].string(kAXTitleAttribute) ?? ""
        var pairs: [(MenuItemSnapshot, AXElement)] = []
        for item in fileMenu.elements(kAXChildrenAttribute).prefix(60) {
            let v = item.values([kAXTitleAttribute, AXName.menuItemCmdChar, AXName.menuItemCmdModifiers, kAXEnabledAttribute])
            guard let title = v[0] as? String, !title.isEmpty else { continue }
            let snapshot = MenuItemSnapshot(
                path: [menuTitle], title: title, commandKey: v[1] as? String,
                modifiers: (v[2] as? NSNumber)?.intValue ?? 0, isEnabled: (v[3] as? NSNumber)?.boolValue ?? false,
                topLevelIndex: 1
            )
            pairs.append((snapshot, item))
        }
        guard let found = NewWindowCommand.find(in: pairs.map(\.0)),
              let element = pairs.first(where: { $0.0 == found })?.1 else { return nil }
        return AppWindows.NewWindowAction(title: found.title, item: element)
    }
}

extension DisplayInfo {
    /// The current displays in top-left coordinates.
    @MainActor static func current() -> [DisplayInfo] {
        guard let primary = NSScreen.screens.first else { return [] }
        let primaryHeight = primary.frame.height
        return NSScreen.screens.map { screen in
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            let menuBar = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
            return DisplayInfo(id: id, name: screen.localizedName, frame: screen.frame.flippedVertically(primaryHeight: primaryHeight), menuBarHeight: menuBar)
        }
    }
}
