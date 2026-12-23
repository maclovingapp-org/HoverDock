/// One item of an app's menu bar, as read through Accessibility.
public struct MenuItemSnapshot: Sendable, Equatable, Codable {
    /// Titles of the menus above it, starting with the top-level menu ("File").
    public var path: [String]
    public var title: String
    /// `AXMenuItemCmdChar`, e.g. "N".
    public var commandKey: String?
    /// `AXMenuItemCmdModifiers`: 0 is Command alone; 1 adds Shift, 2 Option, 4 Control, 8 no Command.
    public var modifiers: Int
    public var isEnabled: Bool
    /// Position among the menu bar's top-level menus (0 is the app menu, 1 is usually File).
    public var topLevelIndex: Int

    public init(path: [String], title: String, commandKey: String?, modifiers: Int, isEnabled: Bool, topLevelIndex: Int) {
        self.path = path
        self.title = title
        self.commandKey = commandKey
        self.modifiers = modifiers
        self.isEnabled = isEnabled
        self.topLevelIndex = topLevelIndex
    }
}

/// Finds the command an app offers for a new window: the enabled Command-N item in its second menu
/// (File in nearly every app), preferring one whose title mentions a window. Works in any language for
/// the shortcut; the title is shown as the app spells it.
public enum NewWindowCommand {
    public static func find(in items: [MenuItemSnapshot]) -> MenuItemSnapshot? {
        let commandN = items.filter {
            $0.isEnabled && $0.modifiers == 0 && $0.commandKey?.uppercased() == "N" && $0.topLevelIndex == 1
        }
        return commandN.first { $0.title.localizedCaseInsensitiveContains("window") } ?? commandN.first
    }
}
