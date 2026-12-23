<p align="center">
  <a href="https://macloving.app/apps/hoverdock"><img src="docs/icon.png" width="128" height="128" alt="HoverDock app icon"></a>
</p>

<h1 align="center">HoverDock for Mac</h1>

<p align="center"><strong>See an app's windows before you click: rest the pointer on its Dock icon and a strip of previews appears.</strong></p>

<p align="center">
  <img alt="macOS: 26+" src="https://img.shields.io/badge/macOS-26%2B-1f6feb">
  <img alt="Mac: Apple silicon" src="https://img.shields.io/badge/Mac-Apple%20silicon-444">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/License-GPL--3.0-2ea043">
  <img alt="Price: Free" src="https://img.shields.io/badge/Price-Free-8957e5">
</p>

<p align="center">
  <a href="https://macloving.app/download/hoverdock"><strong>Download</strong></a> ·
  <a href="https://macloving.app/apps/hoverdock">Website</a> ·
  <a href="#features">Features</a> ·
  <a href="#questions">Questions</a> ·
  <a href="https://macloving.app/support">Support</a>
</p>

Window previews for the Dock. Rest on an icon to see each window, then click a card to bring that window forward.

<!-- screenshot: docs/screenshot-light.png and docs/screenshot-dark.png go here once they exist -->

## What it does

HoverDock shows an app's windows when the pointer rests on its Dock icon. A strip of cards appears beside the Dock, one card per window, each with a thumbnail and the window's title. Click a card to bring that window forward, or rest on it to peek at the window full size where it is.

Cards also let you close or minimize a window, and a middle click closes it. Minimized windows and windows on other Spaces or displays are listed too, so you can reach any of them from one place. HoverDock runs in the background with a menu bar icon, and only does work while the pointer is on the Dock.

Use it to:

- Pick the right window the first time instead of cycling through them
- Find a minimized window or one on another Space without hunting for it
- Close or minimize windows straight from the Dock

## Features

- **Previews beside the Dock:** Rest the pointer on a running app's Dock icon and its windows appear in a strip: a thumbnail, the title and, when the window is elsewhere, where it is.
- **Click to bring a window forward:** Click a card to raise that window. Rest on a card to peek at the window full size, in place, before you choose.
- **Close and minimize from the card:** Close and Minimize buttons appear on the card under the pointer. A middle click on any card closes that window.
- **Every window in one place:** Minimized windows are listed after open ones and restore with a click. Windows on other Spaces and other displays are listed too.
- **Works with your Dock:** The strip follows the Dock on the bottom, left or right, and works with auto-hide and magnification. It always stays on screen.
- **Apps with no windows:** When an app has no open windows, its card offers the app's own New Window command.
- **Titles without Screen Recording:** Thumbnails are optional. Without Screen Recording, strips list window titles instead.
- **Settings that matter:** Change the delay before a strip appears, card size, text size and peek. Exclude apps you want left alone, and choose what clicking the app in front does: nothing new, hide it, or minimize its windows.

## Install

1. [Download HoverDock](https://macloving.app/download/hoverdock) from macloving.app.
2. Open the disk image and drag HoverDock to Applications.
3. Open it. HoverDock checks macloving.app for updates and installs them when you agree.

The download is signed and notarized by Apple. It's free, with no Macloving account.

## Requirements

- macOS 26 or later
- A Mac with Apple silicon
- Needs Accessibility permission to work.
- Screen Recording permission is optional and only adds thumbnails.

### Permissions

| Permission | Why |
| --- | --- |
| Accessibility | Required. HoverDock uses it to see which Dock icon the pointer is on and to list, raise, close and minimize windows. It asks only when you press the button in onboarding, Settings or the menu bar menu. |
| Screen Recording | Optional. Lets cards show a thumbnail of each window and the titles of windows on other Spaces. It asks only when you press the button for it; without it, strips list window titles. |

## Privacy

- **Network:** HoverDock connects only to macloving.app to check for updates.
- **Your data:** Thumbnails are kept in memory for a short time and are never saved or sent anywhere. Settings are stored in a small file on your Mac. Logs contain no window titles, document names or paths.

Read the full [privacy policy](https://macloving.app/privacy).

## Questions

### Why does HoverDock need Accessibility?

It reads the Dock to know which icon the pointer is on, and it lists and moves windows for you. Without Accessibility it can't show strips.

### Do I have to allow Screen Recording?

No. Screen Recording only adds thumbnails and the titles of windows on other Spaces. Without it, strips list window titles.

### Does HoverDock change how the Dock works?

No. Dock clicks, drags and menus work as usual. The one exception is an optional setting that makes clicking the app you are using hide it or minimize its windows, and it is off unless you turn it on.

### Where are the settings if I hide the menu bar icon?

Open HoverDock again from the Finder or Spotlight and its Settings window appears.

## Build from source

You need Xcode 27 or later.

```bash
git clone https://github.com/maclovingapp-org/HoverDock.git
cd HoverDock
open HoverDock.xcodeproj
```

Pick the **HoverDock** scheme, choose your own team under Signing & Capabilities, and press Run.

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains how the code is laid out and tested.

## Help and contributing

- Found a bug or have an idea? [Open an issue](https://github.com/maclovingapp-org/HoverDock/issues).
- Want to send a change? Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- Found a security problem? Please report it privately. [SECURITY.md](SECURITY.md) explains how.

## More free Mac apps from Macloving

- [BrowserPick](https://github.com/maclovingapp-org/BrowserPick): The right browser for every link.
- [Clonewell](https://github.com/maclovingapp-org/Clonewell): Keeps a complete, verified copy of your Mac on another disk, up to date on a schedule and simple to restore.
- [Crossmount](https://github.com/maclovingapp-org/Crossmount): Read and write Windows and Linux disks on your Mac, right in Finder.
- [Edgehop](https://github.com/maclovingapp-org/Edgehop): Use one keyboard and mouse for your Mac and the PC beside it, moving the pointer across the shared screen edge.

See [all apps](https://macloving.app/apps).

## License

HoverDock is released under the [GPL-3.0 license](LICENSE). Third-party parts keep their own licenses.

The Macloving and HoverDock names, logos and icons are not covered by that license. Please use your own if you publish a changed version.

© 2026 Macloving, a Space Cherries LLC product.
