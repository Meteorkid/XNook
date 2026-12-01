[中文](README_zh.md) | English

<p align="center">
  <img src="Assets/app-icon.png" width="128" alt="XNook">
</p>

<h1 align="center">XNook</h1>

<p align="center">
  A Dynamic Island-style tool center for macOS and Windows.<br>
  The companion app to X Island — media, calendar, notes, and file tray at your fingertips.
</p>

> Downloads · docs · updates: <https://www.imagentx.top/en/products/xnook>

## Downloads

| Platform | Version | Requirements | Download |
| --- | --- | --- | --- |
| macOS | 1.5.0 (Latest) | macOS 14.0 or later | [XNook-1.5.0.dmg](https://github.com/Meteorkid/XNook/releases/download/v1.5.0/XNook-1.5.0.dmg) |
| Windows | 0.5.1 (Pre-release) | Windows 10 1809+ x64, WebView2 | [XNook_0.5.1_x64-setup.exe](https://github.com/Meteorkid/XNook/releases/download/windows-v0.5.1/XNook_0.5.1_x64-setup.exe) |

The Windows 0.5.1 installer is currently a Pre-release signed with a local self-signed certificate; Windows SmartScreen may show an “Unknown publisher” warning. The macOS 1.5.0 release is the current Latest.

## Demo

<p align="center">
  <img src="Assets/demo.gif" width="560" alt="XNook Demo">
</p>

| Collapsed | Expanded | Switch to X Island |
|:---------:|:--------:|:------------------:|
| <img src="Assets/screenshots/collapsed.png" width="220" alt="Collapsed"> | <img src="Assets/screenshots/expanded.png" width="220" alt="Expanded"> | <img src="Assets/screenshots/switch.png" width="220" alt="Switch"> |

## What It Does

XNook sits at the top of your screen as a compact pill. Click or scroll down with two fingers to expand; hover expansion is optional in Settings. Use the overview for quick access and the tabs for full tool details.

**Core features:**

- **Media Player** — Control music playback with album art display
- **Calendar Widget** — Prioritize ongoing and upcoming events, view the full selected day, and refresh when the system calendar changes
- **Notes Widget** — Browse all notes, search titles and content, rename, undo deletion, and export Markdown or plain text
- **File Tray** — Drag and drop files for quick access
- **NookFlow** — Start tasks manually or from events, link notes and files, and reopen resources from task history
- **Adaptive Panel** — Responsive overview and full-width tool details with scrollable content
- **Keyboard Navigation** — With the panel open, ⌘0 shows the overview, ⌘1–4 select enabled tools, ⌘N creates a note, and Escape goes back or collapses
- **Reduced Motion** — Respect app and system preferences for decorative animations and scrolling text
- **App Switcher** — Double-finger swipe to switch between XNook and X Island
- **Multi-display** — Automatically follows your mouse between screens
- **Notch-aware** — Designed for MacBook notch displays
- **Trackpad Gesture** — Two-finger scroll down to expand (configurable)
- **Jelly Animation** — Bounce animation when cursor enters the pill, with configurable intensity (weak/medium/strong)
- **Magnetic Effect** — Pill attracts toward cursor within proximity range
- **Invisible Cursor** — System cursor hidden while hovering the pill, restored on exit
- **Preferences** — Customize behavior in the settings window (⌘,)

**Coming soon:**

- Shortcuts integration
- Camera mirror widget
- Bluetooth device display
- Fluid gradient animations

## Windows client

The Windows client lives in [`windows/`](windows/README.md) and shares the same media, calendar, notes, file tray, and NookFlow workflows. It adds a 12-column canvas, local live captions, X Island switch support, and the same server license service as macOS: new devices can start a 14-day trial, a paid license binds up to 3 devices, and offline leases last up to 7 days.

Windows 0.5.1 is available from the [Windows release](https://github.com/Meteorkid/XNook/releases/tag/windows-v0.5.1). Build and verification instructions are in [`windows/README.md`](windows/README.md).

## Build requirements

| Platform | Runtime | Local build |
| --- | --- | --- |
| macOS | macOS 14.0 or later | Xcode 15.0 or later |
| Windows | Windows 10 1809+ x64, WebView2 | Node.js 22, Rust 1.89+, MSVC C++ Build Tools |

## Install

### macOS

#### Option 1: Build the App Bundle

```bash
chmod +x build-app.sh
./build-app.sh
open ".build/X Nook.app"
```

This is the recommended way to run XNook locally because it includes the
required `Info.plist` privacy descriptions in the generated app bundle.

#### Option 2: Development Build

Open `Package.swift` in Xcode for code navigation, or run a compile-only check:

```bash
swift build
```

### Windows

Download `XNook_0.5.1_x64-setup.exe` from the [Windows release](https://github.com/Meteorkid/XNook/releases/tag/windows-v0.5.1), or build from source:

```powershell
cd windows
powershell -ExecutionPolicy Bypass -File scripts/build-windows.ps1
```

## macOS architecture

```
XNook/
├── App/
│   ├── XNookApp.swift              # Entry point
│   └── AppDelegate.swift           # App delegate
├── Core/
│   ├── NotchWindow.swift           # Custom window management
│   ├── NotchDetector.swift         # Notch detection
│   ├── AppSwitcher.swift           # App switching
│   ├── IslandSizeCalculator.swift  # Island size calculation
│   ├── IslandStyle.swift           # Island styling
│   ├── NotchShapeGeometry.swift    # Notch shape geometry
│   └── SingleInstanceLock.swift    # Single instance lock
├── Features/
│   ├── NotchContentView.swift      # Main UI
│   ├── MediaWidget/                # Media player
│   ├── CalendarWidget/             # Calendar integration
│   ├── NotesWidget/                # Notes editor
│   └── TrayWidget/                 # File tray
├── Localization/
│   └── L10n.swift                  # Internationalization
└── Settings/
    └── SettingsView.swift          # Preferences
```

The Windows client uses Tauri + Rust under `windows/src-tauri`; see [`windows/README.md`](windows/README.md) for its structure, compatibility notes, and build steps.

## Release naming

- macOS: title `XNook macOS <version>`, tag `v<version>` (currently `XNook macOS 1.5.0`, `v1.5.0`)
- Windows: title `XNook Windows <version>`, tag `windows-v<version>` (currently `XNook Windows 0.5.1`, `windows-v0.5.1`)

Platform and version are always explicit; do not mix platform-specific download names into a single release title.

## Related Projects

- [X Island](https://github.com/Meteorkid/XIsland) — AI coding agent monitor
- [NotchNook](https://lo.cafe/notchnook) — The original Notch tool center (closed source)

## License

Source-available, non-commercial license. See [LICENSE](LICENSE) for the terms.

## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.
