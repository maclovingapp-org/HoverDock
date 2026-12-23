# Working on HoverDock

## Using it

- Rest the pointer on a running app's Dock icon for the delay (0.35 s by default). The strip appears
  beside the Dock: above it, or to its side when the Dock is on the left or right, always on screen.
- Move to the strip; it stays while the pointer is on the icon or the strip and hides 0.3 s after
  leaving both. Passing over other icons on the way doesn't switch it; resting on one does.
- Card: click to raise; hover for Minimize (or Restore) and Close; middle-click to close; rest to peek.
- Settings (menu bar icon › Settings…, ⌘,): delay, peek, Dock click behaviour, open at login, menu bar
  icon, text size; thumbnails, card size, minimized windows, other Spaces; excluded apps; permissions.
- Without the menu bar icon, open HoverDock again (Finder, Spotlight) to reach Settings.

## Permissions

Accessibility is required (reading the Dock, listing, raising, closing and minimizing windows). Screen
Recording is optional (thumbnails, the peek's picture, and titles of windows on other Spaces); without
it strips list titles. HoverDock asks for neither on its own: only when you press a button that says so.
Details and the full capability table: [docs/Permissions.md](Permissions.md).

## Architecture

```
Packages/HoverDockCore     Domain logic, no interface, no system calls (Swift Testing, 51 tests)
  Geometry.swift           Dock edge, displays, strip placement (kept on screen, past magnified icons)
  HoverMachine.swift       Show / switch / grace / dismiss timing as a pure state machine
  DockModel.swift          Dock items and the Dock structure check ("fail quiet")
  WindowModel.swift        Merging Accessibility and window-server lists into ordered cards
  StripLayout.swift        Card metrics and strip size (row, column, list, empty; scrolling)
  Settings.swift           Versioned settings and atomic storage
  Palette.swift, ExpiringCache.swift, NewWindowCommand.swift
HoverDock/Engine           Adapters around system APIs
  DockWatcher              AXObserver on the Dock's item list (selected-children changes; no polling)
  WindowInventory          An app's windows via Accessibility + CGWindowList, off the main actor
  WindowActions            Raise, close (respecting save prompts), minimize, restore, New Window
  ThumbnailService         ScreenCaptureKit captures only as a strip appears; short in-memory cache
  DockClickMonitor         Listen-only mouse monitor while the pointer is on the Dock
  Permissions, LoginItem
HoverDock/Strip            StripPanel (non-activating NSPanel), StripView, PeekWindow, PreviewController
HoverDock/Settings         The Settings window (AppKit window, SwiftUI content in HoverDock's look)
HoverDock/Onboarding       MaclovingOnboarding pages and style
HoverDock/Debug            Debug-only snapshot and journal tools (not in Release)
```

How a strip appears: the Dock selects the item under the pointer and posts
`AXSelectedChildrenChanged`; `DockWatcher` reads the item (title, app URL, frame). `PreviewController`
starts reading that app's windows at once (`WindowInventory`) and feeds `HoverMachine`. When the delay
ends it lays out the strip (`StripLayout`), places it (`StripPlacement`), shows the panel, and captures
thumbnails in parallel, filling cards as they arrive. Nothing runs while the pointer is away from the
Dock. Measured on this Mac (M5 Pro): the strip is on screen 41 ms after the delay (141 ms for the very
first strip after launch); idle CPU 0.0% (0.04 s over a minute); 83 MB memory in a Debug build.

## Data

- `~/Library/Application Support/HoverDock/settings.json`: settings (versioned; a damaged file is kept
  as `settings.damaged-<date>.json`; a newer format is read but not overwritten).
- Thumbnails stay in memory only. No network use except Sparkle's update feed.

## Build, test, run

```bash
script/build_and_run.sh            # Debug; --release for Release
script/test.sh                     # core package + app unit tests
```

Builds use `~/Library/Developer/Xcode/DerivedData/HoverDock-local` (never this SMB folder). `project.yml`
is the source of truth (`xcodegen generate`). `swift script/journeys.swift <app> <folder> [--dock-left]`
runs the acceptance journeys on the real Dock (it moves the pointer). Debug launch arguments are listed
in `HoverDock/Debug/DebugTools.swift`.

## Troubleshooting

- **No strips**: check the menu bar menu. "Needs Accessibility": allow HoverDock in System Settings ›
  Privacy & Security › Accessibility. "Previews off: the Dock isn't readable": this macOS version's Dock
  isn't in the form HoverDock expects; it stays off rather than guess (report it from Help).
- **Titles instead of thumbnails**: allow Screen Recording, or turn Thumbnails on in Settings › Previews.
- **An app shows no strip**: it may be excluded (Settings › Exclusions), or not running.
- **After updating or moving the app, permissions seem lost**: remove HoverDock from the Accessibility
  list and add it again.
