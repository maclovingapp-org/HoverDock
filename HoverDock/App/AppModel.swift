import AppKit
import HoverDockCore
import Observation
import os

/// The app's state: settings (saved as they change), permissions, the Dock's status and the preview
/// controller.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    enum Section: String, CaseIterable, Identifiable {
        case behaviour, previews, exclusions, permissions
        var id: String { rawValue }

        var title: String {
            switch self {
            case .behaviour: "Behaviour"
            case .previews: "Previews"
            case .exclusions: "Exclusions"
            case .permissions: "Permissions"
            }
        }

        var systemImage: String {
            switch self {
            case .behaviour: "cursorarrow.rays"
            case .previews: "rectangle.on.rectangle"
            case .exclusions: "nosign"
            case .permissions: "hand.raised"
            }
        }

        /// What Settings search matches for this section: its title and the names of its settings.
        var searchTerms: [String] {
            switch self {
            case .behaviour:
                ["Show previews", "Delay", "Peek at windows", "Peek delay", "Clicking the app in front", "Dock click",
                 "Open at login", "Menu bar icon", "Text size"]
            case .previews:
                ["Thumbnails", "Card size", "Minimized windows", "Windows on other Spaces", "Screen Recording"]
            case .exclusions:
                ["Excluded apps", "Add app", "Running app", "Leave alone"]
            case .permissions:
                ["Accessibility", "Screen Recording", "Dock", "Reset permission", "Welcome", "Settings file"]
            }
        }

        func matches(_ query: String) -> Bool {
            let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return true }
            return ([title] + searchTerms).contains { $0.localizedCaseInsensitiveContains(q) }
        }

        var number: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }
    }

    var settings: HoverDockSettings {
        didSet {
            guard settings != oldValue else { return }
            controller.settings = settings
            store.save(settings)
        }
    }

    let permissions = Permissions()
    let controller = PreviewController()
    private(set) var dockStatus: DockWatcher.Status = .starting
    private(set) var settingsIssue: SettingsStore.LoadIssue?
    var section: Section = .behaviour
    private(set) var openAtLogin = LoginItem.isEnabled
    private(set) var loginNeedsApproval = LoginItem.needsApproval

    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private var started = false

    private init() {
        store = SettingsStore(fileURL: Self.settingsURL)
        settings = store.load()
        settingsIssue = store.issue
        controller.settings = settings
        controller.screenRecordingAllowed = { [permissions] in
            permissions.refresh()
            return permissions.screenRecording
        }
        permissions.onChange = { [weak self] in
            guard let self, self.started else { return }
            self.controller.recheck()
            self.dockStatus = self.controller.status
        }
        controller.onStatusChange = { [weak self] status in
            self?.dockStatus = status
            self?.controller.journal?(PreviewController.JournalEntry(event: "status:\(status)"))
        }
    }

    /// Application Support, or (Debug builds only) a path given with `-HDSettingsPath`, or a temporary
    /// file while writing snapshots, so tools never touch the person's settings.
    private static var settingsURL: URL {
        // Hosting unit tests: never the person's settings.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return FileManager.default.temporaryDirectory.appendingPathComponent("HoverDock-tests-\(UUID().uuidString).json")
        }
        #if DEBUG
        if let path = DebugTools.argument("-HDSettingsPath") { return URL(fileURLWithPath: path) }
        if DebugTools.argument("-HDSnapshots") != nil || DebugTools.argument("-HDListingSnapshots") != nil {
            return FileManager.default.temporaryDirectory.appendingPathComponent("HoverDock-snapshots-\(UUID().uuidString).json")
        }
        #endif
        return SettingsStore.defaultURL(appName: AppIdentity.name)
    }

    #if DEBUG
    /// Listing screenshots show Settings as it looks once HoverDock is running.
    func showReadyStatusForSnapshots() { dockStatus = .ready }
    #endif

    func start() {
        guard !started else { return }
        started = true
        controller.start()
        dockStatus = controller.status
        controller.journal?(PreviewController.JournalEntry(event: "status:\(dockStatus)"))
    }

    /// One line for the menu bar menu and the Permissions section.
    var statusLine: String {
        if !settings.isEnabled { return "Previews paused" }
        switch dockStatus {
        case .starting: return "Starting"
        case .ready: return "Previews on"
        case .needsAccessibility: return "Needs Accessibility"
        case .dockNotRunning: return "Waiting for the Dock"
        case .unexpected: return "Previews off: the Dock isn't readable"
        }
    }

    var isWorking: Bool { settings.isEnabled && dockStatus == .ready }

    func permissionsChanged() {
        permissions.refresh()
        controller.recheck()
        dockStatus = controller.status
    }

    // MARK: Exclusions (undoable)

    func exclude(_ apps: [ExcludedApp], undoManager: UndoManager?) {
        let new = apps.filter { app in !settings.excludedApps.contains { $0.bundleID == app.bundleID } }
        guard !new.isEmpty else { return }
        settings.excludedApps.append(contentsOf: new)
        settings.excludedApps.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.include(new, undoManager: undoManager) }
        }
        undoManager?.setActionName(new.count == 1 ? "Exclude \(new[0].name)" : "Exclude Apps")
    }

    func include(_ apps: [ExcludedApp], undoManager: UndoManager?) {
        let ids = Set(apps.map(\.bundleID))
        let removed = settings.excludedApps.filter { ids.contains($0.bundleID) }
        guard !removed.isEmpty else { return }
        settings.excludedApps.removeAll { ids.contains($0.bundleID) }
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.exclude(removed, undoManager: undoManager) }
        }
        undoManager?.setActionName(removed.count == 1 ? "Remove \(removed[0].name)" : "Remove Apps")
    }

    /// Reads an app bundle's identity for the exclusion list.
    static func excludedApp(at url: URL) -> ExcludedApp? {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return nil }
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return ExcludedApp(bundleID: id, name: name)
    }

    // MARK: Open at login

    func setOpenAtLogin(_ on: Bool) {
        LoginItem.set(on)
        openAtLogin = LoginItem.isEnabled
        loginNeedsApproval = LoginItem.needsApproval
    }
}
