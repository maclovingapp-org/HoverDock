# HoverDock permissions

HoverDock is not sandboxed (it reads other apps' windows through Accessibility, which the App Sandbox
doesn't allow) and runs with the Hardened Runtime and **no entitlements or runtime exceptions**
(`HoverDock/Resources/HoverDock.entitlements` is empty). Its two privacy permissions are granted by the
person in System Settings › Privacy & Security; neither needs an entitlement or an Info.plist string.

| Capability | Mechanism | Needed for | When HoverDock asks | Without it |
|---|---|---|---|---|
| Read the Dock (which icon the pointer rests on) | Accessibility (TCC) | Everything | Onboarding page 2, Settings › Permissions, the menu bar menu: a button that opens the pane. Never on its own. | No strips; the menu and Settings say "Needs Accessibility" |
| List an app's windows, raise, close, minimize, restore, New Window | Accessibility (TCC) | Cards and their buttons | (same grant) | (same) |
| Window thumbnails, the peek's live picture | Screen Recording (TCC), ScreenCaptureKit | Thumbnails | Onboarding page 3 or Settings › Previews/Permissions, only when the person presses the button. HoverDock never calls ScreenCaptureKit without it, so macOS never prompts on its own. | Titles-only strips; the peek outlines the window instead |
| Titles of windows on other Spaces | Screen Recording (the window server only gives titles with it) | "On another Space" cards | (same grant) | Only this Space's and minimised windows are listed |
| Notice clicks on the Dock (to step aside, and the optional click behaviour) | `NSEvent` global monitor for mouse clicks, listen-only | Dismissing on a Dock click; "Clicking the app in front" | None needed (mouse monitors need no permission) | n/a |
| Read the Dock's own settings (auto-hide, magnification) | `UserDefaults(suiteName: "com.apple.dock")`, read-only | Placing strips past magnified icons | None needed | n/a |
| Open at login | `SMAppService.mainApp` | Optional, off by default | Settings › Behaviour switch | n/a |
| Updates | Sparkle via MaclovingKit, HTTPS to macloving.app | Check for Updates | n/a | n/a |

Not used: Input Monitoring (HoverDock never reads the keyboard), Full Disk Access, Automation/Apple
Events, Camera, Microphone, Location, notifications, network other than Sparkle's update feed, private
APIs, helpers.

## Privacy

- Thumbnails live in memory only: fresh for 2.5 seconds, and up to 30 minutes for minimised windows
  (which can't be captured once minimised), at most 40, never written to disk or sent anywhere.
- Logs (unified logging, subsystem `com.macloving.hoverdock`) contain no window titles, document names,
  paths or keystrokes: only counts, timings and Dock status.
- Settings are a small JSON file in `~/Library/Application Support/HoverDock/settings.json` (excluded
  apps are stored by bundle ID and name).

## Development builds

The Debug build is signed with the Apple Development identity of your team, so a grant survives
rebuilds. Started from a terminal, HoverDock runs with the terminal's permissions; started from the
Finder, it needs its own (OWNER-TODO.md).
