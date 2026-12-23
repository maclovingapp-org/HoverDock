import Foundation

/// An sRGB colour as a hex value, with WCAG relative luminance and contrast.
public struct RGB: Sendable, Equatable, Hashable, CustomStringConvertible {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public var hex: String {
        String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }

    public var description: String { hex }

    /// WCAG 2.x relative luminance.
    public var luminance: Double {
        func channel(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    /// WCAG contrast ratio, 1...21.
    public func contrast(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// This colour laid over `background` at `alpha`.
    public func over(_ background: RGB, alpha: Double) -> RGB {
        RGB(red: red * alpha + background.red * (1 - alpha),
            green: green * alpha + background.green * (1 - alpha),
            blue: blue * alpha + background.blue * (1 - alpha))
    }
}

/// HoverDock's colours by role, taken from its icon: warm gallery paper, one dark ink, and the small
/// vermilion dot galleries use to mark a picture. Light is "day", dark is "night". The app turns these
/// into dynamic colours in `DesignSystem.swift`; tests check every pairing for WCAG AA.
public struct Palette: Sendable, Equatable {
    /// The strip and the Settings window.
    public var wall: RGB
    /// Card mats, label tabs, raised panels.
    public var card: RGB
    /// Thumbnail wells, text fields, the selected sidebar row.
    public var well: RGB
    /// Text, glyphs, primary fills. The one dark ink.
    public var ink: RGB
    /// Secondary text.
    public var ink2: RGB
    /// Notes, captions, catalogue numbers.
    public var ink3: RGB
    /// Decorative hairlines (card borders, separators). Not used where a boundary must be seen.
    public var hairline: RGB
    /// Control boundaries that must be seen: switch tracks, fields, unselected segments.
    public var rule: RGB
    /// The gallery dot: the current window, focus rings, the selected section.
    public var accent: RGB
    /// Text and glyphs on an ink fill.
    public var onInk: RGB

    public static let day = Palette(
        wall: RGB(hex: 0xEFEAE1), card: RGB(hex: 0xF9F6F0), well: RGB(hex: 0xE4DDD1),
        ink: RGB(hex: 0x1F1D1A), ink2: RGB(hex: 0x534D46), ink3: RGB(hex: 0x635C53),
        hairline: RGB(hex: 0xD2CABC), rule: RGB(hex: 0x857D70), accent: RGB(hex: 0xA8371F),
        onInk: RGB(hex: 0xF9F6F0)
    )

    public static let night = Palette(
        wall: RGB(hex: 0x191816), card: RGB(hex: 0x23211E), well: RGB(hex: 0x2E2B27),
        ink: RGB(hex: 0xEFE8DC), ink2: RGB(hex: 0xC4BBAD), ink3: RGB(hex: 0xADA496),
        hairline: RGB(hex: 0x3B3732), rule: RGB(hex: 0x857D70), accent: RGB(hex: 0xEC8A72),
        onInk: RGB(hex: 0x191816)
    )

    /// Increase Contrast: secondary text becomes ink, hairlines become rules, rules become ink.
    public var increasedContrast: Palette {
        var p = self
        p.ink2 = ink
        p.ink3 = ink2
        p.hairline = rule
        p.rule = ink
        return p
    }

    /// The surfaces text and controls sit on.
    public var surfaces: [(name: String, color: RGB)] {
        [("wall", wall), ("card", card), ("well", well)]
    }

    public var texts: [(name: String, color: RGB)] {
        [("ink", ink), ("ink2", ink2), ("ink3", ink3), ("accent", accent)]
    }

    /// Boundaries and indicators that need 3:1.
    public var indicators: [(name: String, color: RGB)] {
        [("rule", rule), ("ink", ink), ("accent", accent)]
    }
}
