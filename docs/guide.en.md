# XNook 2.0 user guide

[Home](../README.md) · [简体中文](guide.zh-CN.md) · [Release notes](releases/2.0.2.md) · [Report an issue](https://github.com/Meteorkid/XNook/issues)

This guide covers the English interface of XNook 2.0.2 on macOS. The [Windows client](../windows/README.md) has its own releases and controls.

| Goal | Start here |
| --- | --- |
| Install and open the panel | [First launch](#first-launch) · [Controls and shortcuts](#controls-and-shortcuts) |
| Organize the panel | [Edit the layout](#edit-the-layout) · [Saved layouts and gallery](#saved-layouts-and-gallery) |
| Use your tools | [Media](#media) · [Calendar](#calendar) · [Notes](#notes) · [File Tray](#file-tray) |
| Plan and finish work | [Quick capture](#quick-capture) · [Task inbox](#task-inbox) · [Current Task](#current-task) · [Recent Tasks](#recent-tasks) |
| Put information on the island | [Plug-ins](#plug-ins) · [World Clock](#world-clock) · [Project Countdown](#project-countdown) · [CPU Usage](#cpu-usage) · [Memory](#memory) · [Battery](#battery) · [Network Speed](#network-speed) |
| Adjust or troubleshoot | [Appearance and displays](#appearance-and-displays) · [Live captions](#live-captions) · [Alerts and integrations](#alerts-and-integrations) · [Permissions and data](#permissions-and-data) · [Troubleshooting](#troubleshooting) |

## First launch

1. On an Apple Silicon Mac running macOS 14 or later, download the matching `XNook-VERSION.dmg` and `SHA256SUMS-VERSION.txt` from the [latest stable release](https://github.com/Meteorkid/XNook/releases/latest).
2. Put both files in the same folder. In Terminal, go to that folder and run `shasum -a 256 -c SHA256SUMS-VERSION.txt`, replacing `VERSION` with the numeric version you downloaded. Look for `OK`. If verification fails, stop and check the source before downloading again.
3. Back up your existing app if you plan to roll back. Quit X Nook, open the DMG and drag `X Nook.app` into Applications. Eject the disk image. Launch the copy in Applications to keep permissions associated with the same installation.
4. The official package is locally self-signed and has not been notarized by Apple. If macOS cannot verify the developer, check the app name, source and checksum before deciding whether to approve that individual app. Leave system-wide protections in place.
5. Connect for the initial trial or enter your activation code when prompted. If the panel is hidden, use the grid icon in the menu bar to show X Nook or open **Settings → License**.
6. Click the island at the top of the screen or scroll down with two fingers over it. In **Settings → Display**, choose the tools you want. You can start with Notes and World Clock before granting optional calendar or capture permissions.

### Upgrading from 1.x

Version 2.0 uses the same layout, task and plug-in storage formats as 1.6.8. After updating, check your saved layouts, installed works and pin. XNook attempts to migrate older built-in plug-in records on first read. Preserve the originals if the app reports a storage error.

**Before downgrading to 1.6.7 or earlier**, remove any installed CPU, memory, battery and network plug-ins in a version that supports them. Disabling leaves their records in the library, which the older app cannot read. If you already downgraded, reopen the newer app to remove the four system plug-ins.

### Updating in the app

**Upgrading from 2.0.1?** The previous helper can briefly mistake an app that has quit for a running instance. Use the DMG to install 2.0.2. If an update ends without reopening X Nook, open it in Applications and check the version.

**Version 2.0.0 and earlier need one manual upgrade.** If you only see **Open release page**, install a release that includes **Download and Install** using the steps above.

1. Choose **Settings → About → Check for updates**. Automatic checks run at launch and every 24 hours. Downloads start only when you choose to install.
2. Save your work and click **Download and Install**. Run the official app from Applications or your personal Applications folder. You can cancel during preparation.
3. X Nook checks the checksum, signature and version, backs up the current app, then quits normally. The new version uses your existing layouts, tasks and plug-ins. The backup contains the application only.

If the new app fails to launch or exits during the startup check, the helper tries to restore and reopen the previous version. If it is still starting, the helper keeps the backup and leaves the running process alone. To roll back manually, locate the ZIP in **Settings → About → Previous versions** or `~/Library/Application Support/XNook Backups/Updates/`, quit X Nook, extract it and replace the installed app.

If GitHub is rate limiting checks or a connection times out, you can still open Releases in About. Stop if verification fails and download fresh copies of the official files.

## Controls and shortcuts

| Where | Action | Result |
| --- | --- | --- |
| Collapsed island | Click or scroll down with two fingers | Open the panel. Scroll-to-open is on by default. Hover-to-open is off |
| Collapsed island | Right-click | Open Quick capture, Plug-ins or Settings |
| Expanded panel | Select a tab or a card's detail control | Open that tool. On narrow panels, use the navigation menu |
| Tool detail | Select the top-left back control or press `Esc` | Return to Overview. Press `Esc` there to collapse |
| Top-right toolbar | Layout, gear or close button | Edit the layout, open settings or collapse. Save edits first |
| Calendar date strip | Scroll horizontally | Move through dates, including across months |
| Collapsed island | Swipe horizontally | Switch to X Island when integration is enabled. A short swipe springs back |

When the expanded panel has keyboard focus, `⌘0` returns to Overview. `⌘1` through `⌘4` open Media, Calendar, Notes and Tray respectively when enabled. `⌘N` creates a note and `⌘S` saves the current note. `⌘Z` remains available to the text editor. Hovering does not take keyboard focus away from another app.

**Global panel shortcut** is optional and unassigned by default. Include `⌘` or `⌃` when recording a shortcut. Press `Esc` to cancel recording. You can always use the island if another app claims the combination.

## Edit the layout

**Modules** occupy the 12-column canvas. **Plug-ins** appear in a separate area in Overview and one can be pinned to the collapsed island. The layout editor changes the six canvas modules.

1. Select **Edit Layout** in Overview or search settings for **Open Layout Editor**. Finish or cancel any link edit first.
2. Click once to select a card. Drag its title to move it or its bottom-right corner to resize it. There is no need to hold or double-click. The toolbar also lets you change size and order.
3. Widths span 4, 6, 8 or 12 columns. Height options depend on the module. Narrow panels reflow the cards and let you adjust height and order. Check saved widths again on a wide screen.
4. Hide or restore modules, then save. The default layout command changes the draft until you save it.
5. In **Settings → Display**, choose automatic content fitting or a custom maximum height. A maximum still lets short pages shrink. Longer pages scroll within the available space.

For a single-module setup, hide the other five. If extra content remains, check the recent task setting, the inbox shortcut and **Show in Overview** on individual plug-ins. Hiding a shortcut leaves its records intact.

### Saved layouts and gallery

- **Built-in templates** include Standard Trio, Task Focus and Lightweight Media. Use one as a starting point, then edit it.
- **Gallery** includes Writing Desk, Day Planner, Listening Notes and File Desk. Preview a pick, add it to your library, then apply it. Loading it in the editor changes the draft first.
- **Saved layouts** support up to 50 named entries with names of up to 40 characters. Save, rename, update or delete a layout without deleting the underlying notes and tasks.
- **Undo and share** lets you undo the most recent layout switch or saved edit. Try the [three-column example](examples/quiet-trio.xnook-layout.json) or share your own JSON. A layout file contains the arrangement and any description you provide. It excludes calendar contents, bookmarks, notes, tasks and plug-in settings.

![Layout Gallery](../Assets/screenshots/v2/gallery-en.png)

## Six panel modules

### Media

Open **Media** or use the arrow on its Overview card. If nothing is playing, use **Open Player**. The compact card shows artwork, title, album, artist and previous, play/pause and next controls.

**Choose a source.** Search settings for **Media Source**. Automatic mode follows macOS Now Playing. Lock a source when you want to keep controlling one player while a browser video plays. If that player stops providing a track, XNook shows a waiting message. Music and Spotify can supply more precise positions with Automation permission. Other apps depend on what they publish to macOS.

**Seek.** Click or drag the progress bar in Media details. The player must support identifying the track and confirming a new position. If the track changes while you drag, retry on the new track. If seeking is unavailable, use the player directly.

**Correct lyrics.** Open the lyrics controls to check whether a result is synchronized, plain text or unavailable. Plain lyrics have no timing. If every line arrives half a second late, press **Earlier 0.1 s** five times. The offset is global. Reset it when it no longer applies. For a different recording, retry the lookup before changing the offset.

**Control motion.** Choose Off, Artwork Glow or Moving Blur for the media card. Pausing keeps the cover and stops the bars or custom GIF. They resume with playback. Closing the player or waiting for a selected source clears the previous cover and tint.

### Calendar

Use the calendar access button and grant full access to read events. The first read includes calendars provided by the system. Write-only access cannot list existing events.

Scroll horizontally over the date strip in Overview or Calendar details. You can cross month boundaries, use the arrows or select a date directly. Overview prioritizes today's unfinished events. Open the full list to see the selected day's events, including all-day and multi-day entries. Browsing a past date keeps that selection across midnight.

Open the system Calendar app to edit an event. Use the start control on the event to begin a task from it. If another task is active, decide whether to finish it first.

Calendar text notices and sounds have separate settings. Lead times are 1, 5, 10, 15 or 30 minutes. Timed reminders exclude all-day events. Distinguish a day with no remaining events from a calendar selection with no sources enabled.

### Notes

Open Notes or press `⌘N` to write a title and body. Search matches both fields. Quick capture uses the first line as the title.

Edits autosave. `⌘S` saves without leaving the editor. Select **Done** to return to the list. Export Markdown or plain text for use elsewhere. After deleting a note, use the deletion undo control in the app.

In a task's resources, create a linked note or choose an existing one. The task keeps the note ID and title. Opening the body requires the original note. If you deleted it, try undoing the deletion or linking a replacement.

If writing fails, keep the draft open and retry. Choose a new export destination so the internal store and its recovery files stay intact.

### File Tray

Drop one or more Finder files onto the collapsed island or File Tray. Without an active task, files go to the tray. When a task is active, release the files and choose a destination.

| Choice | What happens |
| --- | --- |
| Save to file tray | Keep references available for later dragging or linking |
| Link only to current task | Attach references to the active task without adding tray entries |
| Cancel | Leave this batch unsaved |

Click a file to open it. Right-click to reveal it in Finder or copy it to the clipboard. You can drag it to another app. For a batch of files, use the pin in Tray details to keep the panel open. Unpin or leave the page to resume automatic hiding. The tray pin is independent of the island's plug-in pin.

The tray stores access bookmarks. **Removing a reference leaves the original file on disk.** You can undo the latest removal. If a drive was disconnected or access changed, reconnect the drive or select the file again. Back up the original files separately.

### Current Task

Type a task title and start, or begin from the task inbox or a calendar event. NookFlow keeps one task active at a time. Its card shows elapsed time and the planned end state.

Open task resources with the folder button or the actions menu. A task can reference one note, up to 50 files and up to 20 web links. HTTP and HTTPS links accept optional titles. Edit, open or unlink them later. Credentials embedded in a URL are rejected.

Enter a time budget of 1–1,440 whole minutes. Setting 25 minutes at 14:10 sets the target to 14:35. Clearing that target leaves the current task running. You can receive a notice when time is up. Select **End task** to record the actual finish time.

### Recent Tasks

Select a row to see a past task or choose **View all** for the full history. The default is three recent entries. Choose one to five in settings. A small card can show fewer rows.

The most recently ended task comes first. Check its plan, actual times, note, files and URLs. New file links are independent of the tray, so removing a tray entry does not remove that task's link. Select a replacement for a broken file reference.

Turning off recent tasks hides the entry point and preserves the history.

## Quick capture

Right-click the island and choose **Quick capture**. On wider panels you can also use the plus button. Choose a task, note or link, type and save. Continue entering items without reopening the form. Each mode keeps its own draft during the session. Finish composing text with your input method before submitting.

Save a link as a note or attach it to the current task. If the target task changes, select the destination again. For example, capture a meeting URL as a note before the meeting and link it when the task starts.

## Task inbox

Open the inbox from the task area. If both task modules are hidden, the inbox shortcut setting controls a separate entry at the bottom of Overview. Start an item to make it the current task. Use the in-app undo action after a deletion.

For bulk entry, download the [two-item example](examples/review-inbox.json) and choose **Import JSON**. Version 1 accepts up to 200 entries and 1 MiB per batch. Each entry needs `source`, `id` and `title`. Reuse the same source and ID to help detect duplicate imports. Review the per-item results.

## Plug-ins

Open **Settings → Display → Plug-ins → Add & Manage**, or right-click the island. The six official works in Discover ship with the app. Browsing them requires no subscription or public key.

- **Preview** by selecting a name. System readings begin when the relevant detail view opens. Browsing the catalog does not start collection.
- **Add** puts the work in Overview immediately. World Clock and Project Countdown also offer **Customize** in their details. Each official work has one local configuration.
- **Manage** under Added. For system cards, choose **Manage**. For a clock or countdown, select **ⓘ** for placement or **Edit** to change the content. Turning off **Show in Overview** can leave a pin active. Disabling releases the pin and preserves settings. Removing clears that work's settings.
- **Pin to Island** selects one work. Replacing a pin asks for confirmation. Click the collapsed summary for details. Media information, lyrics, captions and activity notices can take priority over the pin.
- **Find** a work with a category or several keywords, such as `official RAM`. Select **More Works** or scroll for bundled examples, imports and subscription entries.

![Official catalog](../Assets/screenshots/v2/catalog-en.png)

### World Clock

Starts with Shanghai and New York. Search for two distinct cities or time zones, or swap their order. The first city is the reference for the time difference. Compare local times, dates, UTC offsets and day changes before scheduling a call. Daylight saving follows system time-zone rules. The pinned line can shorten to two times when space is tight.

### Project Countdown

Starts with “Project launch” seven days away. Enter a name of 1–40 characters and a future local date and time, or choose a 1-, 7- or 30-day preset. The display updates by the minute and counts a day as 24 hours. The work remains available after its deadline so you can set a new date.

Use this for a longer milestone. Use **Current Task** for a reminder about the task you are doing now. The two deadlines are independent.

### CPU Usage

Shows average use across all cores between two samples. It needs a baseline when first displayed. This is the whole Mac's load. Check individual processes in Activity Monitor if the value stays high.

### Memory

Shows estimated physical memory in use, total capacity and a percentage. The estimate subtracts purgeable pages from internal pages, then adds wired memory and the physical space used by the compressor. Tools can account for caches differently. Check memory pressure in Activity Monitor for additional context.

### Battery

Shows the built-in battery level and whether it is charging. A Mac can be connected to power without actively charging. A desktop Mac or an unavailable reading shows an unavailable state. This card does not report accessories.

### Network Speed

Download and upload appear side by side, with ↓ and ↑ on the pinned line. Values are measured from byte-counter changes on active Wi-Fi and Ethernet interfaces. XNook reads aggregate counters, not traffic contents. It excludes separate VPN, loopback and bridge totals to reduce double counting. Custom interfaces may be omitted. The numbers reflect current transfers.

**Refresh behavior.** Visible cards share samples. The normal interval is about two seconds, or about 30 seconds when Battery is the only system metric requested. CPU and network rates need two readings. Expect a brief “Sampling…” state when they first appear or resume. Interface changes, sleep and counter resets can require a new baseline. Sampling stops when a metric is no longer visible.

### Community, imports and authoring

Community supports one optional HTTPS catalog. Without one, you can try bundled examples. Verify the maintainer's Ed25519 public key independently. Use a URL without credentials, a query or a fragment. The app fetches the directory on subscription or manual refresh. Verified entries can be browsed offline.

Use **Create** for a clock or countdown, or drop a `.xnook-plugin.json` file into the marketplace. Preview it and confirm. Imported works start enabled with Overview and Pin off. Updates preserve settings and placement, and an eligible previous version can be restored. Delisting or disconnecting keeps local installations. An explicit withdrawal disables the matching release. Enable its replacement after updating. System metrics are restricted to official works.

[Plug-in reference](native-plugins.md) · [Authoring](plugin-authoring.md) · [Catalog format](plugin-catalog-format.md)

## Appearance and displays

- Set normal and lyrics-mode island sizes separately from the expanded panel. A smaller display may constrain the rendered size without changing your saved width.
- Follow appearance or choose black, light or Liquid Glass where supported. Glass depth affects the island surface. Artwork Glow and Moving Blur affect the media card.
- Pick a local GIF or clear it to restore the audio bars. GIFs have a 10 MiB limit, up to 2,048 pixels per side, up to 500 frames and a total pixel budget. Reduced motion, pausing and hiding stop continuous playback.
- For a missing island in full screen, check full-screen hiding, pointer following and which island is visible. Search settings to locate the relevant controls.

## Live captions

Enable captions in settings and approve only the sources you want. Captions are off by default and have a separate switch from lyrics. Enabling captions starts system audio capture and speech recognition. When music and video overlap, prioritizing video excludes music lyrics. Prioritizing music excludes the screen source.

**Capture area and privacy.** With screen text recognition enabled, the app can read text when the foreground window is full screen or a recognized player such as IINA, VLC, QuickTime, TV or Music is in front. It scans the bottom 30% of the display. In windowed playback that area can include other windows. Turn off live captions before handling sensitive material. System speech recognition and local video pre-transcription request on-device processing where supported. Other device and language combinations may use Apple's network recognition service.

Try a lower latency budget and restart captions if text arrives late. The 0.4–1.5 second budget trades source coverage for lower delay. Parallel multilingual recognition requires macOS 26 and suitable models. QuickTime pre-transcription requires Automation permission for local video files. Browser playback is outside that workflow.

## Alerts and integrations

- **Brief notices** can show task completion, a time budget or an upcoming event. Configure calendar sounds separately. Check quiet hours if an expected notice is missing.
- **X Island**. Launch both apps once, confirm the companion is available under Integration, then enable two-finger switching. Swipe over the collapsed island and release. Short gestures return to the original app. XNook can try to start the other app and waits for it to appear before hiding. Scrolling over Calendar changes dates instead.
- **Claude Code**. Enable brief notices and Claude Code completion notices. Copy the Stop configuration from settings, merge it into your existing hooks and check the local listener status. Recheck the helper path after moving the app. The notice uses the end-of-response event without forwarding the reply body.

## Permissions and data

| Feature | Access used | If you do not need it |
| --- | --- | --- |
| Calendar | Full access to available system calendars | Hide Calendar |
| Player control and position | Automation access for the supported player | Try the system media session |
| Captions | Screen and system audio recording, speech recognition or automation, depending on source | Turn off captions |
| Linked files | Access bookmarks for files you select or drop | Remove references without deleting files |
| Official system cards | Local aggregate readings | Disable or remove unused cards |

Check **Settings → Permissions**. If macOS asks you to reopen the app, save drafts and launch the installed copy again. Keep passwords, activation codes and keychain data out of support requests.

Notes, tasks, file references, layouts and plug-in settings stay on this Mac. Layout sharing excludes their contents. Network use includes activation and renewal, update checks, track metadata for lyrics when enabled, possible network-based speech recognition and catalog downloads you request. Export important notes and layouts, and back up original files separately. Layout JSON alone cannot restore the whole workspace.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Only the other island is visible | Show X Nook from the menu bar and check the preferred startup island in Integration |
| Panel closes too soon or leaves space | Check inactivity delay and expanded height. Adjust explicitly sized cards in the editor |
| Pinned work is missing | Enable and pin it again. Wait for notices to clear and check media, lyric and caption lines |
| Lyrics are missing or seeking is unavailable | Check the selected source, player permission, usable duration and whether the lyrics are timed |
| Calendar is empty after approval | Check full access, the selected day, whether the event appears in Calendar and whether today's events have ended |
| A file fails to open | Reconnect the drive, reselect the file or replace its reference in task resources |
| Library fails to load after a downgrade | Reopen the compatible app and remove unsupported works before trying again |
| A device needs verification | Use the activation entry or Settings → License. Check connectivity and device binding without deleting keychain entries |

When reporting a bug, include the app version, macOS version, player or display involved, steps to reproduce and a redacted screenshot. Mention whether the problem happens on click, two-finger expansion or page switching.
