import CoreGraphics
import Testing
@testable import HoverDockCore

@Suite("Strip layout")
struct StripLayoutTests {
    let room = CGSize(width: 1700, height: 900)

    @Test("A bottom Dock lays thumbnails in a row sized to its cards")
    func row() {
        let l = StripLayout.compute(windowCount: 3, edge: .bottom, thumbnails: true, cardSize: .medium, available: room)
        let m = l.metrics
        #expect(l.arrangement == .row)
        #expect(l.size.width == 3 * m.cardSize.width + 2 * m.cardSpacing + 2 * m.padding)
        #expect(l.size.height == m.cardSize.height + 2 * m.padding + m.headerHeight + m.headerGap)
        #expect(!l.scrolls)
    }

    @Test("A side Dock stacks them")
    func column() {
        let l = StripLayout.compute(windowCount: 2, edge: .left, thumbnails: true, cardSize: .small, available: room)
        #expect(l.arrangement == .column)
        #expect(l.size.width == l.metrics.cardSize.width + 2 * l.metrics.padding)
    }

    @Test("Many windows scroll instead of running off the display")
    func scrolls() {
        let l = StripLayout.compute(windowCount: 40, edge: .bottom, thumbnails: true, cardSize: .large, available: room)
        #expect(l.scrolls)
        #expect(l.size.width == room.width)
        let list = StripLayout.compute(windowCount: 40, edge: .left, thumbnails: false, cardSize: .large, available: room)
        #expect(list.arrangement == .list)
        #expect(list.scrolls)
        #expect(list.size.height == room.height)
    }

    @Test("Titles only is a list whatever the Dock's edge")
    func titlesOnly() {
        for edge in DockEdge.allCases {
            #expect(StripLayout.compute(windowCount: 4, edge: edge, thumbnails: false, cardSize: .medium, available: room).arrangement == .list)
        }
    }

    @Test("No windows gives the quiet empty card")
    func empty() {
        let l = StripLayout.compute(windowCount: 0, edge: .right, thumbnails: true, cardSize: .medium, available: room)
        #expect(l.arrangement == .empty)
        #expect(l.size.width == l.metrics.emptyCardSize.width + 2 * l.metrics.padding)
    }

    @Test("Card sizes grow with the setting")
    func sizes() {
        let widths = CardSize.allCases.map { StripMetrics(cardSize: $0).cardSize.width }
        #expect(widths == widths.sorted())
        #expect(Set(widths).count == 3)
    }
}

@Suite("Larger text")
struct LargerTextTests {
    @Test("Label tabs and rows grow with the text; thumbnails don't")
    func grows() {
        let standard = StripMetrics(cardSize: .medium)
        let larger = StripMetrics(cardSize: .medium, textScale: TextSize.larger.scale)
        #expect(larger.well == standard.well)
        #expect(larger.labelHeight > standard.labelHeight)
        #expect(larger.rowHeight > standard.rowHeight)
        let l = StripLayout.compute(windowCount: 2, edge: .bottom, thumbnails: true, cardSize: .medium,
                                    available: CGSize(width: 1600, height: 900), textScale: 1.3)
        #expect(l.size.height == larger.cardSize.height + 2 * larger.padding + larger.headerHeight + larger.headerGap)
    }
}
