import Foundation
import Testing
@testable import HoverDockCore

@Suite("Reading the Dock")
struct DockStructureTests {
    @Test("The recorded Dock has the expected shape")
    func recordedDock() throws {
        let children = try Fixture.dockChildren()
        let index = try DockStructure.locateItemList(in: children).get()
        let items = (children[index].children ?? []).compactMap(DockItem.init(snapshot:))
        #expect(items.count == children[index].children?.count)
        let finder = try #require(items.first)
        #expect(finder.title == "Finder")
        #expect(finder.kind == .application)
        #expect(finder.url?.lastPathComponent == "Finder.app")
        #expect(finder.isPreviewable)
    }

    @Test("Only running apps are previewable; folders, separators and the Trash keep the Dock's behaviour")
    func previewable() throws {
        let children = try Fixture.dockChildren()
        let list = children[try DockStructure.locateItemList(in: children).get()]
        let items = (list.children ?? []).compactMap(DockItem.init(snapshot:))
        for item in items {
            switch item.kind {
            case .application: #expect(item.isPreviewable == item.isRunning)
            default: #expect(!item.isPreviewable)
            }
        }
        #expect(items.contains { $0.kind == .trash })
        #expect(items.contains { $0.kind == .folder })
        #expect(items.contains { $0.kind == .separator })
        #expect(items.contains { $0.kind == .application && !$0.isRunning })
    }

    @Test("Two readings of a magnifying icon are the same item")
    func identityIgnoresFrame() {
        let url = URL(fileURLWithPath: "/Applications/Safari.app")
        let a = DockItem(kind: .application, title: "Safari", url: url, frame: CGRect(x: 0, y: 0, width: 48, height: 48), isRunning: true)
        let b = DockItem(kind: .application, title: "Safari", url: url, frame: CGRect(x: -10, y: -30, width: 96, height: 96), isRunning: true)
        #expect(a == b)
        #expect(a.hashValue == b.hashValue)
    }

    @Test("An unfamiliar Dock is reported, not guessed at")
    func unexpectedShapes() {
        #expect(DockStructure.locateItemList(in: []) == .failure(.noItemList))
        #expect(DockStructure.locateItemList(in: [AXNodeSnapshot(role: "AXList", children: [])]) == .failure(.emptyItemList))
        let strangers = (0..<5).map { _ in AXNodeSnapshot(role: "AXButton", frame: .zero) }
        #expect(DockStructure.locateItemList(in: [AXNodeSnapshot(role: "AXList", children: strangers)]) == .failure(.unexpectedItems))
        let folders = [AXNodeSnapshot(role: "AXDockItem", subrole: "AXFolderDockItem", title: "Downloads", frame: .zero)]
        #expect(DockStructure.locateItemList(in: [AXNodeSnapshot(role: "AXList", children: folders)]) == .failure(.noApplicationItems))
    }
}
