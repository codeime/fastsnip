<div align="center">

<img src="../pics/macos/icon.png" width="96" alt="Fastsnip icon">

# Fastsnip for macOS

**Fastsnip (formerly sniplite for Mac): capture, draw, pin and read text, in about 2 MB**

[English](README.md) • [简体中文](README.zh-CN.md)

<img src="../pics/macos/edit.png" alt="Select an area and draw circles, arrows, text and numbers right on it" width="66%">
<br>
<img src="../pics/macos/select.png" alt="The window under the mouse is found for you; the magnifier shows pixels and colors" width="32.5%"> <img src="../pics/macos/pin.png" alt="Pin a capture or text above every window" width="32.5%">
<br>
<img src="../pics/macos/ocr.png" alt="Read the text of a selection; a table keeps its columns" width="66%">

</div>

A native port of sniplite to macOS, written in Swift and AppKit, with the features and shortcuts of the Windows version. It uses nothing but the system: ScreenCaptureKit to capture (window shadows and edges included, as on screen; before macOS 15.2, the window list), the Accessibility API to find windows and their parts, Vision to read text. The app is about 2 MB (its icon included), runs natively on Apple Silicon and Intel, and needs macOS 14 Sonoma or later.

The Windows version (`../src`) is unchanged; this folder is a separate program.

## Features

- **Capture**: press F1; the window or the part of a window under the mouse (a button, a field, a list, a pane) is found for you, and the wheel steps out to bigger parts, the window and the screen. Drag to select any area; a magnifier shows the pixels and their color.
- **Draw**: rectangle, ellipse, line, arrow, pen, marker, text and numbers, in eight colors with an opacity slider (or ⌥ + wheel); a size slider, or the wheel (two fingers up / down on a trackpad). Each tool keeps its own size and opacity. Undo and redo.
- **Hide**: a dragged box (the default) or a brush, covered with mosaic or with a solid color (the mosaic swatch, or any color); mosaic squares are sized so text under them cannot be read.
- **Edit afterwards**: click anything drawn to select it (with a tool, drawings of that tool; others are drawn over): drag it from anywhere in its dashed box to move it, drag the ends of a line or arrow, or the corners of anything else to resize it, the arrow keys nudge it, scroll to change its width or size, click a color to recolor it, Delete removes it, double-click a text to edit it. While typing, drag the box's edge to move it and its corners to scale it. With the mouse away, their marks fade; they stay selected, so the toolbar, Delete and the arrow keys still act on them. All of it undoes with ⌘Z.
- **Smooth**: the highlight glides from one window or element to the next.
- **Copy, save, pin**: Enter copies, ⌘S saves (PNG or JPEG), ⌘T pins the capture above other windows. Pins move, zoom with the wheel, change opacity with ⌥ + wheel, copy, save and read their text, and can be drawn on again (Edit, ⌘E: the capture tools open on the pin, the copy button (or Enter) puts the result back).
- **Long screenshots**: select an area, click the long-screenshot button (or ⌘L), or start from the menu bar or a shortcut of your own (Settings › Shortcuts; none by default) and select the area; then scroll the page under it, up or down, with the wheel or the trackpad; the picture grows as you scroll. A header or a footer that stays (a sticky title bar, a toolbar, a floating button) appears once. A strip beside the area shows the picture so far, with the part on screen marked; the frame turns orange when the page moved too fast (scroll back a little) and the bar says so. Enter or the copy button finishes; the bar also saves, pins or reads the text. Esc asks once before throwing a long picture away. It is stitched as frames arrive, about 1 ms each, in memory reserved as it is used; up to 32,000 pixels tall. The toolbar button can be hidden in Settings › Capture.
- **Text recognition** (optional, off by default): read the text of a capture; tables keep their columns (tab-separated, or Markdown). It runs on this Mac with Apple's Vision, in a short-lived helper process, so its models do not stay in memory.
- **Light**: about 15–25 MB of memory while idle.
- **Looks**: light, dark or as macOS is; how much shows through the toolbar can be set, with a preview. Notices (copied, saved, text recognition) all show at one place you choose, and each kind can be turned off (Settings › Notices).
- **Languages**: English, 简体中文, 繁體中文, following the system unless one is picked in Settings.

This repository maintains only the macOS version. For Windows, download sniplite from the original repository: [MrTangLuyao/sniplite](https://github.com/MrTangLuyao/sniplite/releases/latest).

## Install

Download `Fastsnip_<version>_mac.dmg` from [Releases](https://github.com/codeime/fastsnip/releases/latest), open it and drag `Fastsnip.app` to Applications (or download the `.zip`, unzip it and move `Fastsnip.app` there). Or build it (below), then copy `build/Fastsnip.app` to `/Applications` and open it. The icon (four corner marks with a bolt) appears in the menu bar; there is no Dock icon.

Fastsnip is not signed with an Apple Developer ID or notarized, so macOS blocks a downloaded copy ("cannot be opened" / "is damaged"). After copying it to `/Applications`, remove the quarantine flag once:

```bash
xattr -dr com.apple.quarantine "/Applications/Fastsnip.app"
```

### Permissions

On first start the **Permissions** page lists what Fastsnip needs:

| Permission | Why |
| --- | --- |
| **Screen Recording** | to capture the screen |
| **Accessibility** ("Device Control and Data Access" on macOS 27.0–27.2, "System & App Protection Override" from 27.3) | the F1–F12 shortcuts, and finding the parts of windows |

Click **Allow…** on each: System Settings opens at the right page with Fastsnip in a panel beside it; drag Fastsnip into the list and turn it on. From macOS 27.3 the Accessibility list takes no dragged app: clicking **Allow…** first shows macOS's own prompt, which puts Fastsnip in the list; find it there (or add it with +), turn it on and confirm the system's prompt. System Settings then closes and the page comes back for the next one. The page stays until everything is allowed; Fastsnip restarts once after Screen Recording, which macOS needs. The page is also in the menu (Permissions…) and in Settings.

macOS's own Accessibility prompt (`AXIsProcessTrustedWithOptions` with `kAXTrustedCheckOptionPrompt`) is shown in one case only: the user clicks **Allow…** for Accessibility on macOS 27.3 or later. Never at start-up, after an install or update, from the menu bar, or when Fastsnip finds the permission taken back. Old entries are reset (`tccutil reset`) on that click too, never at start-up.

## Shortcuts

The same as on Windows, with ⌘ in place of Ctrl. They can be changed in Settings.

<p align="center"><img src="../pics/macos/settings.png" alt="Settings: shortcuts, general and capture pages" width="66%"></p>

| Key | What it does |
| --- | --- |
| **F1** | Capture |
| **⇧F1** | Quick capture: the screen under the mouse straight to a file (folder in Settings, the Desktop by default); click the notice to show it in Finder |
| **F3** | Pin the copied image or text to the screen |
| **⇧F3** | Hide / show all pins |
| **F4** | Capture and read the text (when text recognition is on) |
| **⇧F4** | Capture and copy the text (when text recognition is on) |
| **Enter** / double-click | Copy the capture |
| **⌘S** | Save the capture |
| **⌘T** / middle click | Pin the capture |
| **⌘L** | Long screenshot of the selection (then scroll; Enter finishes, Esc cancels) |
| **⌘O** / **⇧⌘C** | Read / copy the text of the selection |
| **⌘Z** / **⇧⌘Z** | Undo / redo |
| **Esc** | One step back: end typing, let go of the selected drawing, put the tool down; then cancel the capture |
| **Delete** | Remove the selected drawing |
| **Right click** | The same steps back as Esc; then back to choosing an area (editing a pin: closes the editor); once more to cancel |
| **Arrow keys**, **W A S D** | Move the cursor, the selected drawing or the capture area by one pixel; with Shift, by ten |
| **C** (while choosing) | Copy the color under the cursor |
| **Wheel** / two fingers | Choosing: a bigger or smaller part; with a tool: its size; on a pin: zoom |
| **⌥ + wheel** | With a tool: its opacity; on a pin: the pin's opacity |
| **Double-click** / **Esc** | Close a pin |
| **⌘E** (on a pin) | Edit the pin with the capture tools |

The F1–F12 shortcuts use the Accessibility permission: Fastsnip takes the keys bound to its shortcuts, so on a Mac keyboard F1 captures instead of dimming the screen.

## Build

Needs only the Xcode Command Line Tools (`xcode-select --install`); Xcode itself is not required.

```bash
cd macos
./build.sh          # -> build/Fastsnip.app (Apple Silicon + Intel)
./build.sh --zip    # also build/Fastsnip_<version>_mac.zip
dmg/make-dmg.sh build/Fastsnip.app build/Fastsnip.dmg   # the disk image (Finder arranges its window)
./test.sh           # unit tests (Swift Testing)
```

**Icon.** `Resources/AppIcon.icns` is made from `Resources/AppIcon.png` by `./make-icon.sh` (needs Python with Pillow): large sizes are stored once each, as compressed PNGs, and 16 and 32 px at 1x as ARGB (some macOS versions draw PNG there as noise), which keeps it about half the size of what `iconutil` writes. Run it again after changing the icon.

**Signing.** By default the app is signed ad hoc. macOS then sees every build as a new app: its permissions must be granted again after each rebuild (Fastsnip removes the stale entries itself, so the list never shows one that no longer applies). To keep them across rebuilds, sign with a fixed identity:

- `./make-cert.sh` once creates a local signing certificate, "sniplite Local Signing", in your login keychain; `build.sh` uses it from then on. It is good only for signing on that Mac and can be deleted in Keychain Access.
- Or `SIGN_ID="Developer ID Application: …" ./build.sh` with your own Apple certificate (needed to share the app without warnings, together with notarization).

Diagnostics go to `~/Library/Logs/Fastsnip.log` (hotkeys, permissions, recognition time).

## Not yet

The command line of the Windows version; a selection across two displays (each display is captured on its own).

## Code

| File | What it holds |
| --- | --- |
| `App.swift`, `main.swift` | the menu bar icon and menu, start-up |
| `HotKeys.swift` | global shortcuts (Carbon `RegisterEventHotKey`) |
| `TopRowKeys.swift` | the F1–F12 shortcuts on Mac keyboards (an event tap) |
| `Capture.swift` | screenshots of every display (ScreenCaptureKit, or the window list before macOS 15.2) and the windows to snap to |
| `Elements.swift` | the parts of a window under the mouse (Accessibility API) |
| `Overlay.swift` | the capture overlay: choosing, editing, magnifier, rendering the result |
| `Annotation.swift`, `Toolbar.swift` | the drawing tools and the toolbar |
| `Pin.swift` | pins |
| `ScrollCapture.swift`, `Stitcher.swift` | long screenshots: the stream of the area, its bar and strip; putting the frames together |
| `OCR.swift` | text recognition (Vision, in a helper process) and the text panel |
| `Permissions.swift` | the permissions page and the panel beside System Settings (drag to authorize; from macOS 27.3, for Accessibility, the switch-it-on steps) |
| `Settings.swift` | settings and the shortcut recorder |
| `Updater.swift` | checking GitHub for a new version and installing it |
| `L10n.swift`, `Notice.swift`, `Util.swift` | texts; notices; clipboard, saving, log |

## Credits

The drag-to-authorize panel follows the approach of [PermissionFlow](https://github.com/jaywcjlove/PermissionFlow) by jaywcjlove (MIT), rewritten in AppKit so the app builds without Xcode.

## License

[MIT](../LICENSE)
