import Foundation

/// What clicking the icon of the app that is already in front does. Off keeps the Dock's own behaviour.
public enum DockClickAction: String, Codable, Sendable, CaseIterable {
    case off
    case hideApp
    case minimizeWindows
}

/// How big the preview cards are.
public enum CardSize: String, Codable, Sendable, CaseIterable {
    case small, medium, large
}

/// Text size in HoverDock's own windows and strips (macOS has no system-wide setting for custom fonts).
public enum TextSize: String, Codable, Sendable, CaseIterable {
    case standard, large, larger

    public var scale: Double {
        switch self {
        case .standard: 1
        case .large: 1.15
        case .larger: 1.3
        }
    }
}

/// An app HoverDock leaves alone.
public struct ExcludedApp: Codable, Sendable, Hashable, Identifiable {
    public var bundleID: String
    public var name: String
    public var id: String { bundleID }

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// Everything a person can set. Stored as a small versioned JSON file (see `SettingsStore`).
public struct HoverDockSettings: Codable, Sendable, Equatable {
    /// The file format this build writes. A newer file is read but never overwritten.
    public static let currentVersion = 1
    public static let hoverDelayRange: ClosedRange<Double> = 0.1...1.5
    public static let peekDelayRange: ClosedRange<Double> = 0.2...2.0

    public var version: Int = currentVersion
    /// Previews on or paused.
    public var isEnabled: Bool = true
    /// Seconds the pointer rests on an icon before its strip shows.
    public var hoverDelay: Double = 0.35
    /// Show a window full size where it is while the pointer rests on its card.
    public var peekEnabled: Bool = true
    public var peekDelay: Double = 0.6
    public var showMinimized: Bool = true
    public var showOtherSpaces: Bool = true
    /// Thumbnails when Screen Recording is allowed; titles only when off or not allowed.
    public var thumbnailsEnabled: Bool = true
    public var cardSize: CardSize = .medium
    public var dockClickAction: DockClickAction = .off
    public var showMenuBarIcon: Bool = true
    public var textSize: TextSize = .standard
    public var excludedApps: [ExcludedApp] = []

    public init() {}

    public func isExcluded(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return excludedApps.contains { $0.bundleID == bundleID }
    }

    /// Brings values from an older or hand-edited file into range.
    public func sanitized() -> HoverDockSettings {
        var copy = self
        copy.hoverDelay = min(max(hoverDelay, Self.hoverDelayRange.lowerBound), Self.hoverDelayRange.upperBound)
        copy.peekDelay = min(max(peekDelay, Self.peekDelayRange.lowerBound), Self.peekDelayRange.upperBound)
        var seen = Set<String>()
        copy.excludedApps = excludedApps.filter { seen.insert($0.bundleID).inserted }
        return copy
    }

    // Decoding tolerates missing keys so older files keep their other values.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = HoverDockSettings()
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? defaults.isEnabled
        hoverDelay = try c.decodeIfPresent(Double.self, forKey: .hoverDelay) ?? defaults.hoverDelay
        peekEnabled = try c.decodeIfPresent(Bool.self, forKey: .peekEnabled) ?? defaults.peekEnabled
        peekDelay = try c.decodeIfPresent(Double.self, forKey: .peekDelay) ?? defaults.peekDelay
        showMinimized = try c.decodeIfPresent(Bool.self, forKey: .showMinimized) ?? defaults.showMinimized
        showOtherSpaces = try c.decodeIfPresent(Bool.self, forKey: .showOtherSpaces) ?? defaults.showOtherSpaces
        thumbnailsEnabled = try c.decodeIfPresent(Bool.self, forKey: .thumbnailsEnabled) ?? defaults.thumbnailsEnabled
        cardSize = try c.decodeIfPresent(CardSize.self, forKey: .cardSize) ?? defaults.cardSize
        dockClickAction = try c.decodeIfPresent(DockClickAction.self, forKey: .dockClickAction) ?? defaults.dockClickAction
        showMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? defaults.showMenuBarIcon
        textSize = try c.decodeIfPresent(TextSize.self, forKey: .textSize) ?? defaults.textSize
        excludedApps = try c.decodeIfPresent([ExcludedApp].self, forKey: .excludedApps) ?? defaults.excludedApps
    }
}

/// Reads and writes `settings.json` atomically. A damaged file is moved aside (never deleted) and
/// reported; a file from a newer HoverDock is read as far as possible but never overwritten.
public final class SettingsStore: @unchecked Sendable {
    public enum LoadIssue: Equatable, Sendable {
        /// The file couldn't be read; it was moved to `movedTo` and defaults are in use.
        case damaged(movedTo: String)
        /// The file was written by a newer HoverDock (format `version`); changes won't be saved.
        case newerFormat(version: Int)
    }

    public let fileURL: URL
    public private(set) var issue: LoadIssue?
    private let lock = NSLock()

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// `~/Library/Application Support/HoverDock/settings.json`.
    public static func defaultURL(appName: String = "HoverDock") -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(appName, isDirectory: true).appendingPathComponent("settings.json")
    }

    public var isReadOnly: Bool {
        if case .newerFormat = issue { return true }
        return false
    }

    public func load() -> HoverDockSettings {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: fileURL) else { return HoverDockSettings() }
        do {
            let settings = try JSONDecoder().decode(HoverDockSettings.self, from: data)
            if settings.version > HoverDockSettings.currentVersion {
                issue = .newerFormat(version: settings.version)
            }
            return settings.sanitized()
        } catch {
            let aside = fileURL.deletingLastPathComponent()
                .appendingPathComponent("settings.damaged-\(Self.stamp()).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            issue = .damaged(movedTo: aside.lastPathComponent)
            return HoverDockSettings()
        }
    }

    /// Writes atomically (a temporary file renamed over the old one), so a crash never leaves half a file.
    @discardableResult
    public func save(_ settings: HoverDockSettings) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !isReadOnly else { return false }
        var copy = settings
        copy.version = HoverDockSettings.currentVersion
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(copy).write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private static func stamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }
}
