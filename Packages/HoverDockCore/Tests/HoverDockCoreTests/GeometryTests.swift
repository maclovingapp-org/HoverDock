import CoreGraphics
import Testing
@testable import HoverDockCore

@Suite("Dock geometry and strip placement")
struct GeometryTests {
    @Test("The recorded bottom Dock is detected as bottom")
    func recordedDockIsBottom() throws {
        let list = try #require(Fixture.dockChildren().first { $0.role == "AXList" }?.frame)
        #expect(DockEdge.detect(listFrame: list, screenFrame: builtIn.frame) == .bottom)
    }

    @Test("Side Docks are told apart by which half of the display they sit in")
    func sideDocks() {
        let left = CGRect(x: 0, y: 200, width: 70, height: 700)
        let right = CGRect(x: 1658, y: 200, width: 70, height: 700)
        #expect(DockEdge.detect(listFrame: left, screenFrame: builtIn.frame) == .left)
        #expect(DockEdge.detect(listFrame: right, screenFrame: builtIn.frame) == .right)
        // On a display left of the primary one, with negative coordinates.
        let leftOnStudio = CGRect(x: -2560, y: 300, width: 64, height: 600)
        #expect(DockEdge.detect(listFrame: leftOnStudio, screenFrame: studio.frame) == .left)
    }

    @Test("A bottom strip is centred on the icon and sits just above the Dock")
    func bottomPlacement() throws {
        let children = try Fixture.dockChildren()
        let list = try #require(children.first { $0.role == "AXList" })
        let finder = try #require(list.children?.compactMap(DockItem.init(snapshot:)).first { $0.title == "Notes" })
        let size = CGSize(width: 400, height: 200)
        let rect = StripPlacement.frame(size: size, item: finder.frame, list: list.frame!, edge: .bottom, display: builtIn)
        #expect(abs(rect.midX - finder.frame.midX) <= 1)
        #expect(rect.maxY <= min(list.frame!.minY, finder.frame.minY) - StripPlacement.gap + 1)
        #expect(rect.maxY >= min(list.frame!.minY, finder.frame.minY) - StripPlacement.gap - 1)
        #expect(builtIn.usableFrame.contains(rect))
    }

    @Test("A strip for the first icon is pushed back on screen")
    func clampsToDisplay() {
        let item = CGRect(x: 4, y: 1050, width: 52, height: 64)
        let list = CGRect(x: 0, y: 1048, width: 900, height: 69)
        let rect = StripPlacement.frame(size: CGSize(width: 600, height: 180), item: item, list: list, edge: .bottom, display: builtIn)
        #expect(rect.minX == StripPlacement.margin)
        #expect(builtIn.usableFrame.contains(rect))
    }

    @Test("Left and right strips sit beside the Dock, centred on the icon, below the menu bar")
    func sidePlacement() {
        let leftList = CGRect(x: 0, y: 150, width: 64, height: 800)
        let item = CGRect(x: 4, y: 40, width: 56, height: 56) // near the top: must clear the menu bar
        let left = StripPlacement.frame(size: CGSize(width: 230, height: 500), item: item, list: leftList, edge: .left, display: builtIn)
        #expect(left.minX >= leftList.maxX + StripPlacement.gap)
        #expect(left.minY >= builtIn.menuBarHeight + StripPlacement.margin)

        let rightList = CGRect(x: 1664, y: 150, width: 64, height: 800)
        let rItem = CGRect(x: 1668, y: 500, width: 56, height: 56)
        let right = StripPlacement.frame(size: CGSize(width: 230, height: 300), item: rItem, list: rightList, edge: .right, display: builtIn)
        #expect(right.maxX <= rightList.minX - StripPlacement.gap)
        #expect(abs(right.midY - rItem.midY) <= 1)
    }

    @Test("Magnification pushes the strip past the magnified icons")
    func magnification() {
        let list = CGRect(x: 0, y: 150, width: 64, height: 800)
        let item = CGRect(x: 0, y: 500, width: 64, height: 64)
        let prefs = DockPreferences(autohide: true, magnification: true, tileSize: 48, largeSize: 112)
        let plain = StripPlacement.frame(size: CGSize(width: 230, height: 300), item: item, list: list, edge: .left, display: builtIn)
        let magnified = StripPlacement.frame(size: CGSize(width: 230, height: 300), item: item, list: list, edge: .left, display: builtIn, preferences: prefs)
        #expect(magnified.minX - plain.minX == 64)
        // When the Dock already reports the icon grown, only the rest of the reach is added.
        let grown = CGRect(x: 0, y: 480, width: 100, height: 100)
        let partly = StripPlacement.frame(size: CGSize(width: 230, height: 300), item: grown, list: list, edge: .left, display: builtIn, preferences: prefs)
        #expect(partly.minX == list.maxX + 64 + StripPlacement.gap)
    }

    @Test("A Dock on a second display places the strip on that display")
    func secondDisplay() {
        let list = CGRect(x: -2000, y: 1170, width: 1400, height: 70)
        let item = CGRect(x: -1500, y: 1172, width: 64, height: 66)
        let rect = StripPlacement.frame(size: CGSize(width: 700, height: 220), item: item, list: list, edge: .bottom, display: studio)
        #expect(studio.usableFrame.contains(rect))
        #expect(DisplayInfo.display(for: rect, in: [builtIn, studio])?.id == studio.id)
    }

    @Test("Room beside the Dock")
    func availableSize() {
        let list = CGRect(x: 300, y: 1048, width: 1100, height: 69)
        let item = CGRect(x: 600, y: 1048, width: 64, height: 69)
        let room = StripPlacement.availableSize(edge: .bottom, item: item, list: list, display: builtIn, preferences: DockPreferences())
        #expect(room.width == builtIn.frame.width - 2 * StripPlacement.margin)
        #expect(room.height == 1048 - StripPlacement.gap - (builtIn.menuBarHeight + StripPlacement.margin))
    }

    @Test("Flipping between top-left and bottom-left coordinates is its own inverse")
    func flip() {
        let r = CGRect(x: 10, y: 20, width: 300, height: 100)
        let flipped = r.flippedVertically(primaryHeight: 1117)
        #expect(flipped == CGRect(x: 10, y: 997, width: 300, height: 100))
        #expect(flipped.flippedVertically(primaryHeight: 1117) == r)
    }

    @Test("The display holding most of a window is chosen; one off every display gets the nearest")
    func displayForWindow() {
        let mostlyStudio = CGRect(x: -400, y: 100, width: 600, height: 400)
        #expect(DisplayInfo.display(for: mostlyStudio, in: [builtIn, studio])?.id == studio.id)
        let lost = CGRect(x: 5000, y: 100, width: 100, height: 100)
        #expect(DisplayInfo.display(for: lost, in: [builtIn, studio])?.id == builtIn.id)
    }
}
