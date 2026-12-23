import AppKit
import HoverDockCore

/// Watches mouse clicks while the pointer is on the Dock or a strip is up, through listen-only global
/// event monitors: HoverDock sees clicks but can't change, delay or swallow them, so a Dock click, drag
/// or the Dock's own menu always works as usual. Monitors exist only while needed.
@MainActor
final class DockClickMonitor {
    enum Click {
        /// A plain click on the Dock item (pressed and released in place, quickly, without modifiers).
        case plain
        /// A right-click, Control-click or long press: the Dock is opening its menu.
        case menu
        /// A drag or anything else.
        case other
    }

    /// Called after a click lands in `dockFrame` (in AppKit coordinates).
    var onClick: ((Click, _ frontmostAtPress: pid_t?) -> Void)?
    /// The Dock list's frame in AppKit coordinates; clicks elsewhere are ignored.
    var dockFrame: CGRect = .zero

    private var monitors: [Any] = []
    private var pressLocation: CGPoint?
    private var pressTime: Date?
    private var pressFrontmost: pid_t?

    var isActive: Bool { !monitors.isEmpty }

    func activate() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type, location = NSEvent.mouseLocation, flags = event.modifierFlags
            MainActor.assumeIsolated { self?.handle(type: type, location: location, flags: flags) }
        }) {
            monitors.append(monitor)
        }
    }

    func deactivate() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        pressLocation = nil
    }

    private func handle(type: NSEvent.EventType, location: CGPoint, flags: NSEvent.ModifierFlags) {
        guard dockFrame.insetBy(dx: -4, dy: -4).contains(location) else {
            pressLocation = nil
            return
        }
        switch type {
        case .rightMouseDown, .otherMouseDown:
            onClick?(.menu, nil)
        case .leftMouseDown:
            if flags.contains(.control) {
                onClick?(.menu, nil)
                pressLocation = nil
            } else {
                pressLocation = location
                pressTime = Date()
                pressFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
            }
        case .leftMouseUp:
            guard let start = pressLocation, let time = pressTime else { return }
            pressLocation = nil
            let moved = hypot(location.x - start.x, location.y - start.y)
            let held = Date().timeIntervalSince(time)
            let modifiers = flags.intersection([.command, .option, .shift, .control])
            if held > 0.6 {
                onClick?(.menu, nil)
            } else if moved < 4 && modifiers.isEmpty {
                onClick?(.plain, pressFrontmost)
            } else {
                onClick?(.other, nil)
            }
        default:
            break
        }
    }
}
