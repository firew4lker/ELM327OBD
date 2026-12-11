<p align="center">
  <img src="docs/images/icon.png" width="96" alt="ELM327 OBD icon">
</p>

<h1 align="center">ELM327 OBD</h1>

<p align="center">
  OBD-II diagnostics for ELM327 adapters on Linux, Windows, macOS and Android.<br>
  Read and clear trouble codes, check readiness, and watch live data on up to 12 charts or gauges.
</p>

<p align="center">
  <img src="docs/images/hero.png" alt="Dashboard with 11 live charts of engine data" width="900">
</p>

## Features

- **Connects to any ELM327 adapter:** Wi-Fi, USB, Bluetooth Classic and Bluetooth LE, including cheap clones. Reconnects automatically if the link drops.
- **Trouble codes:** stored, pending and permanent codes with plain-language descriptions, the control unit that reported each, and the freeze frame. Clearing codes asks first and explains what it resets.
- **Readiness monitors:** since codes were cleared and for this drive cycle, petrol and diesel, with an "inspection ready?" summary.
- **Vehicle information:** VIN with manufacturer, country and model year; calibration IDs; ECU names; supported values per control unit.
- **Live data dashboard:** up to 12 charts, each with up to 6 values. Double-click a chart for full screen. Crosshair synced across charts, warning limits, pause and scroll back, saved layouts.
- **Gauges:** any dashboard slot can be a dial with warning zones and a peak marker.
- **Calculated values:** formulas over other values, e.g. fuel consumption from air flow and speed, or boost from manifold and barometric pressure. Five built in, add your own.
- **Fast polling:** up to 6 values per request with priorities; 30+ requests per second on a typical Wi-Fi adapter.
- **Record and replay drives** (CSV), and **export a printable diagnostic report** (HTML, prints to PDF).
- Metric or imperial units, light and dark theme, keyboard shortcuts, phone layout.
- **Built-in demo car**, so you can try everything without an adapter.

## Screenshots

| | |
|---|---|
| ![Status page: check engine light, readiness summary and vehicle status](docs/images/status.png) | ![Trouble codes with descriptions and freeze frame](docs/images/codes.png) |
| **Status:** check-engine light, code counts, readiness, key values | **Codes:** descriptions, control unit, freeze frame |
| ![Readiness monitors since clear and this drive cycle](docs/images/readiness.png) | ![Vehicle info: VIN decode and control units](docs/images/vehicle.png) |
| **Readiness:** since clear and this drive cycle | **Vehicle:** VIN decode, calibration IDs, control units |
| ![Gauges layout: RPM, speed, coolant, boost, consumption, voltage](docs/images/gauges.png) | ![A chart in full screen](docs/images/fullscreen.png) |
| **Gauges** with warning zones and peak marker | **Full screen:** double-click any chart |
| ![Live page with value tiles and sparklines](docs/images/live.png) | ![Dashboard in the light theme](docs/images/light.png) |
| **Live:** tiles with min/avg/max and update rate | **Light theme** |
| ![Replaying a recorded drive on the dashboard](docs/images/replay.png) | ![Printable diagnostic report](docs/images/report.png) |
| **Replay** a recorded drive | **Report:** HTML, prints to PDF |

<p align="center">
  <img src="docs/images/phone.png" alt="Phone layout: status page and gauges" width="560"><br>
  <em>Phone layout (Android)</em>
</p>

Everything in detail: **[User guide](docs/USER_GUIDE.md)**.

## Install

| Platform | File | How |
|---|---|---|
| Linux (any) | `elm327obd-<version>-x86_64.AppImage` | `chmod +x` and run. Without FUSE add `--appimage-extract-and-run`. |
| Linux (any) | `elm327obd-<version>-linux-x64.run` | One file: `chmod +x` and run; unpacks to `~/.cache` on first start. |
| Linux (any) | `elm327obd-<version>-linux-x64.tar.gz` | Unpack and run `./install.sh` (installs to `~/.local`, adds a menu entry). |
| Arch Linux | `elm327obd-<version>-1-x86_64.pkg.tar.zst` | `sudo pacman -U elm327obd-*.pkg.tar.zst` |
| Android 7+ | `elm327obd-<version>-arm64-v8a.apk` | Install the APK. |
| Windows 10/11 | `elm327obd-<version>-windows-x64-setup.exe` or `.zip` | Run the installer, or unzip anywhere and run `elm327obd.exe`. |
| macOS | `elm327obd-<version>-macos.zip` | Unzip; right-click → Open the first time (not signed). |

Every push builds all of these except the Arch package with GitHub Actions: open the **Actions** tab, pick the latest **Build** run and download them under **Artifacts**. To build them yourself, see **[Development](docs/DEVELOPMENT.md)**.

Linux builds need GTK 3 and glibc 2.34 or newer (Ubuntu 22.04+, Debian 12+, Fedora 35+, current Arch). Bluetooth Classic adapters connect directly from the app on Linux and Android, without pairing. For USB adapters (or `rfcomm` ports) on Linux, join the serial group and log in again: `sudo usermod -aG uucp $USER` on Arch, `dialout` on Debian, Ubuntu and Fedora.

## Quick start

1. Start the app. On **Connection**, pick **Demo (simulated car)** and press **Connect** to look around without a car.
2. With a real adapter: plug it into the OBD-II port (under the dashboard, driver's side), turn the ignition on, choose the connection type and connect.
3. **Status** shows the check-engine light and readiness at a glance, **Codes** lists trouble codes, and **Dashboard** and **Live** show live data after you press **Start**.

<p align="center">
  <img src="docs/images/connection.png" alt="Connection page" width="700">
</p>

## Supported adapters and cars

Any ELM327-compatible adapter: genuine ELM327, OBDLink, Vgate iCar, Veepeak, Konnwei and the many "v1.5"/"v2.1" clones. Bluetooth LE adapters are found by scanning and their serial service is detected automatically.

Cars with OBD-II (USA 1996+), EOBD (EU petrol 2001+, diesel 2004+) or JOBD, over CAN, KWP2000, ISO 9141 or J1850.

The app uses only standard OBD-II services. It does no manufacturer-specific coding or programming, and the only thing it ever changes in the car is clearing trouble codes when you ask.

## Status

Version 0.8.0. Tested with the built-in demo car, a TCP emulator, the Android emulator and an Android 16 phone. **Not yet tested with a real car and adapter**: reports from real hardware are very welcome in Issues.

## License

ELM327 OBD is free software, licensed under the [GNU General Public License v3.0 or later](LICENSE). You may use, study, share and modify it; if you distribute it or a modified version, you must do so under the same license, with the source code.

Third-party components keep their own licenses (Settings → Open-source licenses in the app, and `third_party/`).
