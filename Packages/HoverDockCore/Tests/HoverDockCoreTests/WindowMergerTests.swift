import CoreGraphics
import Testing
@testable import HoverDockCore

@Suite("Merging window lists into cards")
struct WindowMergerTests {
    let pid: Int32 = 501
    let a = CGRect(x: 100, y: 100, width: 900, height: 600)
    let b = CGRect(x: 300, y: 200, width: 700, height: 500)
    let c = CGRect(x: 50, y: 80, width: 640, height: 480)

    @Test("Visible windows keep the app's front-to-back order and get window numbers")
    func orderAndMatching() {
        let ax = [
            AXWindowSnapshot(index: 0, title: "Report.md", frame: a, isMain: true),
            AXWindowSnapshot(index: 1, title: "Notes.md", frame: b),
        ]
        let cg = [
            CGWindowSnapshot(id: 20, pid: pid, bounds: b, isOnScreen: true, title: "Notes.md"),
            CGWindowSnapshot(id: 10, pid: pid, bounds: a, isOnScreen: true, title: "Report.md"),
        ]
        let cards = WindowMerger.merge(ax: ax, cg: cg, appName: "Editor", appIsHidden: false, dockDisplay: builtIn, displays: [builtIn])
        #expect(cards.map(\.title) == ["Report.md", "Notes.md"])
        #expect(cards.map(\.windowID) == [10, 20])
        #expect(cards.allSatisfy { $0.location == .here })
        #expect(cards[0].isMain)
    }

    @Test("Without Screen Recording the window server has no titles; frames still match")
    func untitledServerList() {
        let ax = [AXWindowSnapshot(index: 0, title: "Inbox", frame: a), AXWindowSnapshot(index: 1, title: "Draft", frame: b)]
        let cg = [CGWindowSnapshot(id: 7, pid: pid, bounds: a, isOnScreen: true), CGWindowSnapshot(id: 8, pid: pid, bounds: b, isOnScreen: true)]
        let cards = WindowMerger.merge(ax: ax, cg: cg, appName: "Mail", appIsHidden: false, dockDisplay: builtIn, displays: [builtIn])
        #expect(cards.map(\.windowID) == [7, 8])
    }

    @Test("Two windows with the same frame match by title")
    func sameFrameDifferentTitles() {
        let ax = [AXWindowSnapshot(index: 0, title: "Two", frame: a), AXWindowSnapshot(index: 1, title: "One", frame: a)]
        let cg = [CGWindowSnapshot(id: 1, pid: pid, bounds: a, isOnScreen: true, title: "One"),
                  CGWindowSnapshot(id: 2, pid: pid, bounds: a, isOnScreen: true, title: "Two")]
        let cards = WindowMerger.merge(ax: ax, cg: cg, appName: "X", appIsHidden: false, dockDisplay: builtIn, displays: [builtIn])
        #expect(cards.map(\.windowID) == [2, 1])
    }

    @Test("Minimized windows come last and can't be minimized again")
    func minimizedLast() {
        let ax = [
            AXWindowSnapshot(index: 0, title: "Old", frame: c, isMinimized: true),
            AXWindowSnapshot(index: 1, title: "Front", frame: a),
        ]
        let cards = WindowMerger.merge(ax: ax, cg: [], appName: "X", appIsHidden: false, dockDisplay: builtIn, displays: [builtIn])
        #expect(cards.map(\.title) == ["Front", "Old"])
        #expect(cards[1].location == .minimized)
        #expect(!cards[1].canMinimize)
        #expect(!cards[1].canPeek)
        let hidden = WindowMerger.merge(ax: ax, cg: [], appName: "X", appIsHidden: false, dockDisplay: builtIn, displays: [builtIn],
                                        options: .init(includeMinimized: false))
        #expect(hidden.map(\.title) == ["Front"])
    }

    @Test("Windows on other Spaces come from the window server, when it has titles")
    func otherSpaces() {
        let ax = [AXWindowSnapshot(index: 0, title: "Here", frame: a)]
        let cg = [
            CGWindowSnapshot(id: 1, pid: pid, bounds: a, isOnScreen: true, title: "Here"),
            CGWindowSnapshot(id: 2, pid: pid, bounds: b, isOnScreen: false, title: "Elsewhere"),
            CGWindowSnapshot(id: 3, pid: pid, bounds: b, isOnScreen: false, title: nil),
            CGWindowSnapshot(id: 4, pid: pid, bounds: CGRect(x: 0, y: 0, width: 1728, height: 33), isOnScreen: false, title: "Strip"),
            CGWindowSnapshot(id: 5, pid: pid, layer: 3, bounds: b, isOnScreen: false, title: "Panel"),
            CGWindowSnapshot(id: 6, pid: pid, bounds: b, isOnScreen: false, title: "Ghost", alpha: 0),
        ]
        let cards = WindowMerger.merge(ax: ax, cg: cg, appName: "X", appIsHidden: false, dockDisplay: builtIn, displays: [builtIn])
        #expect(cards.map(\.title) == ["Here", "Elsewhere"])
        #expect(cards[1].location == .otherSpace)
        #expect(cards[1].axIndex == nil)
        #expect(!cards[1].canClose)
        let off = WindowMerger.merge(ax: ax, cg: cg, appName: "X", appIsHidden: false, dockDisplay: builtIn, displays: [builtIn],
                                     options: .init(includeOtherSpaces: false))
        #expect(off.count == 1)
    }

    @Test("A hidden app's windows say so, and offscreen leftovers are not mistaken for other Spaces")
    func hiddenApp() {
        let ax = [AXWindowSnapshot(index: 0, title: "Doc", frame: a)]
        let cg = [CGWindowSnapshot(id: 1, pid: pid, bounds: a, isOnScreen: false, title: "Doc"),
                  CGWindowSnapshot(id: 2, pid: pid, bounds: b, isOnScreen: false, title: "Other")]
        let cards = WindowMerger.merge(ax: ax, cg: cg, appName: "X", appIsHidden: true, dockDisplay: builtIn, displays: [builtIn])
        #expect(cards.map(\.title) == ["Doc"])
        #expect(cards[0].location == .hidden)
    }

    @Test("A window on another display names that display")
    func otherDisplay() {
        let onStudio = CGRect(x: -1800, y: 100, width: 800, height: 600)
        let ax = [AXWindowSnapshot(index: 0, title: "Far", frame: onStudio), AXWindowSnapshot(index: 1, title: "Near", frame: a)]
        let cards = WindowMerger.merge(ax: ax, cg: [], appName: "X", appIsHidden: false, dockDisplay: builtIn, displays: [builtIn, studio])
        #expect(cards[0].location == .otherDisplay("Studio Display"))
        #expect(cards[0].location.note == "On Studio Display")
        #expect(cards[0].canPeek)
        #expect(cards[1].location.note == nil)
    }

    @Test("Palettes, sheets of other kinds and tiny windows are left out; untitled windows use the app's name")
    func filtering() {
        let ax = [
            AXWindowSnapshot(index: 0, title: "", frame: a),
            AXWindowSnapshot(index: 1, title: "Colors", frame: b, subrole: "AXFloatingWindow"),
            AXWindowSnapshot(index: 2, title: "Tiny", frame: CGRect(x: 0, y: 0, width: 60, height: 40)),
            AXWindowSnapshot(index: 3, title: "Save changes?", frame: c, subrole: "AXDialog"),
        ]
        let cards = WindowMerger.merge(ax: ax, cg: [], appName: "Pages", appIsHidden: false, dockDisplay: builtIn, displays: [builtIn])
        #expect(cards.map(\.title) == ["Pages", "Save changes?"])
    }

    @Test("On the recorded window list, only large, titled, offscreen windows count as other Spaces")
    func recordedList() throws {
        let all = try Fixture.windowServer()
        for pid in Set(all.map(\.pid)) {
            let cg = all.filter { $0.pid == pid }
            let cards = WindowMerger.merge(ax: [], cg: cg, appName: "App", appIsHidden: false, dockDisplay: builtIn, displays: [builtIn])
            for card in cards {
                let source = try #require(cg.first { $0.id == card.windowID })
                #expect(source.layer == 0 && !source.isOnScreen && source.alpha > 0)
                #expect(source.bounds.width >= 120 && source.bounds.height >= 80)
                #expect(!(source.title ?? "").isEmpty)
            }
        }
    }
}
