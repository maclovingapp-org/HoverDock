# HoverDock interface: native macOS

Owner decision, 2026-11-21: HoverDock uses the native macOS interface. The earlier custom look ("museum
labels": bundled Figtree, a warm paper palette, hand-drawn glyphs and custom controls) is gone.

- **Type and symbols:** the system font and SF Symbols everywhere. The strip scales its text by the
  person's Text size setting (1, 1.15 or 1.3) through `stripFont`, on top of the system font.
- **Colour:** system colours only (`.primary`, `.secondary`, fills, `.separator`) and the person's accent
  colour for hover outlines, the current-window dot and the peek outline. No palette of our own.
- **Strip** (`HoverDock/Strip/StripView.swift`): a panel of `.regularMaterial` with an 18 pt continuous
  corner, a 0.5 pt separator outline and a soft shadow. Cards keep the geometry from `StripMetrics`
  (HoverDockCore): 6 pt thumbnail corners inside a 10 pt card, an accent outline on hover, Minimize and
  Close as small native Liquid Glass circles (`glassEffect(.regular.interactive())` in one
  `GlassEffectContainer`, materializing in as the card is hovered). Titles-only rows use `macwindow` / `minus.rectangle`. The
  panel itself stays material: Liquid Glass on the whole panel turned its text dark over a plain backdrop,
  and the system material follows Reduce Transparency and Increase Contrast on its own. Offscreen snapshots
  draw no glass, so the buttons' glass is checked only in the running app.
- **Peek** (`PeekWindow.swift`): the live picture with a 2 pt accent outline, or, without Screen
  Recording, a dashed accent outline and the title on a material capsule.
- **Settings** (`HoverDock/Settings`): the Macloving Settings structure. A standard window with a unified
  toolbar and real traffic lights; a persistent sidebar of four categories (Behaviour, Previews,
  Exclusions, Permissions) at the compact Macloving scale (`SettingsSidebarRow`: 13 pt labels, 14 pt symbols
  in an 18 pt column, native 28 pt rows and selection) with working search (`AppModel.Section.matches`,
  Command-F focuses it), no sidebar toggle; the window title names the selected page, leading-aligned; a
  grouped `Form` with native toggles, sliders, pop-up and segmented pickers, whose rows stop growing past
  640 pt (`SettingsPage.readableWidth`) so labels stay near their controls on a wide window.
- **Menu bar:** an SF Symbol template icon (`dock.rectangle`, `pause.rectangle` while paused) and a native
  menu.
- **Onboarding:** the MaclovingOnboarding template's native style (`OnboardingStyle.native`); HoverDock
  supplies only its pages and the Accessibility request (it asks macOS to add this exact copy).

## Motion

Every authored animation is named once in `StripMotion` (`StripView.swift`):

- **Strip and peek appearing:** AppKit panel fade (plus a 6 pt travel away from the Dock for the strip),
  0.2 s ease-out that settles without a tail. Leaving: 0.12 s ease-in. Reduce Motion: a 0.08 s fade, no
  travel.
- **Interrupted fades:** coming back to a strip or peek that is still fading out continues from its
  current opacity instead of flashing to nothing; a peek moving from card to card swaps in place. Moving
  between Dock items moves the strip at once: its size and content change, and animating the frame would
  show the new content clipped mid-way.
- **Hover and closing highlights:** `.smooth(duration: 0.18)` (critically damped, no bounce: hover has no
  momentum), so sweeping across cards retargets instead of restarting. Reduce Motion: 0.1 s ease-out.
- **Glass buttons:** materialize with the hover change (`glassEffectTransition(.materialize)`, never an
  opacity fade); `.identity` with Reduce Motion. `.interactive()` gives the system's press response.

Snapshots without taking focus: `-HDSnapshots`, `-HDOnboardingSnapshots`, `-HDListingSnapshots <folder>`.
Offscreen captures don't draw the Settings sidebar's list or any blur; the app test "The Settings sidebar
lists every category" checks the sidebar instead.
