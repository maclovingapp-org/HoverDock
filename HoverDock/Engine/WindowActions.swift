import AppKit
import ApplicationServices
import HoverDockCore

/// What HoverDock does to other apps' windows, all through public Accessibility actions: the same
/// buttons and attributes VoiceOver uses. Closing presses the window's own close button, so an app with
/// unsaved changes asks as it always does.
enum WindowActions {
    /// Brings a window forward: restores it if minimised, unhides its app, raises it and makes the app
    /// frontmost.
    @concurrent
    static func raise(_ window: AXElement, pid: pid_t) async {
        let app = AXElement.application(pid)
        if window.bool(kAXMinimizedAttribute) == true {
            window.set(kAXMinimizedAttribute, kCFBooleanFalse)
        }
        app.set(kAXHiddenAttribute, kCFBooleanFalse)
        window.perform(kAXRaiseAction)
        window.set(kAXMainAttribute, kCFBooleanTrue)
        app.set(kAXFrontmostAttribute, kCFBooleanTrue)
        await activate(pid: pid)
    }

    /// A window HoverDock knows only from the window server (on another Space): activate the app, which
    /// lets macOS switch to the Space, then raise the window with that title if Accessibility can see it.
    @concurrent
    static func raiseElsewhere(title: String, pid: pid_t) async {
        await activate(pid: pid)
        try? await Task.sleep(for: .milliseconds(450))
        let app = AXElement.application(pid)
        if let window = app.elements(kAXWindowsAttribute).first(where: { $0.string(kAXTitleAttribute) == title }) {
            window.perform(kAXRaiseAction)
            window.set(kAXMainAttribute, kCFBooleanTrue)
        }
    }

    enum CloseOutcome: Sendable { case closed, askingToSave, failed }

    /// Presses the window's close button. If the window is still there a moment later with a sheet (the
    /// app is asking about unsaved changes), it is brought forward so the question can be answered.
    @concurrent
    static func close(_ window: AXElement, pid: pid_t) async -> CloseOutcome {
        guard let button = window.element(kAXCloseButtonAttribute), button.perform(kAXPressAction) else { return .failed }
        try? await Task.sleep(for: .milliseconds(300))
        guard window.isAlive, window.string(kAXRoleAttribute) != nil else { return .closed }
        let hasSheet = window.elements(kAXChildrenAttribute).contains { $0.string(kAXRoleAttribute) == kAXSheetRole }
        if hasSheet || window.bool(kAXMinimizedAttribute) == false {
            await raise(window, pid: pid)
            return .askingToSave
        }
        return .closed
    }

    @concurrent
    static func minimize(_ window: AXElement) async {
        if !window.set(kAXMinimizedAttribute, kCFBooleanTrue) {
            window.element(kAXMinimizeButtonAttribute)?.perform(kAXPressAction)
        }
    }

    /// The app's own New Window command, after bringing the app forward.
    @concurrent
    static func newWindow(_ item: AXElement, pid: pid_t) async {
        AXElement.application(pid).set(kAXFrontmostAttribute, kCFBooleanTrue)
        await activate(pid: pid)
        item.perform(kAXPressAction)
    }

    /// Minimises every standard window of an app (the Dock click option).
    @concurrent
    static func minimizeAll(pid: pid_t) async {
        let app = AXElement.application(pid)
        for window in app.elements(kAXWindowsAttribute) where window.string(kAXSubroleAttribute) == kAXStandardWindowSubrole {
            if window.bool(kAXMinimizedAttribute) == false { window.set(kAXMinimizedAttribute, kCFBooleanTrue) }
        }
    }

    /// Whether an app has a window on screen that isn't minimised.
    @concurrent
    static func hasVisibleWindow(pid: pid_t) async -> Bool {
        AXElement.application(pid).elements(kAXWindowsAttribute).contains {
            $0.string(kAXSubroleAttribute) == kAXStandardWindowSubrole && $0.bool(kAXMinimizedAttribute) == false
        }
    }

    @MainActor
    static func activate(pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        if app.isHidden { app.unhide() }
        app.activate(from: NSRunningApplication.current, options: [])
        if !app.isActive { app.activate(options: [.activateAllWindows]) }
    }
}
