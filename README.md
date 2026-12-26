[中文](README_zh.md) | English | [Documentation index](docs/README.md) | [Media index](Assets/README.md)

<p align="center">
  <img src="Assets/app-icon.png" width="112" alt="XNook">
</p>

<h1 align="center">XNook</h1>

<p align="center">
  <strong>A Dynamic Island-style utility hub for macOS and Windows.</strong><br>
  Media, calendar, notes, file shelf, focus sessions and a 12-column canvas — one surface at the top of your screen.
</p>

<p align="center">
  <a href="https://github.com/Meteorkid/XNook/releases/tag/v1.6.8"><img src="https://img.shields.io/badge/macOS-1.6.8%20Latest-111111?logo=apple&logoColor=white" alt="macOS 1.6.8 Latest"></a>
  <a href="https://github.com/Meteorkid/XNook/releases/tag/windows-v0.5.1"><img src="https://img.shields.io/badge/Windows-0.5.1%20Pre--release-0ea5e9?logo=windows&logoColor=white" alt="Windows 0.5.1 Pre-release"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B%20%7C%20Windows%2010%201809%2B-4b5563" alt="Platform requirements">
  <img src="https://img.shields.io/badge/license-source--available%20%C2%B7%20non--commercial-7c3aed" alt="Source-available, non-commercial">
</p>

<p align="center">
  <a href="https://www.imagentx.top/en/products/xnook">Website</a> ·
  <a href="https://www.imagentx.top/en/products/xnook/community">Community</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="docs/WORKFLOWS.md">Workflows</a> ·
  <a href="windows/README.md">Windows docs</a>
</p>

XNook keeps a small, always-available surface at the top edge of the screen. It is not a launcher that disappears after one action: the task you are in, the music you are playing, the event that is next, the note you just wrote and the files you need stay in the same place, then collapse back into a quiet pill.

The project has two native clients rather than one port. macOS is built with Swift, SwiftUI and AppKit around a notch-aware `NSPanel`. Windows is built with Tauri 2, Rust and TypeScript around a transparent Win32 window. Both share the same interaction model, local-first data model and server license service.

## Screenshots

<p align="center">
  <img src="Assets/screenshots/macos-overview.webp" width="100%" alt="XNook macOS 1.5.0 showing media, calendar and file shelf">
</p>

<p align="center"><sub>macOS 1.5.0 — media, calendar and file shelf at the top edge.</sub></p>

<p align="center">
  <img src="Assets/screenshots/windows-overview.webp" width="100%" alt="XNook Windows 0.5.1 canvas home with current and recent tasks">
</p>

<p align="center"><sub>Windows 0.5.1 — canvas-first home with the current task and recent task history.</sub></p>

| Windows · 12-column canvas | Windows · Notes |
|:--:|:--:|
| <img src="Assets/screenshots/windows-canvas.webp" width="100%" alt="XNook Windows canvas editor"> | <img src="Assets/screenshots/windows-notes.webp" width="100%" alt="XNook Windows note editor"> |

| Windows · Calendar | Windows · NookFlow |
|:--:|:--:|
| <img src="Assets/screenshots/windows-calendar.webp" width="100%" alt="XNook Windows calendar"> | <img src="Assets/screenshots/windows-flow.webp" width="100%" alt="XNook Windows NookFlow"> |

## Downloads

**macOS 1.6.8** adds six official plug-ins to Discover. Add World Clock, Project Countdown, CPU, memory, battery or network speed to Overview with one click. The official catalog works offline. [Release notes](docs/releases/1.6.8.md) · [Checksum](docs/releases/SHA256SUMS-1.6.8.txt)

The macOS download is for Apple Silicon. It is locally self-signed and has not been notarized by Apple.

| Platform | Version | Installer | Size | Status | Requirements |
|---|---|---|---|---|---|
| macOS | 1.6.8 | [XNook-1.6.8.dmg](https://github.com/Meteorkid/XNook/releases/download/v1.6.8/XNook-1.6.8.dmg) | 7.5 MiB | Latest | macOS 14.0 or later |
| Windows | 0.5.1 | [XNook_0.5.1_x64-setup.exe](https://github.com/Meteorkid/XNook/releases/download/windows-v0.5.1/XNook_0.5.1_x64-setup.exe) | 4.2 MiB | Pre-release | Windows 10 1809+ x64, WebView2 |

The Windows 0.5.1 installer is signed with a local self-signed certificate, not a commercial code-signing certificate. Windows SmartScreen may show an “Unknown publisher” warning. Verify the SHA-256 before running it.

<details>
<summary>Verify downloads</summary>

```text
4efc1ee33d2c339a410ceb95529fc6092265c5be9a02a0c21c932bed62e11543  XNook-1.6.8.dmg
0b37bdd5f08bb421c239990534b7c3b98bbff26770349975a973a27146558ebc  XNook_0.5.1_x64-setup.exe
```

Windows also publishes SBOMs and a [`SHA256SUMS.txt`](https://github.com/Meteorkid/XNook/releases/download/windows-v0.5.1/SHA256SUMS.txt) asset with the installer and both SBOM hashes.

</details>

## What XNook does

### The island shell

A narrow pill rests at the top of the display, aligned with the notch or the menu bar/status area. Click it or scroll down with two fingers to expand. Hover expansion, the jelly bounce, magnetic snapping, the hidden cursor and the expanded auto-hide delay are all configurable. The window can follow the pointer across displays, stay on all virtual desktops or hide when a fullscreen app is active.

The panel does not force every tool into one fixed grid. It can show an overview, a focused tool page or the 12-column canvas. On Windows the canvas is the default home; the classic overview is still available. Both clients support compact widths, scrolling content, light/dark appearances and a reduced-motion mode.

### Media

XNook reads the system Now Playing session instead of asking each player for a private API. Play/pause, previous/next, seek, artwork, title, artist, album and progress stay in the panel. A source selector can lock onto a specific player; if that player disappears, the UI says so instead of silently switching.

Synchronized lyrics come from LRCLIB with strict title/artist/duration validation and a disk cache. The panel can tint its background from the artwork edges, keep a static glow or use a slow moving blur, and the collapsed pill can show track information, lyrics or live captions in a ticker.

On macOS, MediaRemote is the primary source and AppleScript calibrates Apple Music and Spotify; QQ Music, NetEase Cloud Music, Bilibili and browser sessions can also appear in system Now Playing. On Windows, the source is Windows SMTC. Per-player support depends on what the player publishes to SMTC.

### Calendar

macOS uses EventKit: multiple calendars, today/upcoming filtering, month browsing, all-day and cross-day events, reminders and opening the event in Calendar for editing. Permission status is shown in the permission center rather than being hidden behind a failed empty state.

Windows uses local `.ics` files and optional HTTPS ICS subscriptions. It supports `RRULE`, `EXDATE`, `RECURRENCE-ID`, `VTIMEZONE`, cross-day/all-day events, reminders, quiet hours and a color per source. HTTPS subscriptions must be public HTTPS on port 443; private-network addresses and redirects are rejected. Windows does not connect directly to Microsoft/Google accounts and does not import `VTODO` reminders.

### Notes

Notes are local Markdown/plain-text documents with title and body editing, search across both fields, automatic save, undo after deletion and Markdown/TXT export. There is no account or cloud sync. A failed read keeps the original file and enters a protected state; a failed save keeps the draft and offers retry or an explicit discard.

The note editor is also the context store for NookFlow: a task can keep a snapshot of the note it was started from, so the text can be reopened after the task ends even if the note list changes later.

### File shelf

Drag files onto the panel and they stay as references, not copies. Each item can be opened, revealed in the file manager, copied as a path or dragged into another app. Missing files and unreadable paths are reported per item and do not block the rest of the shelf. On macOS the references use security-scoped bookmarks; on Windows they are absolute paths. Removing an item never deletes the original file.

### Official plug-ins on macOS

Open **Settings → Display → Plug-ins → Add & Manage** to preview a plug-in or add it directly to Overview. Under **Added**, you can pin one work to the collapsed island, disable it or remove it. Lyrics, captions and alerts take priority over the pinned line.

System readings stay on your Mac. Visible cards share samples, and sampling stops when the last view of a metric disappears. Community subscriptions and local imports remain available. [Plug-in guide](docs/native-plugins.md)

### NookFlow

NookFlow is the focus layer that ties the other tools together. Start a task manually or from a calendar event, link a note and any shelf files, set a planned end time, and finish it when done. The current task appears in the canvas and collapsed pill; after finishing, the session moves to history with its real start/end time and resource snapshots.

This is the part that makes XNook feel less like five widgets and more like one workspace: the same note, file and event can be reopened from the task that used them.

### 12-column canvas

Both clients expose a 12-column canvas with six modules: media, calendar, notes, file shelf, current task and recent tasks. Drag a card by its title, resize it from the bottom-right corner, or use the keyboard/toolbar to nudge position and size. Collisions are resolved before a layout is saved, and invalid or overlapping layouts are rejected by native storage validation.

Three built-in templates cover a standard three-card layout, a focus layout and a light media layout. Up to 50 named layouts can be saved (40-character names, 512 KiB total library), applied, renamed, updated or deleted. On Windows, `canvasPrimary` makes the canvas the startup home; turning it off restores the classic overview.

### Live captions

macOS 1.5.0 has the deeper caption pipeline: system audio, on-screen OCR limited to fullscreen video, synchronized lyrics and optional local-video pre-transcription for QuickTime. The pre-transcription reads up to 30 seconds ahead with `AVAssetReader` and injects timestamped text into the evidence chain, so subtitles can be ready before the audio reaches that point. All processing is local; screen recording, speech recognition and automation permissions are managed from the permission center.

Windows 0.5.1 provides a lighter local pipeline: WASAPI loopback captures system playback, an energy endpoint splits speech, and the bundled `caption-worker.exe` uses Windows SAPI offline dictation. Recognition language can follow the system or be fixed to Chinese/English, and the output device can be pinned. Audio is kept in memory, temporary WAVs are deleted after recognition, and nothing is uploaded. Chinese accuracy is lower than the macOS SpeechAnalyzer path; OCR, lyric evidence and local-video pre-transcription are not replicated.

### X Island and Claude Code

XNook is the companion app to X Island. On macOS, a URL scheme and distributed notifications hand visibility between the two apps; on Windows, `link-v1` uses a per-user file lock under `%LOCALAPPDATA%\Islands\link-v1`, with no network port or admin rights. The title button, horizontal swipe and Settings entry all go through the same display-ownership transaction: the target must actually become visible before the source hides. Both apps need one launch to register their paths; older X Island packages without `link-v1` are reported as incompatible instead of failing silently.

Claude Code completion notices use a Unix socket on macOS and a `127.0.0.1` loopback endpoint with a per-session token on Windows. Only Stop events are received; conversation content is never read. The Settings page shows the listener state and can copy a merge-ready hook configuration.

### Privacy and licensing

There is no telemetry. Notes, tasks, file references, calendar caches and settings stay on the device. Lyrics lookup sends only title, artist, album and duration to LRCLIB. Update checks contact GitHub Releases. Diagnostics are generated only when you ask to copy them and exclude note bodies and file contents.

Both clients use the same server-backed license model: a new device can start a **7-day trial**, and the official build is a **¥9.9 one-time purchase** (permanent license). Enter the activation code inside the app; one code binds up to **3 devices** and can be deactivated to move to another device. The signed offline lease lasts up to 7 days, so an activated device keeps working offline within that window and refreshes when back online. When the trial or license expires the app locks its features but **keeps local data** and keeps the activation entry (and data export on macOS) available. Windows 0.5.1 replaces the older offline `XNK1` code path with the macOS `MeteorLicenseCore` lease model; old codes are shown a migration message, not accepted offline.

## Platform comparison

| Capability | macOS 1.6.8 | Windows 0.5.1 |
|---|---|---|
| Runtime | Swift, SwiftUI + AppKit, native `NSPanel` | Tauri 2, Rust, TypeScript + WebView2 |
| Top-edge surface | Notch-aware panel, joins all Spaces/fullscreen | Transparent Win32 window, Acrylic or solid/light background |
| Media | MediaRemote + AppleScript calibration | Windows SMTC |
| Calendar | EventKit, multiple accounts, EventKit reminders | Local `.ics` + HTTPS ICS subscription |
| Notes | Local Markdown/plain text, export | Same workflow, local store |
| File shelf | Security-scoped bookmarks | Absolute paths |
| Canvas | 12 columns, six modules, 50 layouts | Same model; canvas is the default home |
| Live captions | Audio + fullscreen OCR + lyrics + local video pre-transcription | WASAPI + SAPI local dictation, partial parity |
| X Island switch | URL scheme + distributed notifications | `link-v1` file lock, no network port |
| Claude Code | Unix socket | Loopback endpoint + one-time token |
| Global shortcut | Configurable Carbon hotkey | Configurable Win32 hotkey |
| Distribution | DMG | NSIS installer, currently self-signed |

## Install

### macOS

1. Download `XNook-1.6.8.dmg` and open it.
2. Drag `X Nook.app` into `/Applications`.
3. Launch it from Applications. Grant Calendar, Automation, Screen Recording or Speech Recognition only when the corresponding feature asks for them.
4. If macOS blocks the first launch, open **System Settings → Privacy & Security** and use **Open Anyway** for `X Nook.app`.
5. For permissions that need a restart, use the in-app permission center: it shows the current state, opens the right System Settings pane and can float the app icon next to the list for dragging.

The app runs from `/Applications` best because macOS keeps privacy grants tied to the installed identity. Running a second copy from `.build` or a backup folder can produce a second permission identity.

### Windows

1. Download `XNook_0.5.1_x64-setup.exe`.
2. Verify the SHA-256 above if you want to check the download before running it.
3. Run the installer. If SmartScreen shows “Unknown publisher”, choose **More info → Run anyway** only after the hash matches.
4. Launch XNook from the Start menu. The installer needs the Microsoft Edge WebView2 Runtime; Windows 10/11 usually has it, and the app will not start without it.
5. Windows may ask for microphone/system-audio consent when you enable live captions. The feature is off by default.

The Windows client stores its data in `%APPDATA%\top.imagentx.xnook.windows`; notes and shelf references are local. The license session lives under `License/` in the same data directory.

## Build from source

### macOS

Requirements: macOS 14.0+, Xcode 15.0+ (or the matching Command Line Tools), and an initialized Xcode toolchain.

```bash
./build-app.sh
open ".build/X Nook.app"
```

Run the test suite and a compile-only app build:

```bash
swift test
XNOOK_BUILD_DMG=0 ./build-app.sh
```

`build-app.sh` produces the app bundle used for local privacy descriptions and DMG packaging. If you only need a compile check, `swift build` is enough, but it does not create the distributable `.app`.

### Windows

Requirements: Windows 10 1809+ x64, Node.js 22, Rust 1.89+ with the MSVC toolchain, Microsoft C++ Build Tools (Desktop C++ workload) and WebView2.

```powershell
cd windows
npm ci
npm run tauri -- dev

# production installer
powershell -ExecutionPolicy Bypass -File scripts/build-windows.ps1

# checks
npm run check
npm test
npm run build
npm run test:e2e
cargo test --manifest-path src-tauri/Cargo.toml --no-default-features
cargo test --manifest-path crates/island-link/Cargo.toml
```

Release builds must inject `SOFTWARE_LICENSE_PUBLIC_KEY`; `scripts/build-release.ps1` refuses to produce a paid release without it. A development build without the key reports `Development build` instead of pretending to be licensed.

## Architecture

### macOS

```
Sources/XNook/
├── App/                 # entry point, app delegate, lifecycle
├── Core/                # NSPanel, notch detection, layout model, activity,
│                        # island handoff, permissions, global shortcut
├── Features/            # panel shell and six widgets
│   ├── MediaWidget/
│   ├── CalendarWidget/
│   ├── NotesWidget/
│   ├── TrayWidget/
│   ├── NookFlow/
│   └── Caption/
├── Licensing/           # server lease, activation, expiry window
├── Localization/
├── Settings/            # settings, permissions, background, live caption status
└── Resources/
Tests/                   # Swift tests for layout, storage, licensing and UI
```

The macOS client keeps the window layer native: an `NSPanel` above the status bar, a notch-aware shape, a separate expanded layout model and a `PanelLayoutStore`/profile layer. System services are bridged through EventKit, MediaRemote, AVFoundation, Speech and Accessibility. There is no Electron or embedded browser in the production UI.

### Windows

```
windows/
├── src/                 # TypeScript renderer and UI state
├── src-tauri/src/       # Rust host: windowing, media, calendar, license,
│                        # caption, files, hotkey, updates, storage
├── crates/island-link/  # link-v1 display handoff protocol
├── tools/caption-worker/# Windows SAPI audio caption worker
├── scripts/             # build, release, SBOM, signing, perf budget
├── e2e/                 # browser parity tests
└── artifacts/           # local release outputs (not source)
```

The Windows client deliberately uses the platform stack: Win32 window styles for the top-edge surface, SMTC for media, an isolated Rust service for captions, and a JSON store protected by native validation. The renderer is still plain TypeScript and CSS, so the UI can be tested in a browser without pretending that native media or file operations have passed.

Both clients keep platform-specific state. They do not share a database or silently migrate macOS security-scoped bookmarks to Windows paths; a file shelf needs to be populated again on the other platform.

## Release naming

- macOS: title `XNook macOS <version>`, tag `v<version>` — currently **XNook macOS 1.6.8**, tag `v1.6.8`.
- Windows: title `XNook Windows <version>`, tag `windows-v<version>` — currently **XNook Windows 0.5.1**, tag `windows-v0.5.1`.

Platform and version are explicit in every current release title; historical macOS releases are normalized to the same `XNook macOS <version>` pattern. The tag scheme stays stable because download URLs and update checks point at it.

## Current limitations

- Windows 0.5.1 is a Pre-release: the installer is locally self-signed, and the paid-order/4th-device/administrator-unbind acceptance is not complete.
- Windows calendar sync is local `.ics` plus public HTTPS ICS. Direct Microsoft/Google account access and `VTODO` reminders are not implemented; Outlook/Calendar users must publish an ICS URL.
- Windows live captions use local SAPI and can be less accurate than macOS, especially for Chinese. Screen OCR, lyric evidence and local-video pre-transcription are macOS-only.
- X Island switching requires both apps to have been launched once to register, and an X Island build that implements `link-v1`. Older 0.1.3 packages do not.
- macOS permissions are per-feature. A fresh install or a copy launched outside `/Applications` may need permissions granted again.

## Documentation

| Document | What it covers |
|---|---|
| [`docs/WORKFLOWS.md`](docs/WORKFLOWS.md) | macOS interaction, notes, calendar, NookFlow and verification flows |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | original architecture notes and module layout |
| [`windows/README.md`](windows/README.md) | Windows build, features, verification and compatibility history |
| [`windows/COMPATIBILITY.md`](windows/COMPATIBILITY.md) | item-by-item macOS 1.5.0 ↔ Windows 0.5.1 parity status |
| [`docs/licensing/windows-client.md`](docs/licensing/windows-client.md) | Windows server lease, trial, activation and device limits |
| [`docs/trusted-release.md`](docs/trusted-release.md) | signing, SBOM, install/upgrade verification and release gaps |
| [`CHANGELOG.md`](CHANGELOG.md) | version-by-version changes and verification notes |
| [`docs/windows/windows-test-checklist.md`](docs/windows/windows-test-checklist.md) | Windows manual acceptance checklist |

## License and feedback

XNook is **source-available, non-commercial** — this is not an open-source license. You may read the source and run it locally for personal study, research, security evaluation or non-commercial testing, and report bugs. Redistribution, resale, bundling into another product, commercial use, or bypassing/removing the trial and license checks is not permitted. See [LICENSE](LICENSE) for the full terms.

What the ¥9.9 pays for is activation of the **official build** plus support; it does not grant source-code, redistribution or commercial-use rights, which require a separate license.

Commercial use, custom development or integration requires a separate license: **meteor@stu.gpnu.edu.cn**.

Bug reports and compatibility notes are welcome in GitHub Issues. Please contact the author before submitting code changes; the license does not permit public forks or redistribution.

## Related

- [X Island](https://github.com/Meteorkid/XIsland) — the AI coding agent monitor and display companion.
- [XNook product page](https://www.imagentx.top/en/products/xnook) — downloads, release notes and screenshots.
