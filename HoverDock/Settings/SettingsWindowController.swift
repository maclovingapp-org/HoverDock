import AppKit
import SwiftUI

/// HoverDock's Settings window: a standard window with a unified toolbar (traffic lights, resizing,
/// full screen, size and position restored), hosting the native SwiftUI Settings layout.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    static let minimumSize = NSSize(width: 680, height: 480)

    private(set) var window: NSWindow?

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        AppModel.shared.permissions.refresh()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let host = NSHostingController(rootView: SettingsView(model: AppModel.shared, macloving: MaclovingService.shared))
        host.sceneBridgingOptions = [.toolbars, .title]
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        followSectionTitle(window)
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.minSize = Self.minimumSize
        window.collectionBehavior = [.fullScreenPrimary]
        window.tabbingMode = .disallowed
        window.setContentSize(NSSize(width: 760, height: 560))
        window.delegate = self
        if !window.setFrameUsingName("HoverDockSettings") { window.center() }
        window.setFrameAutosaveName("HoverDockSettings")
        return window
    }

    /// The title bar names the page, leading-aligned, as System Settings does; it follows the selected
    /// category (and search moving to another one).
    private func followSectionTitle(_ window: NSWindow) {
        withObservationTracking {
            window.title = AppModel.shared.section.title
        } onChange: { [weak self, weak window] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let window else { return }
                    self.followSectionTitle(window)
                }
            }
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        AppModel.shared.permissionsChanged()
    }
}
