import AppKit
import HoverDockCore
import MaclovingKit
import MaclovingOnboarding
import SwiftUI

@main
struct HoverDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var macloving = MaclovingService.shared
    @State private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra(isInserted: Binding(
            get: { model.settings.showMenuBarIcon },
            // MenuBarExtra writes this back on every update; an @Observable property notifies even when
            // set to the same value, so only real changes are written (otherwise the app redraws forever).
            set: { if model.settings.showMenuBarIcon != $0 { model.settings.showMenuBarIcon = $0 } }
        )) {
            MenuBarMenu(model: model, macloving: macloving)
        } label: {
            Image(nsImage: MenuBarIcon.image(paused: !model.isWorking))
        }
        .menuBarExtraStyle(.menu)
        .commands {
            MaclovingCommands(macloving: macloving)
            AppCommands(model: model)
        }
    }
}

/// The menu under HoverDock's menu bar icon.
struct MenuBarMenu: View {
    @Bindable var model: AppModel
    @ObservedObject var macloving: Macloving

    var body: some View {
        Text(model.statusLine)
        if model.dockStatus == .needsAccessibility {
            Button("Allow Accessibility…") { model.permissions.requestAccessibility() }
            Button("Accessibility Is On but Not Working…") {
                model.section = .permissions
                SettingsWindowController.shared.show()
            }
        }
        if case let .unexpected(problem) = model.dockStatus {
            Text(problem.explanation)
        }
        Toggle("Pause Previews", isOn: Binding(get: { !model.settings.isEnabled }, set: { if model.settings.isEnabled == $0 { model.settings.isEnabled = !$0 } }))
        Divider()
        Button("Settings…") { SettingsWindowController.shared.show() }
            .keyboardShortcut(",")
        Button(MaclovingOnboarding.welcomeTitle) { Onboarding.show() }
        Divider()
        Button("About HoverDock") { MaclovingAbout.show() }
        Button("Check for Updates…") { macloving.updates.checkForUpdates() }
            .disabled(!AppIdentity.hasUpdateKey)
        Divider()
        Button("Quit HoverDock") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

/// The menu bar icon: an SF Symbol, drawn as a template so it follows the menu bar's appearance.
enum MenuBarIcon {
    @MainActor static func image(paused: Bool) -> NSImage {
        let name = paused ? "pause.rectangle" : "dock.rectangle"
        let description = paused ? "HoverDock, paused" : "HoverDock"
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description)?.withSymbolConfiguration(config)
            ?? NSImage(size: NSSize(width: 16, height: 16))
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }
}

/// HoverDock's commands in the menu bar (shown while its Settings window is in front).
struct AppCommands: Commands {
    @Bindable var model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { SettingsWindowController.shared.show() }
                .keyboardShortcut(",")
        }
        CommandGroup(replacing: .newItem) {}
        CommandGroup(before: .toolbar) {
            ForEach(AppModel.Section.allCases) { section in
                Button(section.title) {
                    model.section = section
                    SettingsWindowController.shared.show()
                }
                .keyboardShortcut(KeyEquivalent(Character(String(section.number))), modifiers: .command)
            }
            Divider()
        }
        CommandMenu("Previews") {
            Toggle("Pause Previews", isOn: Binding(get: { !model.settings.isEnabled }, set: { if model.settings.isEnabled == $0 { model.settings.isEnabled = !$0 } }))
                .keyboardShortcut("p", modifiers: [.command, .option])
            Toggle("Show Thumbnails", isOn: $model.settings.thumbnailsEnabled)
                .keyboardShortcut("t", modifiers: [.command, .option])
            Toggle("Peek at Windows", isOn: $model.settings.peekEnabled)
            Divider()
            Button("Exclude an App…") {
                model.section = .exclusions
                SettingsWindowController.shared.show()
                ExclusionPicker.present(model: model)
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .help) {
            Button(MaclovingOnboarding.welcomeTitle) { Onboarding.show() }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            // Hosting unit tests: stay inert (no Dock watching, no onboarding window).
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
            #if DEBUG
            if DebugTools.handleLaunchArguments() { return }
            #endif
            let model = AppModel.shared
            model.start()
            let shown = Onboarding.showIfNeeded()
            if !shown && !model.settings.showMenuBarIcon {
                // Without a menu bar icon, opening HoverDock again is how people reach Settings.
                SettingsWindowController.shared.show()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { SettingsWindowController.shared.show() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.shared.controller.stop() }
    }
}
