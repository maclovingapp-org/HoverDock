import AppKit
import HoverDockCore
import MaclovingKit
import SwiftUI

/// Settings: a native sidebar of categories with search, and the chosen category as a grouped form.
struct SettingsView: View {
    @Bindable var model: AppModel
    @ObservedObject var macloving: Macloving
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var sections: [AppModel.Section] { AppModel.Section.allCases.filter { $0.matches(query) } }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { Optional(model.section) }, set: { if let s = $0 { model.section = s } })) {
                ForEach(sections) { section in
                    SettingsSidebarRow(section: section).tag(section)
                }
            }
            .listStyle(.sidebar)
            .searchable(text: $query, placement: .sidebar, prompt: "Search")
            .searchFocused($searchFocused)
            .overlay {
                if sections.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            SettingsPage(model: model, macloving: macloving)
                .navigationTitle(model.section.title)
        }
        .background {
            // Command-F moves to the search field, as Find does in any Mac window.
            Button("Search Settings") { searchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .onChange(of: query) {
            // Searching moves to the first matching category, so the setting is in view.
            if let first = sections.first, !sections.contains(model.section) { model.section = first }
        }
        .frame(minWidth: SettingsWindowController.minimumSize.width, minHeight: SettingsWindowController.minimumSize.height)
    }
}

/// One Settings category in the sidebar, at the compact Macloving scale: 13 pt label, 14 pt symbol
/// centred in an 18 pt column. The list owns the row height, the selection and keyboard behaviour.
struct SettingsSidebarRow: View {
    static let labelSize: CGFloat = 13
    static let symbolSize: CGFloat = 14
    static let iconColumn: CGFloat = 18

    let section: AppModel.Section

    var body: some View {
        Label {
            Text(section.title).font(.system(size: Self.labelSize))
        } icon: {
            Image(systemName: section.systemImage)
                .font(.system(size: Self.symbolSize))
                .frame(width: Self.iconColumn)
        }
    }
}

private struct SettingsPage: View {
    /// Rows stop growing past this width, so labels and their controls stay close on a wide window.
    static let readableWidth: CGFloat = 640

    @Bindable var model: AppModel
    @ObservedObject var macloving: Macloving
    @State private var width: CGFloat = 0

    var body: some View {
        Form {
            switch model.section {
            case .behaviour: BehaviourSection(model: model)
            case .previews: PreviewsSection(model: model)
            case .exclusions: ExclusionsSection(model: model)
            case .permissions: PermissionsSection(model: model)
            }
        }
        .formStyle(.grouped)
        // The extra space goes after the groups, so they stay leading-aligned under the title and the
        // scroller stays at the window's edge.
        .contentMargins(.trailing, max(0, width - Self.readableWidth), for: .scrollContent)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// A setting's name with its explanation underneath, as grouped forms show them.
private struct SettingLabel: View {
    let title: String
    let note: String

    init(_ title: String, note: String) {
        self.title = title
        self.note = note
    }

    var body: some View {
        Text(title)
        Text(note)
    }
}

/// A slider with its value beside it.
private struct ValueSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: String
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: $value, in: range, step: step) { Text(title) }
                .labelsHidden()
                .frame(width: 170)
            Text(String(format: format, value))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .accessibilityValue(String(format: format, value))
    }
}

// MARK: - Behaviour

private struct BehaviourSection: View {
    @Bindable var model: AppModel

    var body: some View {
        Section("Hover") {
            Toggle(isOn: $model.settings.isEnabled) {
                SettingLabel("Show previews", note: "Rest the pointer on an app in the Dock to see its windows.")
            }
            LabeledContent {
                ValueSlider(value: $model.settings.hoverDelay, range: HoverDockSettings.hoverDelayRange, step: 0.05,
                            format: "%.2f s", title: "Delay")
            } label: {
                SettingLabel("Delay", note: "How long the pointer rests on an icon before its strip appears.")
            }
            Toggle(isOn: $model.settings.peekEnabled) {
                SettingLabel("Peek at windows", note: "Rest on a card to see that window full size, where it is.")
            }
            LabeledContent {
                ValueSlider(value: $model.settings.peekDelay, range: HoverDockSettings.peekDelayRange, step: 0.1,
                            format: "%.1f s", title: "Peek delay")
            } label: {
                SettingLabel("Peek delay", note: model.settings.peekEnabled
                             ? "How long to rest on a card before the peek." : "Turn on Peek at windows to change this.")
            }
            .disabled(!model.settings.peekEnabled)
        }

        Section("Dock click") {
            Picker(selection: $model.settings.dockClickAction) {
                Text("As usual").tag(DockClickAction.off)
                Text("Hide it").tag(DockClickAction.hideApp)
                Text("Minimize its windows").tag(DockClickAction.minimizeWindows)
            } label: {
                SettingLabel("Clicking the app in front",
                             note: "What clicking the Dock icon of the app you are using does. Other clicks are never changed.")
            }
        }

        Section("HoverDock") {
            Toggle(isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) })) {
                SettingLabel("Open at login", note: model.loginNeedsApproval
                             ? "Approve HoverDock in System Settings › General › Login Items." : "Start HoverDock when you log in.")
            }
            Toggle(isOn: $model.settings.showMenuBarIcon) {
                SettingLabel("Menu bar icon", note: "When it's hidden, open HoverDock again to reach these settings.")
            }
            Picker(selection: $model.settings.textSize) {
                Text("Standard").tag(TextSize.standard)
                Text("Large").tag(TextSize.large)
                Text("Larger").tag(TextSize.larger)
            } label: {
                SettingLabel("Text size", note: "In strips.")
            }
        }
    }
}

// MARK: - Previews

private struct PreviewsSection: View {
    @Bindable var model: AppModel

    var body: some View {
        let granted = model.permissions.screenRecording
        Section {
            Specimen(settings: model.settings, screenRecording: granted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        } header: {
            Text("Preview")
        }

        Section("Cards") {
            Toggle(isOn: $model.settings.thumbnailsEnabled) {
                SettingLabel("Thumbnails", note: granted
                             ? "A picture of each window, taken as the strip appears."
                             : "Needs Screen Recording. Without it, strips list window titles.")
            }
            if !granted && model.settings.thumbnailsEnabled {
                LabeledContent("Screen Recording") {
                    Button("Allow…") { model.permissions.requestScreenRecording() }
                }
            }
            Picker(selection: $model.settings.cardSize) {
                Text("Small").tag(CardSize.small)
                Text("Medium").tag(CardSize.medium)
                Text("Large").tag(CardSize.large)
            } label: {
                SettingLabel("Card size", note: "How big thumbnails are.")
            }
            .pickerStyle(.segmented)
            .disabled(!model.settings.thumbnailsEnabled || !granted)
        }

        Section("Which windows") {
            Toggle(isOn: $model.settings.showMinimized) {
                SettingLabel("Minimized windows", note: "Listed after open windows; click one to restore it.")
            }
            Toggle(isOn: $model.settings.showOtherSpaces) {
                SettingLabel("Windows on other Spaces", note: granted
                             ? "Listed after this Space's windows; click one to go to it."
                             : "Needs Screen Recording, which gives their titles.")
            }
        }
    }
}

/// A live preview of a strip with the current settings.
private struct Specimen: View {
    let settings: HoverDockSettings
    let screenRecording: Bool
    @State private var model = StripModel()

    var body: some View {
        StripView(model: model)
            .allowsHitTesting(false)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: (model.layout.size.width + 2 * StripPanel.shadowInset) * scale,
                   height: (model.layout.size.height + 2 * StripPanel.shadowInset) * scale, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Preview of a strip with the current settings")
            .onAppear(perform: update)
            .onChange(of: settings) { update() }
            .onChange(of: screenRecording) { update() }
    }

    private var scale: CGFloat {
        let width = model.layout.size.width + 2 * StripPanel.shadowInset
        return min(1, 440 / max(width, 1))
    }

    private func update() {
        SampleStrip.fill(model, thumbnails: settings.thumbnailsEnabled && screenRecording, cardSize: settings.cardSize,
                         textScale: settings.textSize.scale, count: 3, edge: .bottom)
        model.mode = settings.thumbnailsEnabled ? (screenRecording ? .thumbnails : .titlesNoPermission) : .titlesByChoice
    }
}

// MARK: - Exclusions

private struct ExclusionsSection: View {
    @Bindable var model: AppModel
    @Environment(\.undoManager) private var undoManager
    @State private var dropTargeted = false

    var body: some View {
        Section {
            if model.settings.excludedApps.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("No apps excluded")
                    Text("Add an app below, or drag one here from the Finder.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } else {
                ForEach(model.settings.excludedApps) { app in
                    ExclusionRow(app: app) { model.include([app], undoManager: undoManager) }
                }
            }
        } header: {
            Text("HoverDock leaves these apps alone. Their Dock icons behave as usual.")
                .textCase(nil)
        }
        .dropDestination(for: URL.self) { urls, _ in
            let apps = urls.filter { $0.pathExtension == "app" }.compactMap(AppModel.excludedApp(at:))
            model.exclude(apps, undoManager: undoManager)
            return !apps.isEmpty
        } isTargeted: { dropTargeted = $0 }

        Section {
            HStack {
                Button("Add App…") { ExclusionPicker.present(model: model, undoManager: undoManager) }
                Menu("Add Running App") {
                    let apps = runningApps()
                    if apps.isEmpty { Text("No other apps are running") }
                    ForEach(apps, id: \.bundleID) { app in
                        Button(app.name) { model.exclude([app], undoManager: undoManager) }
                    }
                }
                .fixedSize()
                Spacer()
            }
        }
    }

    private func runningApps() -> [ExcludedApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != AppIdentity.bundleID }
            .compactMap { app in app.bundleIdentifier.map { ExcludedApp(bundleID: $0, name: app.localizedName ?? $0) } }
            .filter { app in !model.settings.excludedApps.contains { $0.bundleID == app.bundleID } }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

private struct ExclusionRow: View {
    let app: ExcludedApp
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: icon).resizable().frame(width: 24, height: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name)
                Text(app.bundleID).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Remove", action: remove)
                .accessibilityLabel("Remove \(app.name)")
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Remove") { remove() }
    }

    private var icon: NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .application)
    }
}

// MARK: - Permissions

private struct PermissionsSection: View {
    @Bindable var model: AppModel
    @State private var confirmReset = false

    var body: some View {
        let ax = model.permissions.accessibility
        Section {
            LabeledContent {
                PermissionStatus(granted: ax)
            } label: {
                SettingLabel("Accessibility", note: "HoverDock reads which Dock icon the pointer is on and lists that app's windows. It raises, closes and minimizes them when you click a card.")
            }
            if !ax {
                LabeledContent {
                    Button("Allow Accessibility…") { model.permissions.requestAccessibility() }
                        .buttonStyle(.borderedProminent)
                } label: {
                    SettingLabel("Allow HoverDock", note: "macOS adds this copy of HoverDock to the list. Switch it on there.")
                }
                LabeledContent {
                    Button("Reset…") { confirmReset = true }
                        .disabled(model.permissions.resetState == .resetting)
                } label: {
                    SettingLabel("Already switched on?", note: resetNote)
                }
            }
        } header: {
            Text("Required")
        }
        .confirmationDialog("Reset HoverDock's Accessibility permission?", isPresented: $confirmReset) {
            Button("Reset and Allow Again") { model.permissions.resetAccessibility() }
        } message: {
            Text("This removes HoverDock's entry from the Accessibility list, including one left by another copy of HoverDock. macOS then asks to add this copy, and you switch it on again.")
        }

        Section {
            LabeledContent {
                if model.permissions.screenRecording {
                    PermissionStatus(granted: true)
                } else {
                    Button("Allow…") { model.permissions.requestScreenRecording() }
                }
            } label: {
                SettingLabel("Screen Recording", note: "For thumbnails and for windows on other Spaces. HoverDock captures windows only as a strip appears, keeps them in memory for a moment and never saves or sends them.")
            }
        } header: {
            Text("Optional")
        }

        Section("Dock") {
            dockStatus
            if let issue = model.settingsIssue {
                LabeledContent {
                    EmptyView()
                } label: {
                    SettingLabel("Settings file", note: issueText(issue))
                }
            }
            LabeledContent("Welcome pages") {
                Button("Show Welcome Again") { Onboarding.show() }
            }
        }
    }

    private var resetNote: String {
        switch model.permissions.resetState {
        case .idle, .resetting:
            "The switch can belong to an older copy of HoverDock. Reset removes it so you can switch this copy on."
        case .done:
            "Reset. Switch HoverDock on in the list that macOS opened."
        case .failed:
            "Couldn't reset it. In System Settings, select HoverDock, press the minus button, then allow HoverDock again."
        }
    }

    @ViewBuilder private var dockStatus: some View {
        switch model.dockStatus {
        case .ready:
            StatusLabel(ok: true, text: "HoverDock can read the Dock.")
        case .needsAccessibility:
            StatusLabel(ok: false, text: "Waiting for Accessibility.")
        case .starting:
            StatusLabel(ok: false, text: "Starting.")
        case .dockNotRunning:
            StatusLabel(ok: false, text: "The Dock isn't running.")
        case let .unexpected(problem):
            VStack(alignment: .leading, spacing: 2) {
                StatusLabel(ok: false, text: problem.explanation)
                Text("Previews stay off rather than guess. Report a Problem in the Help menu tells us your macOS version.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func issueText(_ issue: SettingsStore.LoadIssue) -> String {
        switch issue {
        case let .damaged(name): "Your settings file couldn't be read. It was kept as \(name) and HoverDock started with its standard settings."
        case .newerFormat: "Your settings were saved by a newer HoverDock. This version reads them but won't change them."
        }
    }
}

private struct PermissionStatus: View {
    let granted: Bool

    var body: some View {
        StatusLabel(ok: granted, text: granted ? "Allowed" : "Not allowed")
    }
}

/// A status line with a green or orange mark.
struct StatusLabel: View {
    let ok: Bool
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? .green : .orange)
        }
    }
}

// MARK: - Picking apps to exclude

@MainActor
enum ExclusionPicker {
    static func present(model: AppModel, undoManager: UndoManager? = nil) {
        let panel = NSOpenPanel()
        panel.title = "Exclude Apps"
        panel.prompt = "Exclude"
        panel.message = "HoverDock won't show previews for the apps you choose."
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        let undo = undoManager ?? SettingsWindowController.shared.window?.undoManager
        let handler: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK else { return }
            let apps = panel.urls.compactMap(AppModel.excludedApp(at:))
            model.exclude(apps, undoManager: undo)
        }
        if let window = SettingsWindowController.shared.window, window.isVisible {
            panel.beginSheetModal(for: window, completionHandler: handler)
        } else {
            handler(panel.runModal())
        }
    }
}
