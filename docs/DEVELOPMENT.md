# Development

Build, test and package ELM327 OBD, plus the design notes per milestone. The design document is [PLAN.md](../PLAN.md); the user guide is [USER_GUIDE.md](USER_GUIDE.md).

## Project layout

- `packages/obd_core/`: pure Dart (no Flutter): ELM327 driver, transports (TCP, emulator), OBD-II parsing and decoders, live-data poller and store, recording/replay, calculated values, and the ELM327 emulator. Tests in `packages/obd_core/test/`.
- `lib/`: the Flutter app: `platform/` (serial, Bluetooth LE, Android transports, files), `state/` (controllers), `ui/` (pages), `report/`.
- `third_party/flutter_libserialport/`: vendored desktop serial plugin (see its `VENDORED.md`).
- `tool/`: `package.sh` (release packages), `make_icons.sh`, `windows/` (Windows build scripts).
- `packaging/`: Arch `PKGBUILD`, AppImage files. `linux/packaging/`: desktop entry, icon, installer, single-file header.
- `.github/workflows/build.yml`: CI: tests, then Linux, Android, Windows and macOS packages.


## What was built, by milestone

**M1, core link**
- `packages/obd_core`: pure Dart, no Flutter
  - `Elm327` driver: one command in flight, `>` prompt framing, echo/`SEARCHING...` stripping, error replies, timeouts, init sequence, clone detection.
  - Transports: TCP (Wi-Fi adapters) and an in-process emulator. Serial lives in the app (`lib/platform/serial_transport.dart`), since it needs a native plugin.
  - `Elm327Emulator`: a simulated CAN car with 2 ECUs, live PIDs, DTCs, freeze frame, readiness and VIN.
- App: Connection page (Demo / Wi-Fi / Serial, protocol choice, adapter info) and a Terminal page (raw commands, history with ↑/↓, quick commands, copy log).

**M2, diagnostics**
- `ObdResponseParser`: CAN 11/29-bit with ISO-TP multi-frame reassembly, headers on or off, legacy J1850/ISO 9141/KWP frames, negative responses.
- `ObdClient`: supported PIDs per ECU, status (MIL, code count, readiness, distances/times since clear), stored/pending/permanent DTCs, Mode 04 clear (detects ECU refusal), freeze frame, Mode 09 VIN / calibration IDs / CVNs / ECU names.
- Decoders: DTC descriptions (generic SAE codes plus pattern rules), Mode 01 PID table, readiness monitors (petrol and diesel), offline VIN decode (manufacturer, country, model year, check digit).
- App pages: **Status**, **Codes** (with clear-codes confirmation, freeze frame, copy report), **Readiness** (since clear and this drive cycle), **Vehicle**. Connecting jumps to Status and reads everything automatically.

**M3, live data**
- `DataStore`: ring buffer per PID (30 min at 20 Hz), monotonic timestamps, min/max/mean and rate queries.
- `PidPoller`: de-duplicates PIDs across subscribers (charts), three priorities (every cycle / every 2nd / every 8th), up to 6 PIDs per CAN request, the response-count hint (`010C1`) for single-frame answers, and automatic fallbacks when an ECU rejects multi-PID requests or a clone rejects the hint. PIDs that never answer are dropped (and can be retried). Adapter error replies don't stop polling; a lost link does.
- Measured: single PID over TCP to an adapter with 30 ms latency = 32 Hz (target was 10 Hz).
- App: **Live** page with value tiles, min/avg/max over 60 s, per-PID rate, sparklines, priority per PID, PID picker (shows only supported PIDs), request statistics.

**M4, dashboard**
- Up to 12 charts in a grid (1×1 to 4×3), each with up to 6 PIDs. Real units on a left and an optional right axis (each automatic or fixed min/max), or normalized 0-100 % for mixed units (real values in legend and cursor).
- **Double-click a chart for full screen; double-click or Esc to go back.** Keys 1-9 open chart n full screen; Space freezes the view (data keeps recording) and dragging a chart then scrolls back in time; the mouse wheel zooms the time window.
- Crosshair cursor synced across charts (toggle), legend with values at the cursor, click a legend entry to hide a PID, warning thresholds (dashed line, red border, icon), drag charts by their handle to rearrange.
- Layouts: Default (4×3, matching the mockup), Fuel trims, Warm-up; new/duplicate/rename/delete; saved automatically.
- Only the visible page's PIDs are polled (Dashboard or Live), so hidden charts don't slow the visible ones.
- Phones: one column of charts, bottom bar with Status, Codes, Dashboard, Live and More.
- Light, dark or follow-system theme (sun/moon button in the app bar; saved). Chart colors have a separately validated set per theme.

**M5, Bluetooth and Android**
- Bluetooth LE adapters on Android, Windows, macOS and Linux (`universal_ble`, BSD-3). Scan dialog lists likely OBD adapters first; the serial (UART) service is found automatically (FFF0, FFE0, 18F0, Nordic UART, Vgate, or any notify+write service). Tested: scanning on Linux. Not yet tested with a real BLE adapter.
- Android: Bluetooth Classic (SPP) through a small Kotlin channel in `MainActivity.kt`: in-app search (discovery broadcasts) and connect without pairing (insecure RFCOMM first for unpaired devices, secure first for paired ones, channel-1 fallbacks); USB OTG adapters via `usb_serial`; Bluetooth permissions; Wi-Fi adapters bind to the Wi-Fi network so Android doesn't route traffic over mobile data. Tested on the Android 17 emulator: demo mode, all pages, dashboard full screen (double-tap, Back to leave) and a Wi-Fi connection to the fake adapter on the PC (10.0.2.2:35000). Tested on a Xiaomi 2508CRN2BE (Android 16): demo mode, the Nearby devices permission prompts, the paired-device list (Classic) and BLE scanning. Not yet tested: connecting to a real Bluetooth, BLE or USB adapter.
- Android 7.0 or newer is required (Flutter's minimum).
- `third_party/flutter_libserialport`: the desktop serial plugin with its broken Android build removed (it uses `jcenter()`), wired in with `dependency_overrides`.
- Auto-reconnect (all transports): when a working link drops, retries after 2, 3, 5, 8 and 13 s and resumes live data. Can be turned off on the Connection page.
- `flutter_blue_plus` was rejected: since 2.x it needs a paid license for commercial use and sends build-time telemetry.

**M6, recording, replay and reports**
- Record live data to CSV (`time_s,pid,name,value,unit`, one value per line, with VIN/adapter/protocol in `#` header lines). Written about once a second, so a crash or dropped link loses almost nothing; a file cut off mid-line still loads. Record from the Logs page or the red dot on the Dashboard and Live toolbars.
- Replay a recording on the Dashboard and Live pages, without a connection: play/pause, scrub, 0.5×-8× speed.
- Logs page: list (date, length, values, PIDs, VIN), replay, share (Android) or show in folder (desktop), delete.
- Export report (Status and Codes pages): a self-contained HTML page with vehicle/VIN, check-engine status, all codes with descriptions, freeze frames, readiness and control units. Desktop opens it in the browser (Print → Save as PDF for a PDF); Android shares it.
- Files live in `~/Documents/ELM327 OBD/` (desktop) or `Android/data/com.example.elm327obd/files/` (Android), in `recordings/` and `reports/`.

**M7, polish and packaging**
- Settings page: theme, metric/imperial units (°F, mph, mi, psi, gal/h; data and recordings stay metric), connect on start, auto-reconnect, keep the phone screen on while connected (`wakelock_plus`), polling speed-ups, keyboard shortcuts, open-source licenses.
- Keyboard shortcuts: Ctrl+R/F5 read again, Ctrl+P start/stop live data, Ctrl+E export report, Ctrl+1-9 pages, Ctrl+, settings; on the Dashboard 1-9, Esc, Space.
- App icon (`assets/icon/app_icon.svg`, rendered for every platform by `tool/make_icons.sh`), Linux window icon.
- Release packages: `tool/package.sh` → `dist/`.

**Calculated values and gauges (0.8.0)**
- Calculated values: formulas over Mode 01 PIDs, e.g. `{10} * 3600 / (14.7 * 745)` (fuel flow from MAF). Own safe parser (`packages/obd_core/lib/src/calc/expression.dart`): `+ - * / ^`, parentheses, `min max abs sqrt round`; never executed as code. Built in: fuel flow, fuel consumption (L/100km, mpg in imperial), boost, total fuel trim B1, commanded AFR. Add your own in Settings → Calculated values (with live preview). They appear under "Calculated" in every PID picker, work on Live, charts and gauges, and are recorded. Watching one polls its inputs.
- Gauge tiles: any dashboard slot can be a gauge (chart editor → Gauge): 240° dial, red zones from the warn limits, peak mark, big readout, units and themes; double-click for full screen. New "Gauges" preset layout (RPM, speed, coolant, boost, consumption, voltage); existing users get it via the layout menu → Add built-in layouts.

## Packages in detail

**Linux, single file:** `elm327obd-<version>-linux-x64.run`. Make it executable and run it, nothing to install. The first run unpacks it to `~/.cache/elm327obd/` (well under a second); `--extract DIR` unpacks elsewhere, `--clean` removes the unpacked copy. Needs a desktop with GTK 3 and glibc 2.34 or newer (Ubuntu 22.04+, Debian 12+, Fedora 35+, RHEL 9+, any current Arch).

```bash
chmod +x elm327obd-0.8.0-linux-x64.run && ./elm327obd-0.8.0-linux-x64.run
```

**Arch Linux package:** `sudo pacman -U elm327obd-<version>-1-x86_64.pkg.tar.zst` installs to `/opt/elm327obd` with an `elm327obd` command, menu entry and icon; `sudo pacman -R elm327obd` removes it. Built by `tool/package.sh linux arch` (`packaging/arch/PKGBUILD` repackages the Linux release tarball).

**AppImage:** `elm327obd-<version>-x86_64.AppImage`: `chmod +x` and run it. Without FUSE, run it with `--appimage-extract-and-run`. Same system needs as the single-file build (GTK 3, glibc 2.34+). Built by `tool/package.sh appimage`, which assembles `build/appimage/ELM327_OBD.AppDir` and packs it with `appimagetool` (from PATH, e.g. `yay -S appimagetool-bin`, or `APPIMAGETOOL=/path/to/appimagetool-x86_64.AppImage`). appimagetool downloads the AppImage runtime from GitHub while building.

**Linux, installed by hand:** unpack `elm327obd-<version>-linux-x64.tar.gz` and run `./install.sh` (installs to `~/.local`, adds a menu entry; `./install.sh --uninstall` removes it).

**Android:** install the APK for your phone (`arm64-v8a` for almost all phones from the last ~8 years). Android 7.0 or newer.

**Windows / macOS:** must be built on those systems. `.github/workflows/build.yml` does it on GitHub Actions: push the project to GitHub (or run the workflow by hand) and download `elm327obd-<version>-windows-x64.zip` (portable: unzip anywhere, run `elm327obd.exe`) and `elm327obd-<version>-macos.zip` (unsigned `.app`: right-click → Open the first time) from the run's Artifacts. The same workflow runs all tests and also builds the Linux packages (tarball, `.run` and AppImage, on Ubuntu 22.04 with appimagetool downloaded during the run) and the Android APKs. The Arch package is built locally only (`tool/package.sh linux arch`). By hand: `flutter build windows --release` / `flutter build macos --release`.

## Build release packages

```bash
tool/package.sh            # Linux tarball and Android APKs into dist/
tool/package.sh linux      # only Linux (tarball and single-file .run)
tool/package.sh linux arch # plus the Arch package
tool/package.sh appimage   # AppImage (needs appimagetool)
tool/make_icons.sh         # after editing assets/icon/app_icon.svg
```

The Android release build is signed with the debug key, which is fine for installing directly but not for Google Play. For Play, create an upload key and set `signingConfig` in `android/app/build.gradle.kts`, and change `applicationId` from `com.example.elm327obd`. The ID is also part of the settings paths (Linux `~/.local/share/com.example.elm327obd/`, the macOS container, Android app storage; see the user guide, section 15), so changing it starts users with empty settings unless the old ones are migrated. The Windows path comes from `CompanyName`/`ProductName` in `windows/runner/Runner.rc`.

## First-time setup

```bash
flutter create --platforms=linux,windows,macos,android --project-name elm327obd --org com.example .
flutter pub get
(cd packages/obd_core && dart pub get)
```

`flutter create .` only adds the missing platform folders; it keeps the existing `lib/` and `test/`.

On Linux your user needs access to serial ports: `sudo usermod -aG uucp $USER` (Arch), then log out and back in.

## Run

```bash
flutter run -d linux
```

Android (phone with USB debugging on, or an emulator):

```bash
flutter run -d android
```

### Linux on Wayland

On KDE Plasma (Wayland), Flutter 3.50's native Wayland surface renders at half size and ignores window resizes. The runner ([linux/runner/main.cc](../linux/runner/main.cc)) therefore prefers X11 (XWayland) and falls back to Wayland. To try native Wayland again, e.g. after a Flutter upgrade:

```bash
GDK_BACKEND=wayland build/linux/x64/debug/bundle/elm327obd
```

### Debug switches

Debug builds read these environment variables, handy for development and screenshots:

```bash
ELM_DEMO=1 ELM_START_PAGE=live ELM_LIVE=1 build/linux/x64/debug/bundle/elm327obd
```

- `ELM_AUTOCONNECT=1`: connect with the saved connection settings.
- `ELM_DEMO=1`: connect to the demo car without changing the saved settings.
- `ELM_START_PAGE`: `status`, `codes`, `readiness`, `live`, `vehicle`, `connection` or `terminal`.
- `ELM_LIVE=1`: start live-data polling once connected.
- `ELM_MAXIMIZE=n`: show dashboard chart n (1-12) full screen.
- `ELM_THEME=light|dark|system`: theme for this session (not saved).
- `ELM_BLE_SCAN=1`: scan for Bluetooth LE devices for 8 s, print them and exit (no window).
- `ELM_BT_CLASSIC_SCAN=1`: list paired and nearby Bluetooth Classic devices and exit; with `ELM_BT_CONNECT=AA:BB:…` also try to connect (Linux).
- `ELM_DATA_DIR=dir`: keep recordings and reports in `dir` instead of Documents.
- `ELM_REPLAY=file.csv`: replay this recording at start-up.
- `ELM_LAYOUT=name`: select this dashboard layout.

Tip: `HOME=/tmp/somewhere` gives a run with fresh preferences that leaves yours alone.

## Tests

```bash
(cd packages/obd_core && dart test)
flutter test
```

## Fake Wi-Fi adapter

Start the emulator as a TCP server, then choose *Wi-Fi / TCP* → `127.0.0.1:35000` in the app:

```bash
(cd packages/obd_core && dart run bin/elm327_emulator.dart)
```

Options: `--port N`, `--clone` (v2.1 identity, rejects `ATAT2`/`AT@1`), `--ignition-off`.

## Bluetooth Classic on Linux

The app searches through BlueZ over D-Bus (`bluez` package) and connects with a kernel RFCOMM socket opened through libc FFI (`lib/platform/linux_rfcomm.dart`): no `rfcomm bind`, no root, no pairing. It tries channel 1, then 2 and 3 if refused. Blocking `connect()` and `read()` run in their own isolates.

Check it without a window: `ELM_BT_CLASSIC_SCAN=1` lists paired and nearby devices; add `ELM_BT_CONNECT=AA:BB:CC:DD:EE:FF` to also try connecting.

The serial-port route still works: `sudo rfcomm bind 0 AA:BB:CC:DD:EE:FF 1`, then `/dev/rfcomm0` in the Serial port list.

## Windows builds

Flutter can't cross-compile Windows from Linux. Either let CI build it, or on a Windows 10/11 machine (e.g. a VirtualBox VM with this folder shared as `\\VBoxSvr\elm327obd`):

```powershell
# once, as Administrator: Git, VS 2022 C++ Build Tools, Inno Setup, Flutter
powershell -ExecutionPolicy Bypass -File \\VBoxSvr\elm327obd\tool\windows\setup_build_env.ps1
# then, as a normal user: portable zip + installer into dist\
powershell -ExecutionPolicy Bypass -File \\VBoxSvr\elm327obd\tool\windows\build_windows.ps1
```

## Documentation screenshots

`docs/images/` was captured from the debug build on an invisible X display, so nothing pops up on your desktop:

```bash
Xvfb :99 -screen 0 1600x1000x24 &
HOME=/tmp/shots ELM_DEMO=1 ELM_START_PAGE=dashboard ELM_LIVE=1 DISPLAY=:99 GDK_BACKEND=x11 \
  build/linux/x64/debug/bundle/elm327obd &
sleep 30; import -display :99 -window "$(DISPLAY=:99 xdotool search --name '^ELM327 OBD$')" shot.png
```
