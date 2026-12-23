// HoverDock's acceptance journeys, driven on the real Dock with the real pointer.
//
//   swift script/journeys.swift <HoverDock.app> <output-folder> [--dock-left]
//
// It moves the mouse and clicks, so run it only while holding the shared screen lock
// (../.parallel-build/screen-lock.sh). It needs Accessibility for the process running it, and launches
// HoverDock as its child so HoverDock gets the same permissions. It opens three TextEdit documents and
// two Finder windows in a temporary folder, checks each journey through HoverDock's Debug journal and
// Accessibility, screenshots HoverDock's own panels by window ID, and closes everything it opened.
// `--dock-left` also moves the Dock to the left with auto-hide and magnification, and puts it back.
// It stops at once if the pointer isn't where it left it (someone is using the Mac).
import AppKit
import ApplicationServices

let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: journeys.swift <HoverDock.app> <output-folder> [--dock-left]"); exit(64) }
let appPath = args[1]
let out = URL(fileURLWithPath: args[2])
let dockLeft = args.contains("--dock-left")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let work = FileManager.default.temporaryDirectory.appendingPathComponent("hoverdock-journeys-\(getpid())")
try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

var results: [(String, Bool, String)] = []
func record(_ name: String, _ ok: Bool, _ detail: String = "") {
    results.append((name, ok, detail))
    print("\(ok ? "PASS" : "FAIL")  \(name)  \(detail)")
}

struct Abort: Error { let reason: String }

// MARK: Accessibility helpers

func attr(_ e: AXUIElement, _ n: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil
}
func frame(_ e: AXUIElement) -> CGRect? {
    guard let p = attr(e, kAXPositionAttribute), let s = attr(e, kAXSizeAttribute) else { return nil }
    var pt = CGPoint.zero, sz = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &pt); AXValueGetValue(s as! AXValue, .cgSize, &sz)
    return CGRect(origin: pt, size: sz)
}
func children(_ e: AXUIElement) -> [AXUIElement] { (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }
func windows(_ pid: pid_t) -> [AXUIElement] { (attr(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement]) ?? [] }
func title(_ e: AXUIElement) -> String { attr(e, kAXTitleAttribute) as? String ?? "" }
func bool(_ e: AXUIElement, _ n: String) -> Bool { (attr(e, n) as? NSNumber)?.boolValue ?? false }

func dockList() -> AXUIElement? {
    guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
    return children(AXUIElementCreateApplication(dock.processIdentifier)).first { attr($0, kAXRoleAttribute) as? String == "AXList" }
}
/// A window's window-server number, by owner and title.
func serverWindow(pid: pid_t, title: String) -> CGWindowID? {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
    return list.first { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowName as String] as? String) == title }
        .flatMap { $0[kCGWindowNumber as String] as? CGWindowID }
}
/// The Dock item under the pointer (the Dock selects it), by title.
func dockSelection() -> String? {
    guard let list = dockList(), let selected = attr(list, kAXSelectedChildrenAttribute) as? [AXUIElement] else { return nil }
    return selected.first.map(title)
}
func dockItem(_ name: String) -> CGRect? {
    guard let list = dockList() else { return nil }
    return children(list).first { title($0) == name }.flatMap(frame)
}

// MARK: Pointer

var expectedPointer: CGPoint?
func pointer() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }
func checkPointer() throws {
    if let expected = expectedPointer, hypot(pointer().x - expected.x, pointer().y - expected.y) > 3 {
        throw Abort(reason: "the pointer moved: someone is using the Mac")
    }
}
func move(to target: CGPoint, steps: Int = 18, duration: Double = 0.25) throws {
    try checkPointer()
    let start = pointer()
    for i in 1...steps {
        let t = Double(i) / Double(steps)
        let p = CGPoint(x: start.x + (target.x - start.x) * t, y: start.y + (target.y - start.y) * t)
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(useconds_t(duration / Double(steps) * 1_000_000))
    }
    expectedPointer = target
}
func click(at p: CGPoint, button: CGMouseButton = .left) throws {
    try move(to: p, steps: 6, duration: 0.08)
    let (down, up): (CGEventType, CGEventType) = button == .left ? (.leftMouseDown, .leftMouseUp) : (.otherMouseDown, .otherMouseUp)
    let d = CGEvent(mouseEventSource: nil, mouseType: down, mouseCursorPosition: p, mouseButton: button)
    let u = CGEvent(mouseEventSource: nil, mouseType: up, mouseCursorPosition: p, mouseButton: button)
    if button == .center { d?.setIntegerValueField(.mouseEventButtonNumber, value: 2); u?.setIntegerValueField(.mouseEventButtonNumber, value: 2) }
    d?.post(tap: .cghidEventTap); usleep(60_000); u?.post(tap: .cghidEventTap)
}
func wait(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

// MARK: HoverDock and its journal

struct Entry: Decodable { let event: String; let app: String?; let windows: Int?; let latencyMS: Double?; let edge: String?; let frame: CGRect?; let display: String?; let arrangement: String? }
var hoverdock: Process?
var journalURL = work.appendingPathComponent("journal.jsonl")
var journalOffset = 0
var seen: [String] = []
func launchHoverDock(_ extra: [String] = []) {
    hoverdock?.terminate(); wait(0.5)
    journalURL = work.appendingPathComponent("journal-\(Int(Date().timeIntervalSince1970 * 1000)).jsonl")
    journalOffset = 0
    let p = Process()
    p.executableURL = URL(fileURLWithPath: appPath + "/Contents/MacOS/HoverDock")
    p.arguments = ["-HDSkipOnboarding", "-HDJournal", journalURL.path, "-HDSettingsPath", work.appendingPathComponent("settings.json").path] + extra
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    try? p.run()
    hoverdock = p
    wait(2.5)
}
func newEntries() -> [Entry] {
    guard let data = try? Data(contentsOf: journalURL), data.count > journalOffset else { return [] }
    let fresh = data.subdata(in: journalOffset..<data.count)
    journalOffset = data.count
    let entries = String(decoding: fresh, as: UTF8.self).split(separator: "\n").compactMap { try? JSONDecoder().decode(Entry.self, from: Data($0.utf8)) }
    seen += entries.map { "\($0.event) \($0.app ?? "")" }
    return entries
}
func waitFor(_ event: String, app: String? = nil, timeout: Double = 3) -> Entry? {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if let e = newEntries().last(where: { $0.event == event && (app == nil || $0.app == app) }) { return e }
        wait(0.05)
    }
    return nil
}
/// HoverDock's on-screen panels (the strip, the peek), from the window server.
func hoverdockWindows() -> [(id: CGWindowID, bounds: CGRect)] {
    guard let pid = hoverdock?.processIdentifier,
          let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
    return list.compactMap { w in
        guard (w[kCGWindowOwnerPID as String] as? Int32) == pid, let n = w[kCGWindowNumber as String] as? CGWindowID,
              let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
              (w[kCGWindowLayer as String] as? Int ?? 0) > 0 else { return nil }
        return (n, r)
    }
}
func screenshot(_ name: String, window: CGWindowID) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-o", "-l", "\(window)", out.appendingPathComponent("\(name).png").path]
    try? p.run(); p.waitUntilExit()
}

// Strip geometry (medium cards; matches StripMetrics in HoverDockCore).
let padding: CGFloat = 12, header: CGFloat = 20 + 10, cardW: CGFloat = 192 + 12, wellH: CGFloat = 120 + 12, spacing: CGFloat = 14
func cardCentre(_ strip: CGRect, _ i: Int) -> CGPoint {
    CGPoint(x: strip.minX + padding + CGFloat(i) * (cardW + spacing) + cardW / 2, y: strip.minY + padding + header + wellH / 2)
}
func cardButton(_ strip: CGRect, _ i: Int, fromRight: Int) -> CGPoint {
    // Close is the rightmost 20-point button, inset by the mat and 4 points; Minimize sits to its left.
    let right = strip.minX + padding + CGFloat(i) * (cardW + spacing) + cardW - 6 - 4
    return CGPoint(x: right - 10 - CGFloat(fromRight) * 24, y: strip.minY + padding + header + 6 + 4 + 10)
}

// MARK: Fixtures

let textEditWasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").isEmpty
var docs: [URL] = []
for name in ["Journey One", "Journey Two", "Journey Three"] {
    let url = work.appendingPathComponent("\(name).txt")
    try? "HoverDock journey document: \(name)\n".write(to: url, atomically: true, encoding: .utf8)
    docs.append(url)
}
let folders = ["Journey Folder A", "Journey Folder B"].map { work.appendingPathComponent($0) }
folders.forEach { try? FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true) }
let originalPointer = pointer()
let dockDefaults = UserDefaults(suiteName: "com.apple.dock")!
let savedDock: [String: Any?] = ["orientation": dockDefaults.object(forKey: "orientation"), "autohide": dockDefaults.object(forKey: "autohide"),
                                 "magnification": dockDefaults.object(forKey: "magnification"), "largesize": dockDefaults.object(forKey: "largesize")]

func shell(_ path: String, _ arguments: [String]) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = arguments
    try? p.run(); p.waitUntilExit()
}
/// Closes TextEdit's never-saved documents without saving (one at a time; a sheet may be open on one).
func closeUntitledDocuments() {
    shell("/usr/bin/osascript", ["-e", "tell application \"TextEdit\"", "-e", "repeat 10 times",
                                 "-e", "if not (exists (first document whose path is missing value)) then exit repeat",
                                 "-e", "close (first document whose path is missing value) saving no", "-e", "end repeat", "-e", "end tell"])
}
func textEditPID() -> pid_t? { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first?.processIdentifier }
func journeyWindows(_ pid: pid_t) -> [AXUIElement] { windows(pid).filter { title($0).hasPrefix("Journey") } }

func restoreDock() {
    for (key, value) in savedDock {
        if let value { dockDefaults.set(value, forKey: key) } else { dockDefaults.removeObject(forKey: key) }
    }
    dockDefaults.synchronize()
    shell("/usr/bin/killall", ["Dock"])
    wait(2)
}

// MARK: Journeys

func hover(_ app: String, from: CGPoint? = nil) throws -> Entry? {
    guard let icon = dockItem(app) else { throw Abort(reason: "\(app) isn't in the Dock") }
    _ = newEntries()
    try move(to: CGPoint(x: icon.midX, y: icon.midY))
    return waitFor("show", app: app, timeout: 3)
}

func leaveDock() throws {
    guard let screen = NSScreen.screens.first else { return }
    try move(to: CGPoint(x: screen.frame.midX, y: screen.frame.midY - 200))
    _ = waitFor("hide", timeout: 2)
    wait(0.3)
}

func run() throws {
    shell("/usr/bin/open", ["-a", "TextEdit"] + docs.map(\.path))
    wait(2.5)
    for f in folders { shell("/usr/bin/open", [f.path]); wait(0.8) }
    wait(1)
    guard let tePID = textEditPID() else { throw Abort(reason: "TextEdit didn't open") }
    launchHoverDock()

    // 1. Finder and a multi-window editor: correct windows, correct order, click raises the right one.
    if let finder = try hover("Finder") {
        let expected = windows(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first!.processIdentifier)
            .filter { (attr($0, kAXSubroleAttribute) as? String) == "AXStandardWindow" }.count
        record("1 Finder strip shows its windows", finder.windows == expected && expected >= 2,
               "\(finder.windows ?? -1) cards, \(expected) Finder windows, \(String(format: "%.1f", finder.latencyMS ?? -1)) ms")
        if let w = hoverdockWindows().first { screenshot("journey1-finder", window: w.id) }
    } else { record("1 Finder strip shows its windows", false, "no strip") }

    let order = journeyWindows(tePID).map(title)
    if let te = try hover("TextEdit"), let strip = te.frame {
        record("1 TextEdit strip lists its three documents", (te.windows ?? 0) >= 3, "\(te.windows ?? -1) cards, \(String(format: "%.1f", te.latencyMS ?? -1)) ms")
        if let w = hoverdockWindows().first { screenshot("journey1-textedit", window: w.id) }
        // Cards follow the app's front-to-back order: click the second card and check it comes to the front.
        try move(to: CGPoint(x: strip.midX, y: strip.maxY - 4), steps: 10, duration: 0.15)
        wait(0.2)
        try click(at: cardCentre(strip, 1))
        wait(0.8)
        let front = journeyWindows(tePID).first.map(title) ?? ""
        record("1 Clicking the second card raises that window", order.count >= 2 && front == order[1], "expected \(order.dropFirst().first ?? "?"), front is \(front)")
        record("1 The strip hides after the click", waitFor("hide", timeout: 1.5) != nil || hoverdockWindows().isEmpty)
    } else { record("1 TextEdit strip lists its three documents", false, "no strip") }
    try leaveDock()

    // 3. Peek, minimize, middle-click close, and close with unsaved changes.
    if let te = try hover("TextEdit"), let strip = te.frame {
        let target = journeyWindows(tePID).first
        let targetFrame = target.flatMap(frame) ?? .zero
        try move(to: CGPoint(x: strip.midX, y: strip.maxY - 4), steps: 10, duration: 0.15)
        try move(to: cardCentre(strip, 0), steps: 8, duration: 0.12)
        wait(1.4)
        let peek = hoverdockWindows().first { abs($0.bounds.width - targetFrame.width) < 3 && abs($0.bounds.height - targetFrame.height) < 3 }
        record("3 Resting on a card peeks at the window full size", peek != nil, "window \(Int(targetFrame.width))×\(Int(targetFrame.height))")
        if let peek { screenshot("journey3-peek", window: peek.id) }
        if let w = hoverdockWindows().first(where: { $0.bounds.height < 400 }) { screenshot("journey3-hover-controls", window: w.id) }
        try click(at: cardButton(strip, 0, fromRight: 1))
        wait(1.0)
        record("3 Minimize on a card minimizes the window", target.map { bool($0, kAXMinimizedAttribute) } ?? false)
    }
    try leaveDock()
    if let te = try hover("TextEdit"), let strip = te.frame, let count = te.windows {
        // The minimized window is now the last card: click it to restore.
        try move(to: CGPoint(x: strip.midX, y: strip.maxY - 4), steps: 10, duration: 0.15)
        if let w = hoverdockWindows().first { screenshot("journey3-minimized-card", window: w.id) }
        try click(at: cardCentre(strip, count - 1))
        wait(1.0)
        let restored = journeyWindows(tePID).allSatisfy { !bool($0, kAXMinimizedAttribute) }
        record("3 Clicking a minimized card restores it", restored)
    }
    try leaveDock()

    // Unsaved changes: a new, never-saved document with text always asks before closing (saved
    // documents are autosaved by default, so they close without a prompt).
    // Typed text marks the document edited (text set by script doesn't).
    shell("/usr/bin/osascript", ["-e", "tell application \"TextEdit\" to activate", "-e", "tell application \"TextEdit\" to make new document",
                                 "-e", "delay 0.6", "-e", "tell application \"System Events\" to keystroke \"Typed by the journey, not saved.\""])
    wait(1.0)
    let untitled = windows(tePID).first { !title($0).hasPrefix("Journey") }
    if let untitled, let te = try hover("TextEdit"), let strip = te.frame {
        let docTitle = title(untitled)
        let index = windows(tePID).firstIndex { title($0) == docTitle } ?? 0
        try move(to: CGPoint(x: strip.midX, y: strip.maxY - 4), steps: 10, duration: 0.15)
        try move(to: cardCentre(strip, index), steps: 8, duration: 0.12)
        wait(0.3)
        try click(at: cardButton(strip, index, fromRight: 0))
        wait(1.2)
        let window = windows(tePID).first { title($0) == docTitle }
        let sheet = window.flatMap { children($0).first { attr($0, kAXRoleAttribute) as? String == kAXSheetRole } }
        record("3 Closing an unsaved document shows TextEdit's save prompt", sheet != nil, docTitle)
        record("3 The strip steps aside for the prompt", hoverdockWindows().isEmpty)
        if sheet != nil, let id = serverWindow(pid: tePID, title: docTitle) { screenshot("journey3-save-prompt", window: id) }
        // Clean up: don't save.
        if let sheet, let dontSave = children(sheet).first(where: { ["Delete", "Don’t Save", "Don't Save", "Revert Changes"].contains(title($0)) }) {
            AXUIElementPerformAction(dontSave, kAXPressAction as CFString)
            wait(0.8)
        }
        try leaveDock()
    } else {
        record("3 Closing an unsaved document shows TextEdit's save prompt", false, "no untitled document or no strip")
    }
    closeUntitledDocuments()
    wait(0.5)

    // Middle click closes (an unedited document closes straight away).
    let before = journeyWindows(tePID).count
    if before > 0, let te = try hover("TextEdit"), let strip = te.frame {
        // A saved journey document (autosaved, so it closes without asking).
        let index = windows(tePID).firstIndex { title($0).hasPrefix("Journey") } ?? 0
        try move(to: CGPoint(x: strip.midX, y: strip.maxY - 4), steps: 10, duration: 0.15)
        try move(to: cardCentre(strip, index), steps: 6, duration: 0.1)
        wait(0.2)
        seen = []
        try click(at: cardCentre(strip, index), button: .center)
        wait(1.0)
        _ = newEntries()
        record("3 A middle click on a card closes the window", journeyWindows(tePID).count == before - 1,
               "\(before) → \(journeyWindows(tePID).count); journal: \(seen.joined(separator: ", "))")
    }
    try leaveDock()

    // 4. Titles only without Screen Recording (simulated), thumbnails with it.
    launchHoverDock(["-HDAssumeNoScreenRecording"])
    if let te = try hover("TextEdit") {
        record("4 Without Screen Recording the strip lists titles", te.arrangement == "list", te.arrangement ?? "none")
        wait(0.6)
        if let w = hoverdockWindows().first { screenshot("journey4-titles-only", window: w.id) }
    }
    try leaveDock()
    launchHoverDock()
    if let te = try hover("TextEdit") {
        record("4 With Screen Recording the strip shows thumbnails", te.arrangement == "row", te.arrangement ?? "none")
        wait(0.6)
        if let w = hoverdockWindows().first { screenshot("journey4-thumbnails", window: w.id) }
    }
    try leaveDock()

    // 2. Dock on the left, auto-hide and magnification.
    if dockLeft {
        dockDefaults.set("left", forKey: "orientation"); dockDefaults.set(true, forKey: "autohide")
        dockDefaults.set(true, forKey: "magnification"); dockDefaults.set(96, forKey: "largesize")
        dockDefaults.synchronize()
        shell("/usr/bin/killall", ["Dock"])
        wait(3)
        launchHoverDock()
        if let screen = NSScreen.screens.first {
            // Reveal the hidden Dock, then walk along the screen edge in small steps until the Dock selects
            // TextEdit. Jumps lose the Dock's selection, and magnification moves the icons as the pointer
            // moves, so their Accessibility frames can't be aimed at directly.
            var point = CGPoint(x: 1, y: screen.frame.midY)
            try move(to: point)
            wait(1.2)
            if let first = dockItem("TextEdit") {
                let names = dockList().map { children($0).map(title) } ?? []
                var walk: [String] = []
                for _ in 0..<400 {
                    let selected = dockSelection() ?? "-"
                    if walk.last != selected { walk.append(selected) }
                    if selected == "TextEdit" { break }
                    if let here = names.firstIndex(of: selected), let target = names.firstIndex(of: "TextEdit") {
                        point.y += here < target ? 2 : -2
                    } else { point.y += 2 }
                    try move(to: point, steps: 1, duration: 0.01)
                    wait(0.02)
                }
                print("left Dock walk: \(walk.joined(separator: " > "))")
                let icon = dockItem("TextEdit") ?? first
                _ = newEntries()
                seen = []
                let list = dockList().flatMap(frame) ?? .zero
                if let e = waitFor("show", app: "TextEdit", timeout: 3), let strip = e.frame {
                    let onScreen = CGRect(x: 0, y: 0, width: screen.frame.width, height: screen.frame.height).contains(strip)
                    record("2 Left Dock: the strip sits right of the Dock, beside the icon, on screen",
                           e.edge == "left" && strip.minX >= list.maxX && onScreen && strip.minY <= icon.maxY && strip.maxY >= icon.minY,
                           "edge \(e.edge ?? "?"), Dock right edge \(Int(list.maxX)), strip x \(Int(strip.minX))")
                    if let w = hoverdockWindows().first { screenshot("journey2-left-dock", window: w.id) }
                } else { record("2 Left Dock: the strip appears", false, "no strip; journal: \(seen.joined(separator: ", "))") }
            } else { record("2 Left Dock: TextEdit icon found", false) }
            try move(to: CGPoint(x: screen.frame.midX, y: screen.frame.midY))
            wait(0.8)
        }
        restoreDock()
    }

    // 5. A second display.
    record("5 Second display", NSScreen.screens.count > 1, NSScreen.screens.count > 1 ? "" : "only one display connected: not tested")
}

do {
    try run()
} catch let error as Abort {
    print("STOPPED: \(error.reason)")
    record("Run", false, error.reason)
} catch {
    record("Run", false, "\(error)")
}

// MARK: Cleanup
if dockLeft, (dockDefaults.string(forKey: "orientation") ?? "bottom") != ((savedDock["orientation"] ?? nil) as? String ?? "bottom") { restoreDock() }
hoverdock?.terminate()
if let pid = textEditPID() {
    for w in journeyWindows(pid) {
        if let close = attr(w, kAXCloseButtonAttribute) { AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString) }
        wait(0.3)
        if let sheet = children(w).first(where: { attr($0, kAXRoleAttribute) as? String == kAXSheetRole }),
           let dontSave = children(sheet).first(where: { ["Delete", "Don’t Save", "Don't Save"].contains(title($0)) }) {
            AXUIElementPerformAction(dontSave, kAXPressAction as CFString)
        }
    }
    if !textEditWasRunning { NSRunningApplication(processIdentifier: pid)?.terminate() }
}
if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
    for w in windows(finder.processIdentifier) where title(w).hasPrefix("Journey Folder") {
        if let close = attr(w, kAXCloseButtonAttribute) { AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString) }
    }
}
CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: originalPointer, mouseButton: .left)?.post(tap: .cghidEventTap)
try? FileManager.default.removeItem(at: work)

let summary = results.map { "\($0.1 ? "PASS" : "FAIL")  \($0.0)\($0.2.isEmpty ? "" : "  (\($0.2))")" }.joined(separator: "\n")
try? (summary + "\n").write(to: out.appendingPathComponent("results.txt"), atomically: true, encoding: .utf8)
print("\n" + summary)
exit(results.allSatisfy(\.1) ? 0 : 1)
