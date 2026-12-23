// Renders HoverDock's icon from its SVG sources (design/icon) into the Icon Composer file's layers.
//   swift script/render-icon.swift
import AppKit
import CoreImage

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let assets = root.appendingPathComponent("HoverDock/Resources/AppIcon.icon/Assets")
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

func render(_ svg: String) -> NSBitmapImageRep {
    let image = NSImage(contentsOf: root.appendingPathComponent("design/icon/\(svg)"))!
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: 1024, height: 1024)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let light = render("AppIcon-light.svg")
try light.representation(using: .png, properties: [:])!.write(to: assets.appendingPathComponent("light.png"))
try render("AppIcon-dark.svg").representation(using: .png, properties: [:])!.write(to: assets.appendingPathComponent("dark.png"))
// Tinted: a greyscale of the light artwork; macOS tints it.
let ci = CIImage(bitmapImageRep: light)!.applyingFilter("CIPhotoEffectMono")
let tinted = NSBitmapImageRep(ciImage: ci)
try tinted.representation(using: .png, properties: [:])!.write(to: assets.appendingPathComponent("tinted.png"))
// A flat preview for documents and the website.
try light.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent("design/icon/AppIcon-preview.png"))
print("Rendered icon layers to \(assets.path)")
