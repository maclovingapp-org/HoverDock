import AppKit
import HoverDockCore

/// Generated sample windows for the Settings preview, the onboarding illustration and Debug fixtures.
/// The thumbnails are drawn here (abstract pages, no real content), so they are safe to show anywhere.
@MainActor
enum SampleStrip {
    struct Sample {
        let title: String
        let location: WindowLocation
        let isMain: Bool
        let style: Int
    }

    static let samples: [Sample] = [
        Sample(title: "Field notes.rtf", location: .here, isMain: true, style: 0),
        Sample(title: "Itinerary.rtf", location: .here, isMain: false, style: 1),
        Sample(title: "Letter to Ana.rtf", location: .minimized, isMain: false, style: 2),
        Sample(title: "Reading list.rtf", location: .otherDisplay("Desk Display"), isMain: false, style: 3),
        Sample(title: "Garden plan.rtf", location: .otherSpace, isMain: false, style: 4),
        Sample(title: "Recipe cards.rtf", location: .here, isMain: false, style: 5),
    ]

    /// Fills `model` with `count` sample windows of a TextEdit-like app.
    static func fill(_ model: StripModel, thumbnails: Bool, cardSize: CardSize, textScale: CGFloat, count: Int, edge: DockEdge,
                     available: CGSize = CGSize(width: 1600, height: 900), appName: String = "TextEdit") {
        let chosen = Array(samples.prefix(count))
        model.appName = appName
        model.appIcon = appIcon(named: appName)
        model.cards = chosen.enumerated().map { index, sample in
            PreviewWindow(id: "sample\(index)", axIndex: index, windowID: nil, title: sample.title,
                          frame: CGRect(x: 0, y: 0, width: 800, height: 500), location: sample.location, isMain: sample.isMain,
                          canClose: sample.location != .otherSpace, canMinimize: sample.location == .here)
        }
        model.edge = edge
        model.textScale = textScale
        model.mode = thumbnails ? .thumbnails : .titlesByChoice
        model.newWindowTitle = count == 0 ? "New Document" : nil
        model.layout = StripLayout.compute(windowCount: count, edge: edge, thumbnails: thumbnails, cardSize: cardSize,
                                           available: available, textScale: textScale)
        model.thumbnails = thumbnails
            ? Dictionary(uniqueKeysWithValues: chosen.enumerated().map { ("sample\($0.offset)", page(style: $0.element.style)) })
            : [:]
    }

    static func appIcon(named name: String) -> NSImage {
        let id = name == "TextEdit" ? "com.apple.TextEdit" : name
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .application)
    }

    private static var pageCache: [Int: NSImage] = [:]

    /// An abstract document window: a title bar, a heading and lines of text, sometimes a picture block.
    static func page(style: Int) -> NSImage {
        if let cached = pageCache[style] { return cached }
        let size = NSSize(width: 480, height: 300)
        let accents: [NSColor] = [
            NSColor(srgbRed: 0.80, green: 0.72, blue: 0.58, alpha: 1), NSColor(srgbRed: 0.55, green: 0.64, blue: 0.70, alpha: 1),
            NSColor(srgbRed: 0.70, green: 0.60, blue: 0.66, alpha: 1), NSColor(srgbRed: 0.58, green: 0.68, blue: 0.56, alpha: 1),
            NSColor(srgbRed: 0.76, green: 0.62, blue: 0.50, alpha: 1), NSColor(srgbRed: 0.62, green: 0.62, blue: 0.74, alpha: 1),
        ]
        let accent = accents[style % accents.count]
        let image = NSImage(size: size, flipped: true) { rect in
            NSColor(srgbRed: 0.985, green: 0.98, blue: 0.97, alpha: 1).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
            NSColor(srgbRed: 0.93, green: 0.92, blue: 0.90, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: rect.width, height: 30)).fill()
            for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
                c.withAlphaComponent(0.75).setFill()
                NSBezierPath(ovalIn: NSRect(x: 12 + CGFloat(i) * 18, y: 10, width: 11, height: 11)).fill()
            }
            NSColor(srgbRed: 0.25, green: 0.24, blue: 0.22, alpha: 0.85).setFill()
            NSBezierPath(roundedRect: NSRect(x: 40, y: 56, width: 150 + CGFloat(style % 3) * 40, height: 14), xRadius: 3, yRadius: 3).fill()
            var y: CGFloat = 88
            let hasPicture = style % 2 == 1
            if hasPicture {
                accent.withAlphaComponent(0.55).setFill()
                NSBezierPath(roundedRect: NSRect(x: 40, y: y, width: 180, height: 110), xRadius: 4, yRadius: 4).fill()
            }
            NSColor(srgbRed: 0.45, green: 0.43, blue: 0.40, alpha: 0.35).setFill()
            let left: CGFloat = hasPicture ? 236 : 40
            for line in 0..<9 {
                let width = (rect.width - left - 40) * [0.95, 0.88, 0.97, 0.7, 0.92, 0.84, 0.96, 0.6, 0.9][(line + style) % 9]
                NSBezierPath(roundedRect: NSRect(x: left, y: y, width: width, height: 7), xRadius: 3, yRadius: 3).fill()
                y += 19
                if y > rect.height - 24 { break }
            }
            return true
        }
        pageCache[style] = image
        return image
    }
}
