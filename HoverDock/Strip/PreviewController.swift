import AppKit
import HoverDockCore
import os
import SwiftUI

/// Runs HoverDock: listens to the Dock, applies the hover rules (`HoverMachine`), loads the hovered app's
/// windows, shows and positions the strip, captures thumbnails, handles the card buttons, the peek and the
/// optional Dock click behaviour.
@MainActor
final class PreviewController {
    let model = StripModel()
    var settings = HoverDockSettings() {
        didSet { settingsChanged(from: oldValue) }
    }
    /// Whether Screen Recording is allowed right now.
    var screenRecordingAllowed: () -> Bool = { CGPreflightScreenCaptureAccess() }
    var onStatusChange: ((DockWatcher.Status) -> Void)?
    /// Debug builds can log every show and hide for the acceptance journeys.
    var journal: ((JournalEntry) -> Void)?

    struct JournalEntry: Codable {
        var event: String
        var app: String?
        var windows: Int?
        var latencyMS: Double?
        var edge: String?
        var frame: CGRect?
        var display: String?
        var arrangement: String?
    }

    private let watcher = DockWatcher()
    private let thumbnails = ThumbnailService()
    private let clicks = DockClickMonitor()
    private let peek = PeekWindow()
    private var machine = HoverMachine<DockItem>(showDelay: 0.35, graceDelay: StripStyle.graceToHide)
    private var panel: StripPanel?
    private var showTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    private var thumbnailTask: Task<Void, Never>?
    private var peekTask: Task<Void, Never>?
    private var prefetch: (item: DockItem, task: Task<AppWindows?, Never>)?
    private var current: AppWindows?
    private var currentItem: DockItem?
    private var showRequestedAt: ContinuousClock.Instant?
    private var showGeneration = 0
    private var isShown = false
    private let log = Logger(subsystem: "com.macloving.hoverdock", category: "strip")

    var status: DockWatcher.Status { watcher.status }

    init() {
        model.actions = StripModel.Actions(
            raise: { [weak self] in self?.raise($0) },
            close: { [weak self] in self?.close($0) },
            minimize: { [weak self] in self?.minimize($0) },
            newWindow: { [weak self] in self?.newWindow() },
            hover: { [weak self] in self?.hoverCard($0) },
            middleClick: { [weak self] card in
                self?.journal?(JournalEntry(event: card == nil ? "middle-click missed" : "middle-click", app: self?.model.appName))
            }
        )
        watcher.onHover = { [weak self] in self?.dockHover($0) }
        watcher.onStatusChange = { [weak self] status in
            if status != .ready { self?.dismiss() }
            self?.onStatusChange?(status)
        }
        clicks.onClick = { [weak self] click, frontmost in self?.dockClick(click, frontmost: frontmost) }
    }

    func start() {
        machine.showDelay = settings.hoverDelay
        watcher.start()
    }

    func stop() {
        dismiss()
        watcher.stop()
    }

    /// Re-checks Accessibility and the Dock (after a permission change).
    func recheck() { watcher.attachIfNeeded() }

    // MARK: Hover

    private func dockHover(_ item: DockItem?) {
        guard settings.isEnabled, watcher.status == .ready else { return }
        if item != nil {
            if !clicks.isActive {
                clicks.dockFrame = cocoaFrame(watcher.listFrame) ?? .zero
                clicks.activate()
            }
        }
        if let item, item.isPreviewable, let app = runningApp(for: item), !settings.isExcluded(bundleID: app.bundleIdentifier) {
            startPrefetch(item, app: app)
            run(machine.handle(.hoverItem(item)))
        } else {
            run(machine.handle(.hoverNone))
            if item == nil, machine.state == .idle { clicks.deactivate() }
        }
    }

    private func run(_ effects: [HoverMachine<DockItem>.Effect]) {
        for effect in effects {
            switch effect {
            case let .scheduleShow(delay, token):
                showTask?.cancel()
                showTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled, let self else { return }
                    self.run(self.machine.handle(.showTimerFired(token: token)))
                }
            case let .scheduleHide(delay, token):
                hideTask?.cancel()
                hideTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled, let self else { return }
                    self.run(self.machine.handle(.hideTimerFired(token: token)))
                }
            case let .show(item):
                showRequestedAt = .now
                Task { await self.show(item) }
            case .hide:
                hide()
            }
        }
    }

    private func stripEntered() { run(machine.handle(.stripEntered)) }

    private func stripExited() {
        hoverCard(nil)
        model.hoveredCardID = nil
        run(machine.handle(.stripExited))
    }

    /// Hides the strip now (a Dock click, a permission change, pausing).
    func dismiss() {
        let effects = machine.handle(.dismiss)
        if effects.isEmpty { hide() } else { run(effects) }
    }

    // MARK: Loading

    private func runningApp(for item: DockItem) -> NSRunningApplication? {
        guard let url = item.url else { return nil }
        let apps = NSWorkspace.shared.runningApplications
        // Nearly always the same path; resolving links reads the disk for every running app.
        if let app = apps.first(where: { $0.bundleURL?.path == url.path }) { return app }
        let path = url.resolvingSymlinksInPath().path
        return apps.first { $0.bundleURL?.resolvingSymlinksInPath().path == path }
    }

    private func request(for app: NSRunningApplication, item: DockItem) -> WindowInventory.Request {
        let displays = DisplayInfo.current()
        let dockDisplay = watcher.listFrame.flatMap { DisplayInfo.display(for: $0, in: displays) }
        return WindowInventory.Request(
            pid: app.processIdentifier, appName: app.localizedName ?? item.title, bundleID: app.bundleIdentifier,
            bundleURL: app.bundleURL, isHidden: app.isHidden, dockDisplay: dockDisplay, displays: displays,
            options: WindowMerger.Options(includeMinimized: settings.showMinimized,
                                          includeOtherSpaces: settings.showOtherSpaces && screenRecordingAllowed())
        )
    }

    /// Starts reading an app's windows as soon as the pointer reaches its icon, so they are ready when the
    /// delay ends.
    private func startPrefetch(_ item: DockItem, app: NSRunningApplication) {
        if let prefetch, prefetch.item == item { return }
        prefetch?.task.cancel()
        let request = request(for: app, item: item)
        prefetch = (item, Task { [weak self] () -> AppWindows? in
            let windows = await WindowInventory.load(request)
            self?.lastPrefetched = (item, windows)
            return windows
        })
    }

    private func windows(for item: DockItem) async -> AppWindows? {
        if let prefetch, prefetch.item == item { return await prefetch.task.value }
        guard let app = runningApp(for: item) else { return nil }
        let request = request(for: app, item: item)
        let task: Task<AppWindows?, Never> = Task { await WindowInventory.load(request) }
        prefetch = (item, task)
        return await task.value
    }

    // MARK: Showing

    private func show(_ item: DockItem) async {
        showGeneration += 1
        let generation = showGeneration
        guard let windows = await windows(for: item), generation == showGeneration, machine.visibleItem == item else { return }
        current = windows
        currentItem = item
        present(windows, item: item)
    }

    private func present(_ windows: AppWindows, item: DockItem) {
        guard let listFrame = watcher.listFrame else { return }
        let itemFrame = watcher.currentItem().flatMap { $0 == item ? $0.frame : nil } ?? item.frame
        let displays = DisplayInfo.current()
        guard let display = DisplayInfo.display(for: listFrame, in: displays) else { return }
        let edge = DockEdge.detect(listFrame: listFrame, screenFrame: display.frame)
        let prefs = DockSettingsReader.read()
        let thumbnailsOn = settings.thumbnailsEnabled && screenRecordingAllowed()
        let scale = settings.textSize.scale
        let available = StripPlacement.availableSize(edge: edge, item: itemFrame, list: listFrame, display: display, preferences: prefs)
        let layout = StripLayout.compute(windowCount: windows.cards.count, edge: edge, thumbnails: thumbnailsOn,
                                         cardSize: settings.cardSize, available: available, textScale: scale)

        let switching = model.appName != windows.appName
        if switching { model.thumbnails = [:]; model.hoveredCardID = nil; peek.hide() }
        model.appName = windows.appName
        model.appIcon = windows.bundleURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
        model.cards = windows.cards
        // Keep the frames of cards that stay: SwiftUI keeps their views, so they aren't measured again.
        let ids = Set(windows.cards.map(\.id))
        model.cardFrames = model.cardFrames.filter { ids.contains($0.key) }
        model.closingIDs = []
        model.edge = edge
        model.textScale = scale
        model.mode = thumbnailsOn ? .thumbnails : (settings.thumbnailsEnabled ? .titlesNoPermission : .titlesByChoice)
        model.newWindowTitle = windows.cards.isEmpty ? (windows.newWindow?.title ?? (windows.bundleURL != nil ? "New Window" : nil)) : nil
        model.layout = layout

        let content = StripPlacement.frame(size: layout.size, item: itemFrame, list: listFrame, edge: edge, display: display, preferences: prefs)
        let inset = StripPanel.shadowInset
        let frame = cocoaFrame(content.insetBy(dx: -inset, dy: -inset)) ?? .zero
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let wasVisible = panel.isVisible && isShown
        isShown = true
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if wasVisible {
            // Moving to another Dock item: the strip's size and content change with it, so it moves at once.
            // Animating the frame would show the new content clipped mid-way.
            panel.setFrame(frame, display: true)
        } else if panel.isVisible {
            // Coming back while it is still fading out: carry on from the current opacity, so it doesn't
            // flash to nothing and slide in again.
            panel.setFrame(frame, display: true)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = reduceMotion ? StripMotion.reducedFade : StripMotion.appear * Double(1 - panel.alphaValue)
                ctx.timingFunction = StripMotion.appearCurve
                panel.animator().alphaValue = 1
            }
        } else {
            var start = frame
            if !reduceMotion {
                switch edge {
                case .bottom: start.origin.y -= StripStyle.appearTravel
                case .left: start.origin.x -= StripStyle.appearTravel
                case .right: start.origin.x += StripStyle.appearTravel
                }
            }
            panel.setFrame(start, display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = reduceMotion ? StripMotion.reducedFade : StripMotion.appear
                ctx.timingFunction = StripMotion.appearCurve
                panel.animator().alphaValue = 1
                panel.animator().setFrame(frame, display: true)
            }
        }
        clicks.dockFrame = cocoaFrame(listFrame) ?? .zero

        var latency: Double?
        if let start = showRequestedAt {
            let elapsed = ContinuousClock.now - start
            latency = Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000
            showRequestedAt = nil
            log.info("Strip shown in \(latency ?? 0, format: .fixed(precision: 1)) ms with \(windows.cards.count) cards")
        }
        journal?(JournalEntry(event: "show", app: windows.appName, windows: windows.cards.count, latencyMS: latency,
                              edge: edge.rawValue, frame: content, display: display.name, arrangement: "\(layout.arrangement)"))
        if thumbnailsOn { loadThumbnails(for: windows) }
    }

    private func loadThumbnails(for windows: AppWindows) {
        thumbnailTask?.cancel()
        let cards = windows.cards
        let m = model.layout.metrics
        let backing = NSScreen.main?.backingScaleFactor ?? 2
        let maxPixels = CGSize(width: m.well.width * backing, height: m.well.height * backing)
        thumbnailTask = Task { [thumbnails, weak self] in
            // Minimised windows can't be captured: show the last thumbnail HoverDock saw, if any.
            for card in cards where card.location == .minimized {
                if let id = card.windowID, let image = await thumbnails.cached(id, stale: true) {
                    self?.setThumbnail(image, for: card.id)
                }
            }
            let live = cards.filter { $0.location != .minimized && $0.location != .hidden }.compactMap(\.windowID)
            let idsToCards = Dictionary(cards.compactMap { c in c.windowID.map { ($0, c.id) } }, uniquingKeysWith: { a, _ in a })
            await thumbnails.capture(live, maxPixels: maxPixels) { id, image in
                await MainActor.run {
                    guard !Task.isCancelled, let cardID = idsToCards[id] else { return }
                    self?.setThumbnail(image, for: cardID)
                }
            }
        }
    }

    private func setThumbnail(_ image: CGImage, for cardID: String) {
        guard model.cards.contains(where: { $0.id == cardID }) else { return }
        model.thumbnails[cardID] = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    private func hide() {
        showGeneration += 1
        thumbnailTask?.cancel()
        peekTask?.cancel()
        peek.hide()
        showTask?.cancel()
        hideTask?.cancel()
        if let panel, isShown {
            isShown = false
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = reduceMotion ? StripMotion.reducedFade : StripMotion.disappear
                ctx.timingFunction = StripMotion.disappearCurve
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak panel] in
                MainActor.assumeIsolated {
                    guard let panel, panel.alphaValue == 0 else { return }
                    panel.orderOut(nil)
                }
            })
            journal?(JournalEntry(event: "hide", app: model.appName))
        }
        model.hoveredCardID = nil
        current = nil
        currentItem = nil
        prefetch?.task.cancel()
        prefetch = nil
        Task { [thumbnails] in await thumbnails.endShow() }
        if watcher.currentItem() == nil { clicks.deactivate() }
    }

    private func makePanel() -> StripPanel {
        StripPanel(rootView: StripView(model: model), model: model,
                   onEnter: { [weak self] in self?.stripEntered() },
                   onExit: { [weak self] in self?.stripExited() })
    }

    /// Reloads the strip's windows after a card action, keeping it in place.
    private func refresh() {
        guard let item = currentItem, let app = current.flatMap({ NSRunningApplication(processIdentifier: $0.pid) }) else { return }
        let request = request(for: app, item: item)
        Task {
            let windows = await WindowInventory.load(request)
            guard currentItem == item, machine.visibleItem == item else { return }
            current = windows
            let kept = model.thumbnails
            present(windows, item: item)
            for card in windows.cards where kept[card.id] != nil && model.thumbnails[card.id] == nil {
                model.thumbnails[card.id] = kept[card.id]
            }
        }
    }

    // MARK: Card actions

    private func raise(_ card: PreviewWindow) {
        guard let windows = current else { return }
        let pid = windows.pid
        if let element = windows.element(for: card) {
            Task { await WindowActions.raise(element, pid: pid) }
        } else {
            let title = card.title
            Task { await WindowActions.raiseElsewhere(title: title, pid: pid) }
        }
        dismiss()
    }

    private func close(_ card: PreviewWindow) {
        guard let windows = current, let element = windows.element(for: card), card.canClose else { return }
        model.closingIDs.insert(card.id)
        let pid = windows.pid
        Task {
            let outcome = await WindowActions.close(element, pid: pid)
            journal?(JournalEntry(event: "close \(outcome)", app: windows.appName))
            switch outcome {
            case .closed:
                refresh()
            case .askingToSave:
                // The app is asking about unsaved changes; get out of the way so it can be answered.
                dismiss()
            case .failed:
                model.closingIDs.remove(card.id)
            }
        }
    }

    private func minimize(_ card: PreviewWindow) {
        guard let windows = current, let element = windows.element(for: card) else { return }
        // Keep its thumbnail for the minimised card.
        if let image = model.thumbnails[card.id] { model.thumbnails[card.id] = image }
        Task {
            await WindowActions.minimize(element)
            try? await Task.sleep(for: .milliseconds(350))
            refresh()
        }
    }

    private func newWindow() {
        guard let windows = current else { return }
        let pid = windows.pid
        if let item = windows.newWindow?.item {
            Task { await WindowActions.newWindow(item, pid: pid) }
        } else if let url = windows.bundleURL {
            // Opening a running app asks it to reopen, which makes most apps open a window.
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        }
        dismiss()
    }

    // MARK: Peek

    private func hoverCard(_ card: PreviewWindow?) {
        peekTask?.cancel()
        guard let card, settings.peekEnabled, card.canPeek, let primary = NSScreen.screens.first else {
            peek.hide()
            return
        }
        let delay = settings.peekDelay
        let thumbnailsOn = model.mode == .thumbnails
        let frame = card.frame.flippedVertically(primaryHeight: primary.frame.height)
        let backing = NSScreen.screens.first { $0.frame.intersects(frame) }?.backingScaleFactor ?? 2
        peekTask = Task { [thumbnails, weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            var image: CGImage?
            if thumbnailsOn, let id = card.windowID {
                image = await thumbnails.captureFull(id, maxPixels: CGSize(width: frame.width * backing, height: frame.height * backing))
            }
            guard !Task.isCancelled, let self, self.model.hoveredCardID == card.id else { return }
            self.peek.show(frame: frame, image: image, title: card.title,
                           reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        }
    }

    // MARK: Dock clicks

    private func dockClick(_ click: DockClickMonitor.Click, frontmost: pid_t?) {
        let hovered = watcher.currentItem()
        let snapshot = current ?? lastPrefetched.flatMap { $0.item == hovered ? $0.windows : nil }
        dismiss()
        guard click == .plain, settings.dockClickAction != .off, let frontmost, let snapshot, snapshot.pid == frontmost else { return }
        // Only when the app already had a window showing: otherwise the Dock's click is bringing one back.
        guard snapshot.cards.contains(where: \.canPeek) else { return }
        let pid = frontmost
        switch settings.dockClickAction {
        case .hideApp:
            NSRunningApplication(processIdentifier: pid)?.hide()
        case .minimizeWindows:
            Task { await WindowActions.minimizeAll(pid: pid) }
        case .off:
            break
        }
    }

    /// The windows read when the pointer last reached an icon, for the Dock click option.
    private var lastPrefetched: (item: DockItem, windows: AppWindows?)?

    // MARK: Settings

    private func settingsChanged(from old: HoverDockSettings) {
        machine.showDelay = settings.hoverDelay
        if !settings.isEnabled && old.isEnabled { dismiss(); clicks.deactivate() }
        if settings.thumbnailsEnabled != old.thumbnailsEnabled || settings.cardSize != old.cardSize
            || settings.textSize != old.textSize || settings.excludedApps != old.excludedApps
            || settings.showMinimized != old.showMinimized || settings.showOtherSpaces != old.showOtherSpaces {
            dismiss()
        }
        if !settings.thumbnailsEnabled { Task { [thumbnails] in await thumbnails.clear() } }
    }

    // MARK: Coordinates

    private func cocoaFrame(_ rect: CGRect?) -> CGRect? {
        guard let rect, let primary = NSScreen.screens.first else { return nil }
        return rect.flippedVertically(primaryHeight: primary.frame.height)
    }
}
