# Changelog

## 2.3.1 (2026-12-26)

- No changes to how Lanes works. This version is here to check that automatic installing works.

## 2.3.0 (2026-12-26)

- Settings > General > Updates: new "Install updates automatically" switch, off by default. With it on, Lanes installs a new version and restarts by itself while the panel is closed.

## 2.2.0 (2026-12-26)

- Settings > Help: the Memory, Temperatures and Other groups can be folded away and opened again.
- Memory: "Critical" or "Pressure" can no longer stay on after the pressure has passed.
- "Most memory" and "Busiest apps" now look at every process. Before, they only saw the newest quarter, so long-running apps were missing.
- The process list is about four times faster to refresh.
- The download now includes the license and the Stats notice for the sensor tables.
- Temperatures survive sensor renames. Apple renames temperature sensors between chips and macOS updates (M1 on macOS 27 lost the SMC keys Lanes read, so CPU and GPU showed nothing). Each reading now tries, in order: the chip's known SMC keys, the M1 family's IOHID cluster sensors, every SMC key of the right kind, and for the CPU the chip die sensors every Apple Silicon Mac has. Checked on an M1 MacBook Air (macOS 27.0) and an M6 Mac mini (macOS 27.2) with every chip table, including the wrong ones.
- README: new Troubleshooting section for the "Launch failed, error 163" install error (build with `LANES_SIGN_IDENTITY=-`) and for the Input Monitoring prompt (why Lanes asks, and that Deny is safe).

## 2.1.1 (2026-12-01): update checks are off until you turn them on

- A new install makes no outside connection at all. Turn on "Check for updates automatically" in Settings, General, if you want Lanes to look for new versions. Anyone who already chose a setting keeps it.

## 2.1.0 (2026-12-01): simpler settings, updater, accessibility

- Settings: all settings live in one Settings page with three short tabs: Items (what to show, plus Temperatures, Panel and Menu bar), General (Update every, Start at login and the Updates block) and Help. Every setting is still there. The old "Chip and definitions" page is the Help tab.
- Settings: the updates block folds into one row ("Updates, on, v2.0.0" with its switch) inside General and opens to the short note, "What does this send?" and Version with Check now.
- Settings: Help is short. Chip is one row, Memory accuracy is one row with Check now (the Activity Monitor field opens from "Calibrate to Activity Monitor"), and the definitions are one flat list in Memory, Temperatures and Other, each with a short line and the longer text as a hover tooltip.
- Settings: Help ends with the version, the license, "Lanes on GitHub" and "Report a problem". A link only opens when you click it, and it opens your browser; Lanes itself makes no request, so turning updates off still means no outside connection.
- Panel: the width follows the screen (300 to 380 pt) and the height is limited to the visible screen, scrolling when the content is taller.
- Settings: the updates block is lighter. One short line says Lanes only contacts GitHub to look for new versions, and "What does this send?" opens the full privacy text on demand. The switch and the version with Check now sit closer together, and the extra "checks are off" line is gone because the short line and "Off" already say it.
- Updates: turning off "Check for updates automatically" now means no outside connection at all. The timers are removed, there is no check at launch, a check or download in progress is cancelled, and Check now and Install are unavailable. Settings shows a short plain note about what the check contacts and sends. The request also sends a fixed language header so the Mac's language list is not sent.
- Updates: a copy built with `LANES_NO_UPDATES=1 scripts/make-app.sh`, or started with `LANES_DISABLE_UPDATES=1`, can never go online. Documented in the README.
- Updates: Lanes checks GitHub Releases once a day (and shortly after launch) for a newer version, only when the panel is closed. When there is one, the panel shows "Update available: vX.Y.Z" with Install and Release notes. Install downloads the release zip, checks its SHA-256 and code signature, replaces Lanes.app and reopens it. Turn the check off in Settings under "Check for updates automatically". The only request is to the public GitHub API with the User-Agent "Lanes-updater": no account, token or identifying data.
- Releases: scripts/release.sh now also writes Lanes-<version>.zip.sha256. Upload it with the zip, because the updater refuses a release without a checksum.
- Menu bar: VoiceOver now reads the icon as words, for example "Lanes, CPU 23 percent, Memory 14.2 GB".
- Spacing and corners: one padding (10) and one card corner radius (10) everywhere, with 6 for boxes and 4 for charts, kept in a new Theme.swift.
- Text: group titles (Display, General, Busiest apps, Most memory, power groups) are sentence case instead of all caps. The smallest text is now 11 pt (was 9 to 10 pt), and faint tertiary text is secondary.
- Settings: warnings use normal text with a colored icon instead of orange text. The "Open" button says "Open Input Monitoring settings". A Start at login failure shows a plain sentence with a next step.
- Settings: the icon on/off buttons are 28 by 24 pt, with a light accent fill and a thin edge when on and a faint hairline when off, so state is not color only.
- Settings: every switch and segmented control now has a name for VoiceOver.
- Memory pressure and low battery (20% or less) now show a "!" in the menu bar and a text label on the tile ("Low" on Batteries), not only a color.
- Tiles and rows that open a page now show hover and pressed feedback.
- The Temperatures list now shows only temperature sensors. Fans (rpm), power (W), voltage (V) and current (A) readings moved to the Power page, under "Show all power readings", grouped by unit.
- CPU, GPU, Temperatures and Power pages show their sensors right away. Before, the GPU sensors and the sensor lists waited a full second after opening, and the first open also scanned about 2000 SMC keys (about 110 ms). Sensor discovery now runs once in the background at launch.

## 2.0.0 (2026-11-15): new interface

Version 2.0 redesigns the panel and adds temperatures, per-core details and a simpler Settings screen.

New interface
- The panel is a grid of tiles (CPU, GPU, Memory, Power, Drives, Disk), each with one big number, a short caption and a small graph. Average temperature, batteries and the rest are tiles in the same grid (or one compact row each: Settings, Panel, Rows), in one order everywhere: CPU, GPU, Memory, Disk, Network, Drives, Avg temp, Power, Batteries. About half the height of the old panel.
- Click the CPU, GPU or Memory tile for its full page. The other tiles show everything there is on the tile itself.
- Graphs zoom to their own recent range with 10% headroom, so they always show detail and a spike never looks like it hits the maximum.
- Read and write arrows on the drive tiles match the menu bar: blue down, orange up.
- Settings is simpler: icon buttons for what shows in the menu bar and the panel, grouped Display and General sections, one `Off | °C | °F` control, and a separate page for the chip choice and definitions.

More in this release
- Network: download and upload for the connections in use (Wi-Fi, Ethernet; idle ones are hidden), with a tile, a page with a graph per connection, and a menu bar cell.
- Drives show free space on the tile, and a red "SMART" warning if macOS reports a drive failing.
- Batteries: the Mac's own battery on laptops and connected Bluetooth devices (AirPods, mouse, keyboard) in one strip with an arrow; click it for a page with a bar for every part (left, right, case).
- Busiest apps by CPU on the CPU page and by memory on the Memory page (read only while that page is open): readable names, helper processes added to their app, the app icon and a bar; CPU is a share of the whole chip, so it never passes 100%.
- Sensors page (click the Avg temp tile): CPU, GPU, memory and SSD temperatures, the chip sensors as one line (average and highest), fans and power, with every reading one click away; and a warning when macOS is throttling. The Power tile opens a Power page: the draw over time, as a table: system, CPU, GPU, ports, fan and everything else.
- Menu bar: Names or Icons, with red temperatures and steady widths so the bar does not bounce. The Display settings are three rows: Temperatures, Panel (Grid or Rows) and Menu bar.
- Graph hover: hover a graph on a page to see the exact value and how long ago.
- Settings: type what Activity Monitor shows and "Calibrate" corrects Memory used for that Mac (Reset undoes it). Batteries also reads Bluetooth LE keyboards such as the Logitech MX Keys and Logitech mice on a USB receiver (HID++) while the Batteries item is on; macOS may ask for Bluetooth or input access once.
- Settings: "Check accuracy" compares the memory numbers with vm_stat; the GPU tile shows the GPU core count; Memory page shows compressed memory over time.

New features
- Temperatures (CPU, GPU, SSD, and memory where the chip has a sensor), in °C or °F, plus fan speed and an average, read without admin rights. Sensor tables for M1 to M6 with an automatic chip choice.
- Cores: the CPU page shows one card per core class (Super, Performance, Efficiency) with its temperature and a small box with its own last-minute graph for every core. The GPU page shows Device, Renderer and Tiler load, GPU power, GPU memory, and a graph for each GPU temperature sensor. Per-class temperatures are checked on the M6 only.
- Definitions of the memory terms and of cores in Settings.
- `powermon --temps` lists every temperature sensor a Mac exposes, and `powermon --cluster-probe` finds which sensors belong to which core class.

Fixes
- Memory Used no longer reads about 0.5 GB low when macOS has pre-loaded (speculative) pages. It matches `vm_stat` within 0.1% again.

Also in this release
- Memory Used matches Activity Monitor's definition (was 4.8% low).
- Displayed CPU and drive speeds are averaged over a 5 s window like Activity Monitor; charts keep 1 s samples.
- `lanes-verify` checks Lanes against vm_stat, top and iostat and fails above 1% error.
- Idle footprint about 14 MB and about 0.6% CPU at a 5 second update interval (sampling on a utility queue, panel freed when closed).

## 0.3.0 (2026-11-05)

First public release.

- Menu bar icon showing memory and external drive read/write speed.
- Panel with memory breakdown, per-drive charts, optional internal disk, power, CPU, GPU.
- Settings for menu bar and panel contents, update interval, start at login.
- Idle footprint about 14 MB and 0.2% CPU.
