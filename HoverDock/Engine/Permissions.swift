import AppKit
import ApplicationServices
import CoreGraphics
import Observation

/// The two permissions HoverDock uses, read live. Accessibility is required (reading the Dock and other
/// apps' windows, raising and closing them). Screen Recording is optional (thumbnails, and the titles of
/// windows on other Spaces). HoverDock never asks for either on its own: only when the person presses a
/// button that says so.
@MainActor
@Observable
final class Permissions {
    private(set) var accessibility = AXIsProcessTrusted()
    private(set) var screenRecording = CGPreflightScreenCaptureAccess()
    /// Set while a stale Accessibility entry is being reset, and its outcome afterwards.
    private(set) var resetState: ResetState = .idle

    enum ResetState: Equatable {
        case idle
        case resetting
        /// The old entry is gone; HoverDock asked macOS to add this copy again.
        case done
        case failed
    }

    /// Called when either permission changes, so the Dock watcher can attach or let go.
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private var tokens: [any NSObjectProtocol] = []
    @ObservationIgnored private var poll: Timer?

    init() {
        tokens.append(DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            // The new value is readable a moment after the notification.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { self?.refresh() } }
        })
        tokens.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } })
        updatePolling()
    }

    func refresh() {
        let ax = AXIsProcessTrusted()
        let screen = CGPreflightScreenCaptureAccess()
        var changed = false
        if ax != accessibility { accessibility = ax; changed = true }
        if screen != screenRecording { screenRecording = screen; changed = true }
        if ax, resetState != .idle { resetState = .idle }
        updatePolling()
        if changed { onChange?() }
    }

    /// While Accessibility is missing, check once a second: the system notification doesn't always reach
    /// a background app, and the person expects HoverDock to notice the switch as soon as they flip it.
    /// The check is one cheap call and stops as soon as access is granted.
    private func updatePolling() {
        if accessibility {
            poll?.invalidate()
            poll = nil
        } else if poll == nil {
            poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    /// Asks macOS to add this exact copy of HoverDock to the Accessibility list. macOS shows its own alert,
    /// which opens Privacy & Security › Accessibility. (Opening the pane alone only lets the person flip a
    /// switch that may belong to another copy, such as an older or Debug build: then HoverDock stays
    /// untrusted although the switch is on.)
    func requestAccessibility() {
        if !Self.promptToAddThisCopy() {
            // The alert can be suppressed (it shows once per launch); open the pane as well so there is
            // always somewhere to go.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Self.openAccessibilityPane() }
        }
        refresh()
    }

    /// Asks macOS to add this copy to the Accessibility list, with its own alert. Returns whether it is
    /// already trusted. ("AXTrustedCheckOptionPrompt" is the value of `kAXTrustedCheckOptionPrompt`.)
    @discardableResult
    static func promptToAddThisCopy() -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func openAccessibilityPane() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// For "the switch is on but HoverDock still asks": removes HoverDock's Accessibility entry with the
    /// system's `tccutil` (only HoverDock's own entry, by bundle ID), then asks macOS to add this copy again.
    func resetAccessibility() {
        guard resetState != .resetting else { return }
        resetState = .resetting
        let bundleID = Bundle.main.bundleIdentifier ?? AppIdentity.bundleID
        Task.detached {
            let ok = Self.runTCCUtilReset(bundleID: bundleID)
            await MainActor.run {
                self.resetState = ok ? .done : .failed
                if ok { self.requestAccessibility() } else { Self.openAccessibilityPane() }
            }
        }
    }

    nonisolated private static func runTCCUtilReset(bundleID: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", bundleID]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    /// Asks macOS for Screen Recording (it shows its own prompt once) and opens that pane.
    func requestScreenRecording() {
        if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
}
