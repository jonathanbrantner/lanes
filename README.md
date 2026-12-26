# Lanes

[![build](https://github.com/jonathanbrantner/lanes/actions/workflows/build.yml/badge.svg)](https://github.com/jonathanbrantner/lanes/actions/workflows/build.yml)
[![latest release](https://img.shields.io/github/v/release/jonathanbrantner/lanes)](https://github.com/jonathanbrantner/lanes/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey)
![license: MIT](https://img.shields.io/badge/license-MIT-blue)

A tiny Mac menu bar monitor for your computer's resources. It shows memory, CPU, GPU, temperatures,
network and the speed of your external SSDs, using about 14 MB of memory and under 1% CPU.

<p align="center">
  <img src="docs/menubar.png" width="310" alt="Lanes in the menu bar: memory and external drive read/write speed"><br>
  <img src="docs/panel.png" width="300" alt="The Lanes panel: a grid of tiles with a small graph each"> <img src="docs/panel-cpu.png" width="300" alt="The CPU page: one card per core class, with a graph for every core and the busiest apps"> <img src="docs/panel-gpu.png" width="300" alt="The GPU page: Device, Renderer and Tiler load, power, memory and temperature sensors">
</p>

Pictures are rendered from demo data (`scripts/make-screenshots.sh`).

## Why

Most menu bar monitors show the internal disk. If you work off an external SSD, that is the drive
you want to watch. Lanes lists each external drive by its volume name, with separate read and write
speeds.

## Features

- External drives by volume name, with read and write MB/s, free space and health.
- Memory the way Activity Monitor counts it. The menu bar value turns amber or red under memory pressure.
- CPU and GPU load, temperatures (°C or °F) and fan speed. Click a tile for the full page: every
  CPU core grouped by type, GPU load and sensors, and the busiest apps.
- Network speed, power in watts, Bluetooth and laptop batteries, and a page with every sensor your Mac offers.
- Choose what shows in the menu bar and the panel, the update interval and start at login.
- No helper tool and no admin rights. Where macOS does not report a reading, Lanes hides it
  instead of guessing.

## Install

### Download

1. Get `Lanes-<version>.zip` from [Releases](https://github.com/jonathanbrantner/lanes/releases/latest).
2. Unzip it and move `Lanes.app` to Applications.
3. Open `Lanes.app`. macOS blocks it the first time. Click **Done**, then go to System Settings,
   Privacy & Security, scroll down and press **Open Anyway**. On macOS 14, right-click the app,
   choose **Open**, then **Open** again instead.

The download is not notarized (that needs a paid Apple developer account), so macOS warns you the
first time. Some Macs go further and block it as malware. If that happens to you, install the
one-line way below. Nothing in Lanes is hidden: the code is all in this repository.

Lanes has no Dock icon. Quit it from its panel.

### Build it yourself (one line)

Paste this into Terminal. It downloads the code, builds Lanes on your Mac, installs it to
`/Applications`, opens it and deletes the temporary files:

```sh
d=$(mktemp -d) && git clone --depth 1 https://github.com/jonathanbrantner/lanes.git "$d" && "$d/scripts/install.sh"; rm -rf "$d"
```

A copy built on your own Mac is never blocked by macOS. If Apple's developer tools are missing,
macOS offers to install them (free, a few minutes); run the line again afterwards. Run it again
any time to update.

## Troubleshooting

**"The application cannot be opened for an unexpected reason" (Launch failed, error 163).** The
build succeeded but macOS refuses to start the app signed with your Apple Development certificate.
Build it with an ad hoc signature instead:

```sh
d=$(mktemp -d) && git clone --depth 1 https://github.com/jonathanbrantner/lanes.git "$d" && LANES_SIGN_IDENTITY=- "$d/scripts/install.sh"; rm -rf "$d"
```

The only cost is that macOS forgets the permissions you granted (Bluetooth, Input Monitoring) after
each rebuild, so you grant them again.

**"Lanes would like to receive keystrokes from any application."** This is Input Monitoring. Lanes
asks for it only to read the battery of Logitech mice and keyboards that use a Logitech USB receiver
(Unifying or Bolt). Reading the receiver counts as Input Monitoring to macOS. Lanes does not record
or send keystrokes. If you have no Logitech receiver, or do not want that readout, click **Deny**;
everything else keeps working. To allow it later, turn Lanes on in System Settings, Privacy &
Security, Input Monitoring.

## Updates

Update checks are off by default, so a new install makes no network connection. If you turn them on
(Settings, General), Lanes asks GitHub once a day whether a newer release exists. It sends only the
name "Lanes-updater", nothing about you or your Mac. Nothing installs until you press **Install**.
Then Lanes downloads the zip, checks its SHA-256 and code signature, and swaps itself in. If a check
fails, the old copy stays. If you also turn on **Install updates automatically** (off by default), Lanes
does this by itself after a background check, while the panel is closed.

Public releases are signed ad hoc, so these checks prove the download is intact, not who made it.
Copies you built yourself update by running the one-line install again. To make a build that can
never go online, use `LANES_NO_UPDATES=1 scripts/make-app.sh`, or start Lanes with `LANES_DISABLE_UPDATES=1`.

## Requirements

- An Apple Silicon Mac (M1 or later) on macOS 14 or newer. No Intel Macs.
- Power, temperature and fan readings come from Apple-private interfaces that can change between
  macOS versions. CPU and Neural Engine power cannot be read without admin rights, so the CPU figure on the Power
  page is an estimate (processor package minus GPU).
- Temperature sensors are named differently on each chip. Lanes has tables for M1 to M6 (from the
  open-source [Stats](https://github.com/exelban/stats) sensor list, checked on an M6 only) and
  picks yours automatically. If temperatures are missing, choose your chip in Settings.

## How it works and accuracy

Drive speeds come from the byte counters IOKit keeps for every block device. Drives are found
through DiskArbitration events, so nothing is scanned while nothing changes. Memory and CPU come
from `host_statistics`. Everything runs on one low-priority queue, and nothing is drawn while the
panel is closed.

Lanes is meant to agree with Activity Monitor. Check it on your own Mac:

```sh
swift run lanes-verify 10   # 10 s window; copy a large file meanwhile to exercise the disks
```

It compares Lanes' readings with `vm_stat`, `top` and `iostat` and fails if anything is off by more
than 1%. Two more tools, `drivemon` and `powermon`, print raw drive and power readings.

## Uninstall

Quit Lanes, delete `Lanes.app`, and optionally run `defaults delete app.lanes.menubar`.

## Lanes and Stats

[Stats](https://github.com/exelban/stats) is a far more complete monitor. Lanes exists for one job,
external drive speed, with the smallest footprint I could manage.

## License

MIT. See [LICENSE](LICENSE). The temperature sensor tables come from Stats, see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
