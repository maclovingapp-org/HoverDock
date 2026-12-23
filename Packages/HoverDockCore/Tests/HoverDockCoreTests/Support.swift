import Foundation
@testable import HoverDockCore

enum Fixture {
    static func data(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url)
    }

    /// The Dock application's children, recorded on a Mac with the Dock at the bottom.
    static func dockChildren() throws -> [AXNodeSnapshot] {
        try JSONDecoder().decode([AXNodeSnapshot].self, from: data("dock-children"))
    }

    /// Every window the window server listed on that Mac, front to back; titles replaced.
    static func windowServer() throws -> [CGWindowSnapshot] {
        try JSONDecoder().decode([CGWindowSnapshot].self, from: data("window-server"))
    }
}

/// The recording Mac's built-in display (1728 × 1117 points, 33-point menu bar).
let builtIn = DisplayInfo(id: 1, name: "Built-in Retina Display", frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), menuBarHeight: 33)
/// A second display to the left of and a little above the built-in one.
let studio = DisplayInfo(id: 2, name: "Studio Display", frame: CGRect(x: -2560, y: -200, width: 2560, height: 1440), menuBarHeight: 0)
