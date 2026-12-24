import AppKit
import ApplicationServices
import HoverDockCore
import os

/// Watches the Dock's item list through Accessibility and reports which item the pointer rests on. The
/// Dock selects the item under the pointer and posts "selected children changed" on its list, so this
/// never polls the pointer and does no work while the pointer is away from the Dock.
@MainActor
final class DockWatcher {
    enum Status: Equatable {
        case starting
        /// HoverDock isn't allowed to use Accessibility yet.
        case needsAccessibility
        case ready
        /// The Dock's Accessibility tree isn't what HoverDock expects; previews are off.
        case unexpected(DockStructure.Problem)
        case dockNotRunning
    }

    var onStatusChange: ((Status) -> Void)?
    /// The previewable-or-not item under the pointer, or `nil` when the pointer left the Dock.
    var onHover: ((DockItem?) -> Void)?

    private(set) var status: Status = .starting {
        didSet { if status != oldValue { onStatusChange?(status) } }
    }

    private var observer: AXObserver?
    private var list: AXElement?
    private var dockPID: pid_t?
    private var workspaceTokens: [any NSObjectProtocol] = []
    private var trustToken: (any NSObjectProtocol)?
    private var retry: Task<Void, Never>?
    private var failedAttempts = 0
    private let log = Logger(subsystem: "com.macloving.hoverdock", category: "dock")

    func start() {
        if workspaceTokens.isEmpty {
            let center = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                workspaceTokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    guard app?.bundleIdentifier == "com.apple.dock" else { return }
                    MainActor.assumeIsolated {
                        self?.failedAttempts = 0
                        self?.attach()
                    }
                })
            }
            // Posted whenever any app's Accessibility permission changes.
            trustToken = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main
            ) { [weak self] _ in
                // The new value is readable a moment after the notification.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { self?.attachIfNeeded() } }
            }
        }
        attach()
    }

    func stop() {
        retry?.cancel()
        detach()
        workspaceTokens.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceTokens = []
        if let trustToken { DistributedNotificationCenter.default().removeObserver(trustToken) }
        trustToken = nil
    }

    /// Re-attaches when Accessibility was just granted (or revoked).
    func attachIfNeeded() {
        let trusted = AXIsProcessTrusted()
        if trusted && status != .ready { attach() }
        if !trusted && status == .ready { detach(); status = .needsAccessibility }
    }

    /// The Dock list's frame (top-left coordinates), read fresh.
    var listFrame: CGRect? { list?.frame }

    /// The item under the pointer right now, read fresh (used when a strip is about to show).
    func currentItem() -> DockItem? {
        guard let list, let selected = list.elements(kAXSelectedChildrenAttribute).first else { return nil }
        return Self.readItem(selected)
    }

    /// Finds the Dock's list and watches it. A Dock that has just started has no list yet, so a failed
    /// try is repeated a few times, further and further apart.
    private func attach() {
        retry?.cancel()
        attachOnce()
        switch status {
        case .unexpected, .dockNotRunning:
            guard let delay = DockStructure.retryDelay(afterFailures: failedAttempts) else { return }
            failedAttempts += 1
            retry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                self?.attach()
            }
        default:
            failedAttempts = 0
        }
    }

    private func attachOnce() {
        detach()
        guard AXIsProcessTrusted() else {
            status = .needsAccessibility
            return
        }
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            status = .dockNotRunning
            return
        }
        let app = AXElement.application(dock.processIdentifier)
        let children = app.elements(kAXChildrenAttribute)
        let snapshots = children.map { child -> AXNodeSnapshot in
            let items = child.elements(kAXChildrenAttribute).prefix(400).map { Self.snapshot($0) }
            return AXNodeSnapshot(role: child.string(kAXRoleAttribute), children: Array(items))
        }
        switch DockStructure.locateItemList(in: snapshots) {
        case let .failure(problem):
            log.error("Dock structure unexpected: \(String(describing: problem), privacy: .public)")
            status = .unexpected(problem)
            return
        case let .success(index):
            list = children[index]
        }

        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            let watcher = Unmanaged<DockWatcher>.fromOpaque(refcon).takeUnretainedValue()
            let name = notification as String
            MainActor.assumeIsolated { watcher.handle(name) }
        }
        guard AXObserverCreate(dock.processIdentifier, callback, &created) == .success, let observer = created, let list else {
            status = .unexpected(.noItemList)
            return
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let added = AXObserverAddNotification(observer, list.ref, kAXSelectedChildrenChangedNotification as CFString, refcon)
        AXObserverAddNotification(observer, list.ref, kAXUIElementDestroyedNotification as CFString, refcon)
        guard added == .success else {
            log.error("Couldn't observe the Dock: \(added.rawValue, privacy: .public)")
            status = added == .apiDisabled ? .needsAccessibility : .unexpected(.noItemList)
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        self.observer = observer
        dockPID = dock.processIdentifier
        status = .ready
        log.info("Watching the Dock")
    }

    private func detach() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        list = nil
        dockPID = nil
    }

    private func handle(_ notification: String) {
        switch notification {
        case kAXSelectedChildrenChangedNotification:
            onHover?(currentItem())
        case kAXUIElementDestroyedNotification:
            // The Dock rebuilt its list (or restarted): find it again.
            onHover?(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { self.attach() } }
        default:
            break
        }
    }

    static func snapshot(_ element: AXElement) -> AXNodeSnapshot {
        let v = element.values([kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXURLAttribute,
                                kAXPositionAttribute, kAXSizeAttribute, AXName.isApplicationRunning])
        var frame: CGRect?
        if let p = v[4].flatMap(AXElement.point), let s = v[5].flatMap(AXElement.size) { frame = CGRect(origin: p, size: s) }
        return AXNodeSnapshot(
            role: v[0] as? String, subrole: v[1] as? String, title: v[2] as? String,
            url: v[3] as? URL, frame: frame, isApplicationRunning: (v[6] as? NSNumber)?.boolValue
        )
    }

    static func readItem(_ element: AXElement) -> DockItem? {
        DockItem(snapshot: snapshot(element))
    }
}

/// The Dock's own settings, read from its preferences when a strip is about to show.
enum DockSettingsReader {
    static func read() -> DockPreferences {
        let defaults = UserDefaults(suiteName: "com.apple.dock")
        let tile = defaults?.double(forKey: "tilesize") ?? 0
        let large = defaults?.double(forKey: "largesize") ?? 0
        return DockPreferences(
            autohide: defaults?.bool(forKey: "autohide") ?? false,
            magnification: defaults?.bool(forKey: "magnification") ?? false,
            tileSize: tile > 0 ? tile : 48,
            largeSize: large > 0 ? large : 128
        )
    }
}
