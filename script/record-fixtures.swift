// Records the Dock's Accessibility tree and the window server's list on this Mac as JSON fixtures for
// HoverDockCore's tests. Window titles are replaced with "Window N"; only app names stay.
//   swift script/record-fixtures.swift <output-folder>
// Needs Accessibility for the process running it (Terminal, or the app that started the shell).
import AppKit
import ApplicationServices

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
func attr(_ e: AXUIElement, _ n: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil
}
func frame(_ e: AXUIElement) -> [String: Double]? {
    guard let p = attr(e, kAXPositionAttribute), let s = attr(e, kAXSizeAttribute) else { return nil }
    var point = CGPoint.zero, size = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &point)
    AXValueGetValue(s as! AXValue, .cgSize, &size)
    return ["x": point.x, "y": point.y, "width": size.width, "height": size.height]
}
func node(_ e: AXUIElement, depth: Int) -> [String: Any] {
    var d: [String: Any] = [:]
    d["role"] = attr(e, kAXRoleAttribute) as? String
    d["subrole"] = attr(e, kAXSubroleAttribute) as? String
    d["title"] = attr(e, kAXTitleAttribute) as? String
    if let url = attr(e, kAXURLAttribute) as? URL { d["url"] = url.absoluteString }
    if let f = frame(e) { d["frame"] = [[f["x"]!, f["y"]!], [f["width"]!, f["height"]!]] }
    if let running = attr(e, "AXIsApplicationRunning") as? Bool { d["isApplicationRunning"] = running }
    if depth < 2, let children = attr(e, kAXChildrenAttribute) as? [AXUIElement] {
        d["children"] = children.map { node($0, depth: depth + 1) }
    }
    return d
}
let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first!
let root = node(AXUIElementCreateApplication(dock.processIdentifier), depth: 0)
let rootData = try JSONSerialization.data(withJSONObject: root["children"] ?? [], options: [.prettyPrinted, .sortedKeys])
try rootData.write(to: out.appendingPathComponent("dock-children.json"))

let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as! [[String: Any]]
var windows: [[String: Any]] = []
var n = 0
for w in list {
    let b = w[kCGWindowBounds as String] as! [String: Double]
    n += 1
    var entry: [String: Any] = [
        "id": w[kCGWindowNumber as String] as! Int, "pid": w[kCGWindowOwnerPID as String] as! Int,
        "layer": w[kCGWindowLayer as String] as! Int,
        "bounds": [[b["X"]!, b["Y"]!], [b["Width"]!, b["Height"]!]],
        "isOnScreen": (w[kCGWindowIsOnscreen as String] as? Bool) ?? false,
        "alpha": w[kCGWindowAlpha as String] as? Double ?? 1,
    ]
    if let t = w[kCGWindowName as String] as? String { entry["title"] = t.isEmpty ? "" : "Window \(n)" }
    windows.append(entry)
}
try JSONSerialization.data(withJSONObject: windows, options: [.prettyPrinted, .sortedKeys])
    .write(to: out.appendingPathComponent("window-server.json"))
print("Wrote fixtures to \(out.path)")
