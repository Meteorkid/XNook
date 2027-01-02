<p align="center">
  <img src="Assets/app-icon.png" width="88" alt="XNook">
</p>

<h1 align="center">XNook</h1>

<p align="center">
  <strong>Music, events, notes, files and your current task at the top of your screen.</strong><br>
  Expand the island to work. Collapse it to follow lyrics, alerts or a pinned readout.
</p>

<p align="center">
  <a href="https://github.com/Meteorkid/XNook/releases/tag/v2.1.1"><img src="https://img.shields.io/badge/macOS-2.1.1-171717?logo=apple&logoColor=white" alt="macOS 2.1.1"></a>
  <a href="https://github.com/Meteorkid/XNook/releases/tag/windows-v0.5.1"><img src="https://img.shields.io/badge/Windows-0.5.1%20Pre--release-2563eb?logo=windows&logoColor=white" alt="Windows 0.5.1 Pre-release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Non--commercial-565260" alt="Source-available, non-commercial"></a>
</p>

<p align="center">
  <a href="https://github.com/Meteorkid/XNook/releases/download/v2.1.1/XNook-2.1.1.dmg"><strong>Download for Mac</strong></a> ·
  <a href="docs/guide.en.md">User guide</a> ·
  <a href="https://www.imagentx.top/en/products/xnook">Website</a> ·
  <a href="https://www.imagentx.top/en/products/xnook/community">Community</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="README_zh.md">简体中文</a>
</p>

Drop a presentation into the tray before a meeting. Start a task from the calendar event, link your notes and add the review URL. When you finish, open **Recent Tasks** to find the same materials again. XNook puts this workflow in an editable panel at the top edge of your display.

![XNook 2.0 with Media, Calendar, File Tray, Notes, Current Task and Recent Tasks](Assets/screenshots/v2/overview-en.png)

*Native macOS panel with sample data. This custom layout shows all six modules in two rows. You can also use a single card.*

[Install](#install-and-upgrade) · [Six modules](#six-panel-modules) · [Six plug-ins](#six-official-plug-ins) · [Layouts](#layouts-and-appearance) · [Troubleshooting](#quick-fixes) · [Development](#development-and-license)

## Install and upgrade

| Platform | Download | Requirements |
| --- | --- | --- |
| macOS 2.1.1 stable · 7.7 MiB | [XNook-2.1.1.dmg](https://github.com/Meteorkid/XNook/releases/download/v2.1.1/XNook-2.1.1.dmg) · [Checksum](https://github.com/Meteorkid/XNook/releases/download/v2.1.1/SHA256SUMS-2.1.1.txt) | Apple Silicon, macOS 14 or later |
| Windows 0.5.1 pre-release | [x64 installer](https://github.com/Meteorkid/XNook/releases/download/windows-v0.5.1/XNook_0.5.1_x64-setup.exe) · [Checksums and SBOMs](https://github.com/Meteorkid/XNook/releases/tag/windows-v0.5.1) | Windows 10 1809 or later, WebView2 |

<details>
<summary>SHA-256 · macOS 2.1.1 / Windows 0.5.1</summary>

```text
f1067de5d54897338275f452c5bbb9fd269b50ea598cef10261288c6c631108f  XNook-2.1.1.dmg
0b37bdd5f08bb421c239990534b7c3b98bbff26770349975a973a27146558ebc  XNook_0.5.1_x64-setup.exe
```

</details>

**Upgrading from 2.0.1 or earlier?** Install [2.0.2](docs/releases/2.0.2.md) manually so future updates use the corrected helper. If the old updater stopped, reopen X Nook from Applications and check the version. For later upgrades, choose **Settings → About → Download and Install**.

1. Download the DMG and the matching checksum file. From their folder, run `shasum -a 256 -c SHA256SUMS-2.1.1.txt` and look for `OK`.
2. Quit X Nook. Open the disk image, drag `X Nook.app` to Applications and replace the old copy. Eject the disk image and launch the installed app. The macOS package is locally self-signed and has not been notarized by Apple.
3. Connect to start the trial or enter an activation code. Click the island or scroll down over it with two fingers. Use the gear to open settings and search by feature name.
4. Try **Quick capture** for a task, then open **Settings → Display → Plug-ins → Add & Manage**. You can use the official catalog without subscribing to a feed or setting a global shortcut.

[First launch and rollback](docs/guide.en.md#first-launch) · [Windows setup](windows/README.md) · [Screenshots](Assets/README.md)

## Six panel modules

Move, resize or hide any of these cards. Select a module name below to open its full instructions.

| Module | In Overview | Details and actions |
| --- | --- | --- |
| [Media](docs/guide.en.md#media) | Check artwork and track details, skip tracks or pause | Choose a player in settings. Seek on supported tracks, check timed or plain lyrics, retry a lookup and adjust the global offset in 0.1-second steps |
| [Calendar](docs/guide.en.md#calendar) | Scroll across days and months with two fingers | Open the day's list, including all-day or multi-day events. Edit in Calendar or turn an event into a task |
| [Notes](docs/guide.en.md#notes) | Start a note or open a recent one | Search titles and text, autosave edits, undo a deletion, export Markdown or TXT and link a note to a task |
| [File Tray](docs/guide.en.md#file-tray) | Drop multiple files, or link them directly to the current task | Open, reveal in Finder, copy or drag out. Pin Tray open for a batch. Removing a reference keeps the original |
| [Current Task](docs/guide.en.md#current-task) | Start from a title, an event or an inbox item. Check elapsed time | Attach one note, up to 50 files and 20 web links. Set a 1–1,440 minute budget, receive a notice and end the task yourself |
| [Recent Tasks](docs/guide.en.md#recent-tasks) | See finished tasks in reverse order. Choose one to five entries | Open the full history to check the plan, actual times and linked resources. Hiding the card preserves records |

### Walk through a project review with NookFlow

1. **Capture an idea.** Right-click the island, choose **Quick capture**, then save a task, note or link. Try the [two-task JSON example](docs/examples/review-inbox.json).
2. **Start work.** Select Start in the inbox or use the play button on a calendar event. NookFlow runs one task at a time. The inbox holds work you have yet to start.
3. **Keep the materials together.** Drop a document onto the island and choose **Link only to current task**. Open task resources, add the review URL, link a note and set a 25-minute budget.
4. **Return later.** The reminder leaves the task running. Select **End task** when you finish. Recent Tasks keeps the links and references. Back up the original files separately.

[Quick capture](docs/guide.en.md#quick-capture) · [Task inbox](docs/guide.en.md#task-inbox) · [Task resources](docs/guide.en.md#current-task)

## Six official plug-ins

Select a name in **Discover** for a preview. **Add** puts it in Overview. Under **Added**, open **Manage** for a system plug-in or **ⓘ** for a clock or countdown. Select **Pin to Island** to keep one work visible when collapsed. Confirm a replacement, or cancel to keep the previous pin. Select the pinned summary to open its details. Media, lyrics, captions and alerts can take priority.

| Plug-in | What it shows |
| --- | --- |
| [World Clock](docs/guide.en.md#world-clock) | Starts with Shanghai and New York. Search cities, swap their order and compare dates, time differences and daylight saving changes |
| [Project Countdown](docs/guide.en.md#project-countdown) | Name a milestone and set a future deadline. Choose 1, 7 or 30 days for a quick start. The countdown updates by the minute, independently of the active task |
| [CPU Usage](docs/guide.en.md#cpu-usage) | Average utilization across all cores between samples, for the whole Mac |
| [Memory](docs/guide.en.md#memory) | Estimated physical memory in use, capacity and percentage. Activity Monitor can provide additional context about pressure |
| [Battery](docs/guide.en.md#battery) | Built-in battery charge and charging state. Macs without a battery show an unavailable state |
| [Network Speed](docs/guide.en.md#network-speed) | Combined download and upload rates on active Wi-Fi and Ethernet interfaces, excluding duplicate virtual VPN counters |

The official catalog ships with the app. Visible cards share local readings. CPU and network speed need two samples to display a rate. Community subscriptions are optional. External works use the clock and countdown templates and cannot run third-party code.

| Plug-ins | Layout Gallery |
| :---: | :---: |
| [![Six official plug-ins](Assets/screenshots/v2/catalog-en.png)](docs/guide.en.md#plug-ins) | [![Four gallery layouts](Assets/screenshots/v2/gallery-en.png)](docs/guide.en.md#saved-layouts-and-gallery) |

[Community and imports](docs/guide.en.md#community-imports-and-authoring) · [Work format](docs/plugin-authoring.md) · [Signed catalog format](docs/plugin-catalog-format.md)

## Layouts and appearance

- **Edit the canvas.** Select Edit Layout. Click once to select a module, drag its title to move it or drag the lower-right corner to resize it. Save your changes. The 12-column grid supports one-third, half, two-thirds and full-width cards. Narrow panels reflow without changing the saved widths.
- **Keep several setups.** Start with Standard Trio, Task Focus or Lightweight Media, or preview four layouts in Gallery. Save up to 50 named layouts, share a JSON file or undo the latest switch. [Try a three-column layout](docs/examples/quiet-trio.xnook-layout.json).
- **Adjust the window.** Normal and lyric-mode island sizes are separate from expanded panel sizing. Choose content fitting or a custom height limit. Pick black, light or Liquid Glass where supported. A separate setting controls artwork glow or moving blur.
- **When collapsed.** Show a track, lyrics, captions, a notice or a pinned work. You can replace the audio bars with a GIF. Pausing stops motion and keeps the cover. Closing the player clears the old cover.

### Gestures, alerts and integrations

| Where | Action |
| --- | --- |
| Island | Click, scroll down with two fingers or enable hover opening. `Esc` returns from details to Overview, then collapses |
| Focused panel | `⌘0` returns to Overview, `⌘1–4` open the corresponding tools, `⌘N` creates a note and `⌘S` saves it |
| [Live captions](docs/guide.en.md#live-captions) | Choose priorities for speech, on-screen text recognition and lyrics. Local QuickTime files can use pre-transcription |
| [Brief notices and Claude Code](docs/guide.en.md#alerts-and-integrations) | Set calendar notices, sounds and quiet hours. Merge the optional Stop configuration into your existing hooks |
| [X Island](https://github.com/Meteorkid/XIsland) | Enable integration, then swipe horizontally over the collapsed island. XNook can try to start the companion if it is closed |
| Multiple displays | Follow the pointer, show on all Spaces or hide in full screen. Adjust the inactivity delay separately |

## Quick fixes

| Symptom | First check |
| --- | --- |
| Only the companion is visible | Show X Nook from the menu bar. Check startup preferences and Settings → License |
| You want just one card | Hide the other modules, check the inbox shortcut and turn off unwanted plug-ins in Overview |
| Your pin disappears | Check for an active media line, lyric, caption or alert. Pin again after re-enabling a disabled work |
| Lyrics are missing or out of sync | Check whether timed lyrics exist. Retry for a different recording or adjust a constant offset |
| No events after approval | Confirm full access, check the date and verify that the event appears in the system Calendar app |

[More troubleshooting](docs/guide.en.md#troubleshooting) · [Permissions and local data](docs/guide.en.md#permissions-and-data)

## Platforms, data and activation

| Capability | macOS 2.1.1 | Windows 0.5.1 pre-release |
| --- | --- | --- |
| Panel | SwiftUI and AppKit, notch and menu bar placement | Tauri 2, Rust and TypeScript, transparent Win32 window, canvas-first home |
| Media and calendar | Now Playing, additional Music and Spotify calibration, EventKit | SMTC sessions, local `.ics` files or public HTTPS calendar subscriptions |
| Notes and files | Local notes, export, security-scoped bookmarks | Local notes, export, file paths |
| Tasks and layouts | NookFlow, 12-column grid, layouts and plug-ins | NookFlow, 12-column canvas and saved layouts. The official plug-ins are for macOS |
| Captions | System audio, on-screen OCR, lyrics and optional pre-transcription | WASAPI and local SAPI dictation |
| Companion | URL schemes and distributed notifications | `link-v1` file coordination, localhost for Claude Code |

<details>
<summary>Windows screenshots and installation</summary>

![Windows canvas](Assets/screenshots/windows-overview.webp)

The installer is locally self-signed. SmartScreen may show an unknown publisher. Verify the SHA-256 from the Windows release before deciding whether to run it. The Windows calendar does not connect directly to Microsoft or Google accounts or import `VTODO`. This release updates macOS only.

[Canvas](Assets/screenshots/windows-canvas.webp) · [Notes](Assets/screenshots/windows-notes.webp) · [Calendar](Assets/screenshots/windows-calendar.webp) · [NookFlow](Assets/screenshots/windows-flow.webp) · [Windows compatibility](windows/COMPATIBILITY.md)

</details>

Notes, task records, file bookmarks, layouts and plug-in settings are local. Lyrics lookup sends matching track metadata to LRCLIB. Depending on system and language support, speech recognition may use Apple's network service. Screen text recognition can include other windows near the bottom of the display. [Caption privacy](docs/guide.en.md#live-captions). Activation, license renewal, update checks and requested community catalog refreshes use the network. Layout exports exclude notes, tasks, calendars, bookmarks and plug-in settings.

The official build offers a seven-day trial and a ¥9.9 one-time purchase for up to three bound devices. You can unbind a device when moving to a new one. Offline leases last up to seven days. Expiry preserves local data. On macOS you can still access activation and data export. For time-limited codes, use the exact expiry shown in the app.

## Development and license

Use an initialized Xcode toolchain on macOS. Running the app requires macOS 14 or later. Some caption and appearance features depend on newer system versions and SDKs. Run the following from the repository root to isolate build and test outputs.

```sh
scratch=$(mktemp -d)
swift build --scratch-path "$scratch" -Xswiftc -DXNOOK_DISABLE_PREVIEWS
swift test --scratch-path "$scratch" -Xswiftc -DXNOOK_DISABLE_PREVIEWS
```

For bookmark tests that require a signed host, see the [testing guide](docs/WORKFLOWS.md#验证). A complete app bundle requires the license service's public verification key in `SOFTWARE_LICENSE_PUBLIC_KEY`. The packaging script rejects a missing key by default. See [build and package checks](docs/WORKFLOWS.md) and the [Windows build instructions](windows/README.md).

| Path | Purpose |
| --- | --- |
| [App](Sources/XNook/App) · [Core](Sources/XNook/Core) | Startup, window coordination, layouts, plug-in storage and system metrics |
| [Features](Sources/XNook/Features) · [Settings](Sources/XNook/Settings) | Modules, plug-ins, captions, settings search and permissions |
| [Resources](Sources/XNook/Resources) | Official index, bundled examples, layouts and media bridge resources |
| [Tests](Tests) · [scripts](scripts) | Unit tests, native rendering checks, signing and installation verification |
| [Windows](windows) · [Documentation index](docs/README.md) | Companion client, architecture and maintainer guides |

The repository uses a [source-available, non-commercial license](LICENSE). Activation and support for the official build do not grant redistribution, public forking or commercial integration rights. Read the license and [contact the author](mailto:meteor@stu.gpnu.edu.cn) before contributing code or arranging commercial use.

[Report an issue](https://github.com/Meteorkid/XNook/issues) with the app version, OS, steps and a redacted screenshot. Keep activation codes, credentials and private files out of reports.
