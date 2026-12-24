import AppKit
import ApplicationServices
import HoverDockCore
import SwiftUI
import Testing
@testable import HoverDock

@Suite("Native interface")
@MainActor
struct NativeInterfaceTests {
    @Test("The menu bar icon is a template SF Symbol with a spoken name")
    func menuBarIcon() {
        #expect(MenuBarIcon.image(paused: false).isTemplate)
        #expect(MenuBarIcon.image(paused: false).accessibilityDescription == "HoverDock")
        #expect(MenuBarIcon.image(paused: true).accessibilityDescription == "HoverDock, paused")
        for name in ["dock.rectangle", "pause.rectangle", "macwindow", "minus.rectangle", "rectangle.dashed",
                     "plus.rectangle.on.rectangle", "arrow.up.right", "minus", "xmark"] {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name) isn't an SF Symbol")
        }
        for section in AppModel.Section.allCases {
            #expect(NSImage(systemSymbolName: section.systemImage, accessibilityDescription: nil) != nil, "\(section.systemImage) isn't an SF Symbol")
        }
    }

    @Test("Settings search finds a category by its title or by a setting's name")
    func settingsSearch() {
        #expect(AppModel.Section.allCases.allSatisfy { $0.matches("") })
        #expect(AppModel.Section.allCases.filter { $0.matches("peek") } == [.behaviour])
        #expect(AppModel.Section.allCases.filter { $0.matches("card size") } == [.previews])
        #expect(AppModel.Section.allCases.filter { $0.matches("screen recording") } == [.previews, .permissions])
        #expect(AppModel.Section.allCases.filter { $0.matches("EXCLUSIONS") } == [.exclusions])
        #expect(AppModel.Section.allCases.filter { $0.matches("zzz") }.isEmpty)
    }

    @Test("The Settings sidebar lists every category")
    func settingsSidebar() async throws {
        let host = NSHostingController(rootView: SettingsView(model: AppModel.shared, macloving: MaclovingService.shared))
        host.sceneBridgingOptions = [.toolbars, .title]
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .resizable, .fullSizeContentView]
        window.setContentSize(NSSize(width: 760, height: 560))
        window.alphaValue = 0.01
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .seconds(1.5))
        let tables = Self.descendants(of: window.contentView!.superview!).compactMap { $0 as? NSTableView }
        let rows = tables.map(\.numberOfRows).max() ?? 0
        #expect(rows == AppModel.Section.allCases.count, "sidebar rows: \(rows) in \(tables.count) tables")
    }

    private static func descendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }

    @Test("Permissions report the same Accessibility state as the system")
    func permissionsMatchSystem() {
        let permissions = Permissions()
        permissions.refresh()
        #expect(permissions.accessibility == AXIsProcessTrusted())
        #expect(permissions.screenRecording == CGPreflightScreenCaptureAccess())
        #expect(permissions.resetState == .idle)
    }

    @Test("Settings categories use the compact Macloving sidebar scale and fit a 28 pt row")
    func compactSidebarRow() {
        #expect(SettingsSidebarRow.labelSize == 13)
        #expect(SettingsSidebarRow.symbolSize == 14)
        #expect(SettingsSidebarRow.iconColumn == 18)
        for section in AppModel.Section.allCases {
            let host = NSHostingView(rootView: SettingsSidebarRow(section: section))
            #expect(host.fittingSize.height <= 28, "\(section.title) row is \(host.fittingSize.height) pt tall")
            #expect(host.fittingSize.width < 180, "\(section.title) doesn't fit the sidebar's minimum width")
        }
    }

    @Test("Motion is named once: leaving is faster than arriving, and Reduce Motion substitutes a short fade")
    func motionTokens() {
        #expect(StripMotion.disappear < StripMotion.appear)
        #expect(StripMotion.appear <= 0.25)
        #expect(StripMotion.reducedFade <= 0.1)
        #expect(StripMotion.hover(reduceMotion: true) != StripMotion.hover(reduceMotion: false))
        #expect(StripMotion.hover(reduceMotion: true) == .easeOut(duration: 0.1))
    }
}

@Suite("Strip model")
@MainActor
struct StripModelTests {
    @Test("Sample strips size their panel from the shared layout")
    func sampleLayout() {
        let model = StripModel()
        SampleStrip.fill(model, thumbnails: true, cardSize: .medium, textScale: 1, count: 3, edge: .bottom)
        #expect(model.layout.arrangement == .row)
        #expect(model.cards.count == 3)
        #expect(model.thumbnails.count == 3)
        #expect(model.countText == "3 windows")
        SampleStrip.fill(model, thumbnails: false, cardSize: .medium, textScale: 1, count: 1, edge: .left)
        #expect(model.layout.arrangement == .list)
        #expect(model.thumbnails.isEmpty)
        #expect(model.countText == "1 window")
    }

    @Test("Middle-click hit testing finds the card under the pointer")
    func hitTesting() {
        let model = StripModel()
        SampleStrip.fill(model, thumbnails: true, cardSize: .small, textScale: 1, count: 2, edge: .bottom)
        model.cardFrames = ["sample0": CGRect(x: 12, y: 42, width: 156, height: 150), "sample1": CGRect(x: 182, y: 42, width: 156, height: 150)]
        #expect(model.card(at: CGPoint(x: 200, y: 100))?.id == "sample1")
        #expect(model.card(at: CGPoint(x: 5, y: 5)) == nil)
    }
}

@Suite("Accessibility, read-only, on this Mac")
@MainActor
struct LiveAccessibilityTests {
    @Test("The real Dock has the structure HoverDock expects", .enabled(if: AXIsProcessTrusted()))
    func realDock() throws {
        let dock = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first)
        let app = AXElement.application(dock.processIdentifier)
        let children = app.elements(kAXChildrenAttribute).map { child in
            AXNodeSnapshot(role: child.string(kAXRoleAttribute), children: child.elements(kAXChildrenAttribute).map(DockWatcher.snapshot))
        }
        let index = try DockStructure.locateItemList(in: children).get()
        let items = (children[index].children ?? []).compactMap(DockItem.init(snapshot:))
        #expect(items.contains { $0.title == "Finder" && $0.isPreviewable })
    }

    @Test("Finder's windows load through Accessibility and the window server", .enabled(if: AXIsProcessTrusted()))
    func finderWindows() async throws {
        let finder = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first)
        let request = WindowInventory.Request(
            pid: finder.processIdentifier, appName: "Finder", bundleID: finder.bundleIdentifier, bundleURL: finder.bundleURL,
            isHidden: finder.isHidden, dockDisplay: DisplayInfo.current().first, displays: DisplayInfo.current(),
            options: WindowMerger.Options()
        )
        let windows = await WindowInventory.load(request)
        #expect(windows.pid == finder.processIdentifier)
        for card in windows.cards where card.axIndex != nil {
            #expect(windows.element(for: card) != nil)
        }
    }
}

@Suite("Accessibility values")
struct AXElementTests {
    @Test("Only real elements are accepted where an app should report windows or buttons")
    func typeChecks() {
        #expect(AXElement.from("not a window" as NSString) == nil)
        #expect(AXElement.from(NSNumber(value: 7)) == nil)
        #expect(AXElement.from(AXUIElementCreateApplication(getpid())) != nil)
        #expect(AXElement.point("x" as NSString) == nil)
        var size = CGSize(width: 1, height: 2)
        let value = AXValueCreate(.cgSize, &size)!
        #expect(AXElement.point(value) == nil)
        #expect(AXElement.size(value) == size)
    }
}
