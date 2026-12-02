# Lanes

[![build](https://github.com/jonathanbrantner/lanes/actions/workflows/build.yml/badge.svg)](https://github.com/jonathanbrantner/lanes/actions/workflows/build.yml)
[![latest release](https://img.shields.io/github/v/release/jonathanbrantner/lanes)](https://github.com/jonathanbrantner/lanes/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey)
![license: MIT](https://img.shields.io/badge/license-MIT-blue)

A tiny macOS menu bar monitor for memory, CPU, GPU, temperatures and external SSD speed.

**Version 2.0: a new interface.** The panel is now a grid of tiles with a small graph each, the CPU,
GPU and Memory tiles open into full pages, and Lanes can show temperatures, fan speed and the load
of every CPU core. Settings is simpler too. See the [changelog](CHANGELOG.md#200-unreleased-new-interface).

Lanes shows how much memory is in use and how fast your external drives are reading and
writing, right in the menu bar. Click it for a panel of tiles, one per item; click the CPU, GPU or
Memory tile for its full page. It uses about 14 MB of memory and under 1% CPU while idle.

<p align="center">
  <img src="docs/menubar.png" width="310" alt="Lanes in the menu bar: memory and external drive read/write speed"><br>
  <img src="docs/panel.png" width="340" alt="The Lanes panel: tiles for CPU, GPU, memory, power, external drives and the internal disk, with average temperature and fan speed underneath"> <img src="docs/panel-cpu.png" width="340" alt="The CPU page: one card per core class with its temperature, and a small graph for every core"> <img src="docs/panel-gpu.png" width="340" alt="The GPU page: Device, Renderer and Tiler load, and a graph for each of the GPU temperature sensors">
</p>

Pictures are rendered by the app from demo data (`scripts/make-screenshots.sh`).

## Why

Most menu bar monitors show the internal disk. If you work off an external SSD, that is
the drive you want to watch. Lanes shows each external drive by its volume name, with
separate read and write speeds, and stays out of the way.

## Features

- External drives by volume name ("Work SSD", not "M.2 P320 512GB"), with read and write
  MB/s and a small graph. Drives appear and disappear as you plug them in.
- Memory as Activity Monitor counts it (app, wired, compressed), with the menu bar value
  turning amber or red when macOS reports memory pressure. Cached files and swap listed.
- Optional: internal disk I/O, whole-system power in watts, CPU and GPU usage, and
  temperatures (CPU, GPU, SSD) in °C or °F, with fan speed on Macs that have a fan. It also shows network speed,
  drive free space and health, Bluetooth and laptop batteries, the busiest apps, and a page with every sensor the Mac offers.
- Optional core details: the load of every CPU core with its own graph, grouped as Super,
  Performance and Efficiency cores with one temperature per group, and the GPU's Renderer and
  Tiler load, power, memory and separate temperature sensors. macOS does not report per-core temperatures or per-GPU-core load, so Lanes
  shows what it does report and never guesses.
- Settings for what shows in the menu bar and in the panel, the update interval
  (1, 2 or 5 seconds), and start at login.
- Light: one low-priority sampler thread, one kernel call per reading, nothing drawn while
  the panel is closed. No helper tool, no admin rights. The only network use is the optional update check (see Updates), which you can switch off.

## Install

### Download

1. Get the latest `Lanes-<version>.zip` from [Releases](https://github.com/jonathanbrantner/lanes/releases/latest).
2. Unzip and move `Lanes.app` to your Applications folder.
3. The first time, right-click `Lanes.app` and choose **Open**, then **Open** again.
   macOS shows this warning because the app is not notarized (that needs a paid Apple
   developer account). After the first launch it opens normally.

Lanes lives in the menu bar and has no Dock icon. Quit it from its panel.

### Build from source

Needs Xcode 15 or newer (for the Swift toolchain).

```sh
git clone https://github.com/jonathanbrantner/lanes.git
cd lanes
scripts/install.sh
```

This builds a release binary, wraps it in `Lanes.app` with a generated icon, signs it for
your Mac and copies it to `/Applications`. Then open Lanes like any other app.

## Updates

Update checks are off until you turn them on (Settings, General, "Check for updates automatically"). Once on, Lanes looks for a newer release on GitHub shortly after launch and then about once a day, only
while its panel is closed. If there is one, the panel shows "Update available" with **Install**
and **Release notes**.

In Settings the short version is "Lanes only contacts GitHub to look for new versions. Turn this off
for no connection at all." Press "What does this send?" there for the full text, which says the same
as the list below.

What you should know about that check:

- Lanes goes online only to ask GitHub if a newer version exists. It contacts GitHub's release
  address and nothing else. (Installing downloads the zip from GitHub too.)
- The request says "Lanes-updater" as its name and nothing else: no account, no token, no cookies,
  no identifiers, no usage data, nothing about you or your Mac. GitHub sees the normal network
  address any website sees. Lanes sends no information to any other server or anywhere else.
- Nothing is installed until you press **Install**.
- It is off by default. Turn it on or off in Settings, General (the switch in its header). When it is off, Lanes makes no outside
  connection at all: no timer, no check at launch, and a check or download that is running is
  cancelled.

Settings > Help also has "Lanes on GitHub" and "Report a problem" links. They do nothing until you
click one, and then your browser opens the page. Lanes itself makes no request for them, so they do
not change the rule above: with the switch off, Lanes makes no outside connection.

To make sure a copy can never go online, build it with `LANES_NO_UPDATES=1 scripts/make-app.sh`
(it adds the Info.plist key `LanesDisableUpdates`), or start Lanes with the environment variable
`LANES_DISABLE_UPDATES=1`. Settings then shows updates as switched off and cannot turn them on.

Install downloads the release zip over HTTPS and checks its SHA-256 (published with the release),
the code signature (`codesign --verify --deep --strict`), the bundle identifier and the Team ID
against the running app. Only then does a small helper script wait for Lanes to quit, replace
`Lanes.app` and open it again. If anything fails, the old copy stays. A copy built from source
signs with your own certificate, so it will not install the public release: update it with
`git pull` and `scripts/install.sh`. The public releases are signed ad hoc, so for them the check
proves the download is intact and unchanged, not who made it. Keep an eye on the release page.

## Requirements

- macOS only, on an Apple Silicon Mac (M1 or later), macOS 14 or newer. No Intel Macs.
- Power, temperature and fan readings come from Apple-private interfaces (SMC, IOReport and IOHID) that can change
  between macOS versions. When a reading is not available, Lanes hides that row instead of
  showing a made-up number. CPU, memory and Neural Engine power are not shown because they
  are not exposed without admin rights.
- Temperature sensors are named differently on every chip generation. Lanes has a sensor table
  for M1, M2, M3, M4, M5 and M6 (taken from the open-source Stats app's sensor list, and checked
  on an M6 only). It picks yours automatically; if temperatures are missing, choose your chip in
  Settings. Newer chips fall back to "Other / newer", which scans for sensors.

## How it works

Drive speeds come from the byte counters IOKit keeps for every block device; Lanes reads
them once per tick and takes the difference. Drives are discovered through DiskArbitration
events, so nothing is scanned while nothing changes. Memory and CPU come from `host_statistics`.
Everything runs on one utility-priority queue, which macOS schedules on the efficiency cores,
and the menu bar icon is only redrawn when a number actually changes.

Two command line tools are included for checking the readings:

```sh
swift run drivemon            # read/write MB/s per external drive, once a second
swift run drivemon --internal # include the internal disk
swift run powermon            # every power reading this Mac exposes
```

## Accuracy

Lanes is meant to agree with Activity Monitor, not just be close. "Memory Used" follows
Activity Monitor's definition (physical memory minus free minus file-backed cache, verified
against it to 0.03%), and the displayed CPU and drive figures are averaged over the same
5 second window Activity Monitor uses, so the two agree to within a point. You can check on
your own Mac:

```sh
swift run lanes-verify 10     # 10 s window; copy a large file meanwhile to exercise the disks
```

It samples Lanes' own collectors and, over the same window, `vm_stat`, `top` and `iostat`,
then prints each value next to its reference with the error. It exits non-zero if anything
is off by more than 1%. GPU and power have no root-free reference; `sudo powermetrics` is the
only cross-check for those.

## Uninstall

Quit Lanes from its panel, delete `Lanes.app` from Applications, and optionally remove the
settings with `defaults delete app.lanes.menubar`.

## Lanes and Stats

[Stats](https://github.com/exelban/stats) is a far more complete monitor and the right
choice if you want sensors, fans, network and widgets. Lanes exists for one job, external
drive speed, with the smallest footprint I could manage.

## License

MIT. See [LICENSE](LICENSE).
