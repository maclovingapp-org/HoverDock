import Foundation
import Testing
@testable import HoverDockCore

@Suite("Thumbnail cache")
struct CacheTests {
    @Test("Entries expire and the least recently used goes first")
    func expiryAndEviction() {
        var cache = ExpiringCache<Int, String>(lifetime: 3, capacity: 2)
        let t0 = Date(timeIntervalSinceReferenceDate: 0)
        cache.insert("a", for: 1, now: t0)
        cache.insert("b", for: 2, now: t0.addingTimeInterval(1))
        #expect(cache.value(for: 1, now: t0.addingTimeInterval(2)) == "a") // touches 1
        cache.insert("c", for: 3, now: t0.addingTimeInterval(2))
        #expect(cache.count == 2)
        #expect(cache.value(for: 2, now: t0.addingTimeInterval(2)) == nil, "2 was least recently used")
        #expect(cache.value(for: 1, now: t0.addingTimeInterval(3.5)) == nil, "expired")
        #expect(cache.value(for: 1, now: t0.addingTimeInterval(3.5), maxAge: 600) == "a", "kept for minimised windows")
        cache.prune(olderThan: 1, now: t0.addingTimeInterval(10))
        #expect(cache.count == 0)
    }
}

@Suite("New Window command")
struct NewWindowCommandTests {
    func item(_ title: String, key: String? = "N", modifiers: Int = 0, enabled: Bool = true, menu: Int = 1) -> MenuItemSnapshot {
        MenuItemSnapshot(path: ["File"], title: title, commandKey: key, modifiers: modifiers, isEnabled: enabled, topLevelIndex: menu)
    }

    @Test("Prefers a Command-N item that names a window")
    func prefersWindow() {
        let items = [item("New Tab", key: "T"), item("New Document"), item("New Finder Window")]
        #expect(NewWindowCommand.find(in: items)?.title == "New Finder Window")
    }

    @Test("Falls back to the File menu's Command-N in any language")
    func anyLanguage() {
        #expect(NewWindowCommand.find(in: [item("Nouveau document")])?.title == "Nouveau document")
    }

    @Test("Ignores disabled items, other modifiers and other menus")
    func ignores() {
        let items = [item("New", enabled: false), item("New Private Window", modifiers: 1), item("New Note", menu: 3)]
        #expect(NewWindowCommand.find(in: items) == nil)
    }
}

@Suite("Colour contrast (WCAG AA)")
struct PaletteTests {
    static let palettes: [(String, Palette)] = [
        ("day", .day), ("night", .night), ("day+contrast", Palette.day.increasedContrast), ("night+contrast", Palette.night.increasedContrast),
    ]

    @Test("Every text colour reaches 4.5:1 on every surface", arguments: palettes.map(\.0))
    func text(name: String) {
        let p = Self.palettes.first { $0.0 == name }!.1
        for surface in p.surfaces {
            for text in p.texts {
                let ratio = text.color.contrast(with: surface.color)
                #expect(ratio >= 4.5, "\(name): \(text.name) on \(surface.name) is \(ratio)")
            }
        }
        #expect(p.onInk.contrast(with: p.ink) >= 4.5)
    }

    @Test("Control boundaries, indicators and focus rings reach 3:1", arguments: palettes.map(\.0))
    func indicators(name: String) {
        let p = Self.palettes.first { $0.0 == name }!.1
        for surface in p.surfaces {
            for mark in p.indicators {
                let ratio = mark.color.contrast(with: surface.color)
                #expect(ratio >= 3, "\(name): \(mark.name) on \(surface.name) is \(ratio)")
            }
        }
    }

    @Test("Contrast is computed the WCAG way")
    func formula() {
        #expect(abs(RGB(hex: 0x000000).contrast(with: RGB(hex: 0xFFFFFF)) - 21) < 0.01)
        #expect(abs(RGB(hex: 0x777777).contrast(with: RGB(hex: 0xFFFFFF)) - 4.48) < 0.01)
    }
}
