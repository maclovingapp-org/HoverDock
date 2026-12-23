#if DEBUG
import AppKit
import HoverDockCore
import MaclovingOnboarding
import SwiftUI

/// Debug-only tools, driven by launch arguments. None of them exist in Release builds.
///
/// - `-HDSnapshots <folder>`: renders every strip variant and every Settings section in light and dark
///   to PNG files (generated sample windows, settings in a temporary file, never the person's own),
///   without activating the app, then quits.
/// - `-HDOnboardingSnapshots <folder>`: every onboarding page in light and dark as `<n>-light.png` and
///   `<n>-dark.png`, drawn offscreen without activating the app.
/// - `-HDListingSnapshots <folder>`: the website listing's screenshots (strips over a Dock, Settings),
///   with generated sample windows, drawn offscreen without activating the app.
/// - `-HDJournal <file>`: appends a JSON line for every strip shown or hidden (app name, card count,
///   latency, edge, frame, display), for the acceptance journeys in script/journeys.sh.
/// - `-HDSettingsPath <file>`: reads and writes settings there instead of Application Support.
/// - `-HDSkipOnboarding`: doesn't show onboarding at launch.
/// - `-HDAssumeNoScreenRecording`: strips behave as if Screen Recording weren't allowed (titles only).
@MainActor
enum DebugTools {
    static func argument(_ name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static var skipOnboarding: Bool { ProcessInfo.processInfo.arguments.contains("-HDSkipOnboarding") }

    /// Returns true when the launch was handled here (the app should do nothing else).
    static func handleLaunchArguments() -> Bool {
        if let folder = argument("-HDSnapshots") {
            writeSnapshots(to: URL(fileURLWithPath: folder))
            NSApp.terminate(nil)
            return true
        }
        if let folder = argument("-HDOnboardingSnapshots") {
            writeOnboardingSnapshots(to: URL(fileURLWithPath: folder))
            NSApp.terminate(nil)
            return true
        }
        if let folder = argument("-HDListingSnapshots") {
            writeListingSnapshots(to: URL(fileURLWithPath: folder))
            NSApp.terminate(nil)
            return true
        }
        if let path = argument("-HDJournal") {
            let url = URL(fileURLWithPath: path)
            FileManager.default.createFile(atPath: path, contents: nil)
            let encoder = JSONEncoder()
            AppModel.shared.controller.journal = { entry in
                guard var line = try? encoder.encode(entry) else { return }
                line.append(0x0A)
                if let handle = try? FileHandle(forWritingTo: url) {
                    handle.seekToEndOfFile()
                    handle.write(line)
                    try? handle.close()
                }
            }
        }
        if ProcessInfo.processInfo.arguments.contains("-HDAssumeNoScreenRecording") {
            // Simulates a Mac where Screen Recording isn't allowed (the shell's own grant can't be revoked).
            AppModel.shared.controller.screenRecordingAllowed = { false }
        }
        if skipOnboarding {
            AppModel.shared.start()
            return true
        }
        return false
    }

    // MARK: Snapshots

    static func writeSnapshots(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let appearances: [(String, NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]

        // Strips
        let variants: [(String, Int, DockEdge, Bool, CardSize)] = [
            ("strip-bottom-medium", 3, .bottom, true, .medium),
            ("strip-bottom-large", 2, .bottom, true, .large),
            ("strip-left-column", 3, .left, true, .small),
            ("strip-titles-only", 5, .bottom, false, .medium),
            ("strip-no-windows", 0, .bottom, true, .medium),
            ("strip-scrolls", 6, .bottom, true, .medium),
        ]
        for (name, count, edge, thumbnails, size) in variants {
            for (label, appearance) in appearances {
                let model = StripModel()
                let available = name == "strip-scrolls" ? CGSize(width: 900, height: 600) : CGSize(width: 1600, height: 900)
                SampleStrip.fill(model, thumbnails: thumbnails, cardSize: size, textScale: 1, count: count, edge: edge, available: available)
                if !thumbnails { model.mode = .titlesNoPermission }
                if count > 0 { model.hoveredCardID = "sample0" }
                let size = CGSize(width: model.layout.size.width + 2 * StripPanel.shadowInset,
                                  height: model.layout.size.height + 2 * StripPanel.shadowInset)
                render(StripView(model: model), size: size, appearance: appearance,
                       backdrop: true, to: folder.appendingPathComponent("\(name)-\(label).png"))
            }
        }

        // Settings
        let model = AppModel.shared
        for size in [("normal", NSSize(width: 780, height: 560)), ("minimum", SettingsWindowController.minimumSize)] {
            for section in AppModel.Section.allCases {
                model.section = section
                for (label, appearance) in appearances {
                    renderWindow(SettingsView(model: model, macloving: MaclovingService.shared), size: size.1, appearance: appearance,
                                 to: folder.appendingPathComponent("settings-\(section.number)-\(section.rawValue)-\(size.0)-\(label).png"))
                }
            }
        }
        model.section = .behaviour
    }

    // MARK: Onboarding and listing

    /// Every onboarding page in light and dark, in the template's own view and window shape, without
    /// activating HoverDock (the template's own `writeSnapshots` activates the app).
    static func writeOnboardingSnapshots(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pages = Onboarding.pages()
        for index in pages.indices {
            for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let flow = OnboardingFlow(pages: pages, startAt: index)
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: CGSize(width: 600, height: 500)),
                                      styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.standardWindowButton(.miniaturizeButton)?.isHidden = true
                window.standardWindowButton(.zoomButton)?.isHidden = true
                window.appearance = NSAppearance(named: appearance)
                window.contentView = NSHostingView(rootView: MaclovingOnboardingView(flow: flow, style: Onboarding.style))
                guard let frameView = window.contentView?.superview else { continue }
                // 600 x 500 is MaclovingOnboardingView.size (internal to the kit). Long enough for the
                // live illustration to finish its entrance.
                capture(window, view: frameView, settle: 1.6, to: folder.appendingPathComponent("\(index + 1)-\(label).png"))
            }
        }
    }

    /// Screenshots for the macloving.app listing: generated sample windows, never the person's own.
    static func writeListingSnapshots(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        render(ListingScene(edge: .bottom, count: 3, cardSize: .medium), size: ListingScene.canvas, appearance: .aqua, backdrop: false,
               to: folder.appendingPathComponent("1-windows-above-the-dock.png"))
        render(ListingScene(edge: .bottom, count: 5, cardSize: .small), size: ListingScene.canvas, appearance: .darkAqua, backdrop: false,
               to: folder.appendingPathComponent("2-every-window-dark.png"))
        let model = AppModel.shared
        model.section = .previews
        model.showReadyStatusForSnapshots()
        renderWindow(SettingsView(model: model, macloving: MaclovingService.shared), size: NSSize(width: 780, height: 560),
                     appearance: .aqua, to: folder.appendingPathComponent("3-settings.png"))
        model.section = .behaviour
    }

    /// Renders a view in a nearly transparent window of the active app, so controls draw in their real
    /// colours, and writes it as PNG. `backdrop` lays it on a desktop-like grey so the strip's edges show.
    private static func render(_ view: some View, size: CGSize, appearance: NSAppearance.Name, backdrop: Bool, to url: URL) {
        let content = ZStack {
            if backdrop { Color(nsColor: appearance == .darkAqua ? NSColor(white: 0.18, alpha: 1) : NSColor(white: 0.82, alpha: 1)) }
            view
        }
        .frame(width: size.width, height: size.height)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = NSHostingView(rootView: content)
        capture(window, view: window.contentView!, to: url)
    }

    private static func renderWindow(_ view: some View, size: NSSize, appearance: NSAppearance.Name, to url: URL) {
        // The same window setup as SettingsWindowController, so the toolbar and title render as they do.
        let host = NSHostingController(rootView: view)
        host.sceneBridgingOptions = [.toolbars, .title]
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = AppModel.shared.section.title
        window.toolbarStyle = .unified
        window.appearance = NSAppearance(named: appearance)
        window.setContentSize(size)
        guard let frameView = window.contentView?.superview else { return }
        // Lists and toolbars lay out over a few run-loop passes.
        capture(window, view: frameView, settle: 1.5, to: url)
    }

    private static func capture(_ window: NSWindow, view: NSView, settle: TimeInterval = 0.5, to url: URL) {
        // Drawn without activating HoverDock, so the person's focus never moves. Native controls draw in
        // their inactive-window state here.
        window.alphaValue = 0.01
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(settle))
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }
}
/// A listing screenshot: a desktop with a Dock shelf and HoverDock's strip of sample windows beside it.
struct ListingScene: View {
    static let canvas = CGSize(width: 1000, height: 460)
    let edge: DockEdge
    let count: Int
    let cardSize: CardSize
    @State private var model = StripModel()
    private let tile: CGFloat = 44
    private let tiles = 7
    private let hovered = 3

    var body: some View {
        ZStack(alignment: edge == .left ? .leading : .bottom) {
            Color(nsColor: .windowBackgroundColor)
            if edge == .left {
                HStack(alignment: .center, spacing: 0) {
                    dock
                    strip.padding(.leading, 6)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 10)
            } else {
                VStack(alignment: .center, spacing: 0) {
                    Spacer(minLength: 0)
                    strip.padding(.bottom, 6)
                    dock
                }
                .padding(.bottom, 10)
            }
        }
        .frame(width: Self.canvas.width, height: Self.canvas.height)
        .onAppear {
            SampleStrip.fill(model, thumbnails: true, cardSize: cardSize, textScale: 1, count: count, edge: edge)
            model.hoveredCardID = "sample0"
        }
    }

    private var strip: some View {
        StripView(model: model)
            .allowsHitTesting(false)
            .frame(width: model.layout.size.width + 2 * StripPanel.shadowInset,
                   height: model.layout.size.height + 2 * StripPanel.shadowInset)
    }

    @ViewBuilder private var dock: some View {
        let layout = edge == .left ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            ForEach(0..<tiles, id: \.self) { index in
                if index == hovered, let icon = model.appIcon {
                    Image(nsImage: icon).resizable().frame(width: tile + 6, height: tile + 6).padding(-3)
                } else {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.quaternary).frame(width: tile, height: tile)
                }
            }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
#endif
