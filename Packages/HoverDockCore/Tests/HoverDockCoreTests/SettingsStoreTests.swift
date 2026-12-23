import Foundation
import Testing
@testable import HoverDockCore

@Suite("Settings storage")
struct SettingsStoreTests {
    func temporaryFile() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("HoverDockTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("settings.json")
    }

    @Test("A missing file gives the defaults: previews on, click behaviour off, nothing excluded")
    func defaults() throws {
        let s = SettingsStore(fileURL: try temporaryFile()).load()
        #expect(s.isEnabled)
        #expect(s.dockClickAction == .off)
        #expect(s.excludedApps.isEmpty)
        #expect(HoverDockSettings.hoverDelayRange.contains(s.hoverDelay))
    }

    @Test("Settings survive a round trip")
    func roundTrip() throws {
        let url = try temporaryFile()
        var s = HoverDockSettings()
        s.hoverDelay = 0.8
        s.cardSize = .large
        s.dockClickAction = .minimizeWindows
        s.excludedApps = [ExcludedApp(bundleID: "com.apple.Terminal", name: "Terminal")]
        #expect(SettingsStore(fileURL: url).save(s))
        #expect(SettingsStore(fileURL: url).load() == s)
    }

    @Test("A damaged file is moved aside, reported, and defaults are used")
    func damaged() throws {
        let url = try temporaryFile()
        try Data("{ not json".utf8).write(to: url)
        let store = SettingsStore(fileURL: url)
        #expect(store.load() == HoverDockSettings())
        guard case let .damaged(name) = store.issue else { Issue.record("not reported"); return }
        let aside = url.deletingLastPathComponent().appendingPathComponent(name)
        #expect(try String(contentsOf: aside, encoding: .utf8) == "{ not json")
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("A file from a newer HoverDock is read but never overwritten")
    func newerFormat() throws {
        let url = try temporaryFile()
        let json = #"{"version": 9, "hoverDelay": 1.0, "futureThing": true}"#
        try Data(json.utf8).write(to: url)
        let store = SettingsStore(fileURL: url)
        let s = store.load()
        #expect(s.hoverDelay == 1.0)
        #expect(store.issue == .newerFormat(version: 9))
        #expect(!store.save(s))
        #expect(try String(contentsOf: url, encoding: .utf8) == json)
    }

    @Test("Older files keep their values; out-of-range values are brought into range")
    func olderAndSanitized() throws {
        let url = try temporaryFile()
        let json = #"{"version": 1, "hoverDelay": 9, "excludedApps": [{"bundleID": "a", "name": "A"}, {"bundleID": "a", "name": "A again"}]}"#
        try Data(json.utf8).write(to: url)
        let s = SettingsStore(fileURL: url).load()
        #expect(s.hoverDelay == HoverDockSettings.hoverDelayRange.upperBound)
        #expect(s.excludedApps.count == 1)
        #expect(s.peekEnabled == HoverDockSettings().peekEnabled)
        #expect(s.isExcluded(bundleID: "a"))
        #expect(!s.isExcluded(bundleID: nil))
    }
}
