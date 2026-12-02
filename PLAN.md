# ELM327 OBD-II Diagnostic Tool — Plan

A desktop diagnostic tool for ELM327-based adapters (Bluetooth, Wi-Fi/TCP, USB/serial) with DTC handling, readiness monitors, vehicle info and a grid of up to 12 live multi-PID charts.

---

## 1. Technology stack (recommended)

Target: **one codebase for Linux, Windows, macOS and Android** → **Flutter (Dart)**. iOS is out of scope; Flutter would allow adding it later, limited to BLE and Wi-Fi adapters.

| Concern | Choice | Why |
|---|---|---|
| Framework | **Flutter 3.x / Dart 3** | Single UI + logic codebase for desktop and mobile; GPU-rendered, fast enough for 12 live charts |
| Charts | **Custom `CustomPainter` line chart** (own widget) | Full control over multi-axis, crosshair, decimation and 20 fps repaint. `fl_chart` is fine for prototyping but slows with many points; Syncfusion charts need a commercial licence above a revenue limit |
| State management | Plain `ChangeNotifier` controllers (M1); move to `riverpod` if state grows | Few moving parts so far; no extra dependency |
| Serial / USB (desktop) | `flutter_libserialport` | Linux/Windows/macOS |
| USB serial (Android) | `usb_serial` (USB OTG) | FTDI/CH340/CP210x/PL2303 adapters |
| Bluetooth LE | `universal_ble` (BSD-3; Android, Windows, macOS, Linux) | Many cheap "ELM327" adapters (Vgate iCar, OBDLink CX, clones) are BLE only. `flutter_blue_plus` 2.x was rejected: paid license for commercial use, build-time telemetry |
| Bluetooth Classic (SPP) | Android: own small Kotlin platform channel (RFCOMM, no third-party dependency). Desktop: pair in the OS, then open the **virtual serial port** it creates (Windows `COMx`, macOS `/dev/cu.*`, Linux `rfcomm bind` → `/dev/rfcomm0`), so it goes through the serial transport | No mature cross-desktop Flutter SPP plugin; the OS serial bridge is reliable |
| Wi-Fi | `dart:io` `Socket` (default `192.168.0.10:35000`) | Works on every platform |
| Storage | `shared_preferences`/JSON files for settings & layouts, CSV for logs, `path_provider` for locations | |
| Packaging | Linux AppImage/Flatpak, Windows MSIX/installer, macOS .dmg, Android APK/AAB (Play Store or sideload) | |

### Platform × transport matrix

| | Serial/USB | BT Classic | BLE | Wi-Fi |
|---|---|---|---|---|
| Linux | ✅ | ✅ (via `/dev/rfcomm*`) | ✅ | ✅ |
| Windows | ✅ | ✅ (via COM port) | ✅ | ✅ |
| macOS | ✅ | ✅ (via `/dev/cu.*`) | ✅ | ✅ |
| Android | ✅ (USB OTG) | ✅ | ✅ | ✅ |

Every transport works on every target platform.

### Responsive layout (desktop vs phone)
- **Desktop/tablet:** side navigation rail + 4 × 3 chart grid as in the mockup.
- **Phone portrait:** bottom navigation bar; the chart grid becomes 1 × N or 2 × N in a scrollable list (12 charts never fit on one phone screen). Double-tap = full screen still applies. In landscape, a 3 × 2 or 4 × 3 grid.
- On mobile, keep the screen awake while connected (`wakelock_plus`) and request Bluetooth permissions properly (Android 12+ `BLUETOOTH_SCAN`/`BLUETOOTH_CONNECT`; location permission on Android 11 and older). Android may stop polling when the screen is off, so run a **foreground service** with a notification during recording.

Alternative if you prefer desktop-first with a native toolkit: **Qt 6 / C++ (QML)**. It also targets all five platforms (QtSerialPort, QtBluetooth, QtGraphs), but development is slower and mobile UI work is harder than in Flutter.

---

## 2. Architecture

```
┌──────────────────────────── UI (Flutter) ─────────────────────────────┐
│ Connection │ Dashboard (chart grid) │ DTCs │ Readiness │ Vehicle info │
│ Freeze frame │ Terminal │ Log/Playback │ Settings                      │
└──────────────────────────────▲────────────────────────────────────────┘
                               │ Dart Streams / ChangeNotifier controllers
┌──────────────────────── Application services ─────────────────────────┐
│ ConnectionManager │ PidPoller (scheduler) │ DtcService │ InfoService   │
│ DataStore (ring buffers per PID) │ Logger/Recorder │ Player (replay)   │
└──────────────────────────────▲────────────────────────────────────────┘
┌──────────────────────── OBD-II layer ─────────────────────────────────┐
│ Mode 01/02/03/04/07/09/0A requests, ISO-TP multi-frame reassembly,     │
│ PID definitions + decoders, DTC decoding, multi-ECU (header) handling  │
└──────────────────────────────▲────────────────────────────────────────┘
┌──────────────────────── ELM327 driver ────────────────────────────────┐
│ Command queue (one in flight), '>' prompt framing, timeouts, init      │
│ sequence, error parsing (NO DATA, ?, CAN ERROR, BUS INIT…), clone quirks│
└──────────────────────────────▲────────────────────────────────────────┘
┌──────────────────────── Transport (abstract) ─────────────────────────┐
│ SerialTransport │ UsbSerial(Android) │ BtClassic(Android) │ Ble │ Tcp  │
│ ReplayTransport / EmulatorTransport (for development and demo)        │
└───────────────────────────────────────────────────────────────────────┘
```

The rules that keep it robust:
- **Exactly one command in flight.** The ELM327 is half-duplex. Every request goes through a single async queue with priorities (user actions such as "Read DTCs" go ahead of polling).
- **UI never touches I/O.** Services expose streams and the UI only renders.
- **Transport interface** is tiny: `open()`, `close()`, `write(Uint8List)`, `Stream<Uint8List> incoming`; the driver frames responses on the `>` prompt. Adding a transport touches nothing else.
- **Pure-Dart core.** Everything below the UI (driver, OBD layer, poller, data store) is plain Dart with no Flutter imports, so it is unit-testable with `dart test` and could also become a CLI tool.
- Only the transports are platform specific, picked at runtime via `Platform.isAndroid` / `isIOS` / etc.

---

## 3. Connection and ELM327 driver

### Connection dialog
- Transport type: **Serial/USB**, **Bluetooth Classic**, **Bluetooth LE**, **Wi-Fi**.
- Serial: port list (auto-refresh), baud rate (38400 default, plus 9600/115200/230400/500000), auto-detect baud option.
- BT Classic: scan/paired-device list, RFCOMM channel (default 1).
- BLE: scan, pick device, auto-detect the UART service (common pairs: `FFF0` with `FFF1`/`FFF2`, `FFE0` with `FFE1`, plus a manual UUID override).
- Wi-Fi: host and port (prefilled `192.168.0.10:35000`).
- Protocol: Auto (`ATSP0`) or a fixed choice 1–9 (faster connect when known).
- "Remember last connection" and auto-reconnect on drop.

### Init sequence
```
ATZ          reset (wait ~1 s; read version string, e.g. "ELM327 v1.5")
ATE0         echo off
ATL0         linefeeds off
ATS0         spaces off (less bytes → faster)
ATH1         headers on (needed to tell ECUs apart)
ATAT1        adaptive timing (ATAT2 if the adapter allows)
ATSP0        auto protocol (or the user's choice)
0100         forces protocol search; also returns supported PIDs 01-20
ATDPN        report detected protocol
ATRV         battery voltage
```
- Handle `SEARCHING...`, `NO DATA`, `UNABLE TO CONNECT`, `BUS INIT: ...ERROR`, `CAN ERROR`, `STOPPED`, `?`, `BUFFER FULL`.
- **Clone detection:** many "v1.5/v2.1" clones are fake and reject some AT commands. Try each optional command and keep going if it returns `?`, then record a capabilities profile for the session.
- Show adapter version, protocol, voltage and ECU count in the status bar.

---

## 4. Diagnostic features

### 4.1 Status / overview page
- **MIL (Check Engine) lamp** on/off, large indicator (from `0101` byte A bit 7).
- Number of stored DTCs (`0101` A & 0x7F).
- Ignition type (spark / compression) for readiness labelling.
- Distance travelled with MIL on (`0121`), distance since codes cleared (`0131`), warm-ups since clear (`0130`), time since clear (`014E`).
- Battery voltage (`ATRV`), protocol, adapter info.

### 4.2 Trouble codes
- **Stored** (Mode 03), **Pending** (Mode 07), **Permanent** (Mode 0A), each in its own tab or filter.
- Per code: `P0301`, description, type, **which ECU reported it** (from the header, e.g. 7E8 = engine, 7E9 = transmission).
- Built-in description DB for generic SAE J2012 codes (P0xxx, P2xxx, C0xxx, B0xxx, U0xxx). Manufacturer codes (P1xxx etc.) show "Manufacturer specific" plus a web-search link.
- **Freeze frame** (Mode 02) for the DTC that triggered it: frame shown as a PID/value table.
- **Clear DTCs** (Mode 04):
  - A confirmation dialog explains that clearing resets readiness monitors and freeze frame (bad before an inspection), and that the ignition should be ON with the engine OFF.
  - After clearing, codes are re-read automatically to verify.
- Export the report (DTCs, freeze frame, readiness, VIN, timestamp) to PDF/HTML/CSV.

### 4.3 Readiness monitors
- Since DTCs cleared (`0101` bytes B–D) and **this drive cycle** (`0141`).
- Table: Monitor | Supported | Complete. Use green/red/grey **plus icons/text**, not colour alone.
- The correct set for spark ignition (catalyst, heated cat, EVAP, secondary air, O2 sensor, O2 heater, EGR/VVT) vs. compression ignition (NMHC cat, NOx/SCR, boost, exhaust gas sensor, PM filter, EGR/VVT), plus continuous monitors (misfire, fuel system, components).
- An "inspection ready?" summary line (e.g. "2 monitors incomplete").

### 4.4 Vehicle information (Mode 09)
- **VIN** (`0902`, multi-frame) with a basic decode: WMI → manufacturer/country, model year (10th char), plant.
- Calibration IDs (`0904`), CVNs (`0906`), ECU name (`090A`), in-use performance counters (`0908`/`090B`) if supported.
- OBD standard (`011C`: OBD-II, EOBD, JOBD…), fuel type (`0151`).
- Supported-PID list per ECU (from the bitmaps `0100`, `0120`, `0140`, … `01C0`).

### 4.5 Mode 06 on-board test results (later)
- Raw test results with min/max limits and pass/fail. Useful for catching a misfire or catalyst problem before a DTC appears.

---

## 5. Live data dashboard (the mockup)

### 5.1 Layout
```
┌──────────────────────────────────────────────────────────────────────┐
│ [Connect] ● Connected CAN 11/500 12.6V │ Layout: [Default ▾] │ ⏺ ⏸ │ 14 Hz│
├──────────────────────────────────────────────────────────────────────┤
│ ┌────────┐ ┌────────┐ ┌────────┐ ┌────────┐                          │
│ │ RPM    │ │ Speed  │ │ Coolant│ │ STFT   │   4 × 3 grid             │
│ │ ~~~~~  │ │ ~~~~~  │ │ ~~~~~  │ │ LTFT   │   (up to 12 charts)      │
│ └────────┘ └────────┘ └────────┘ └────────┘                          │
│ ┌────────┐ ┌────────┐ ┌────────┐ ┌────────┐                          │
│ │  ...   │ │  ...   │ │  ...   │ │  + Add │  ← empty slot            │
│ └────────┘ └────────┘ └────────┘ └────────┘                          │
│ ┌────────┐ ┌────────┐ ┌────────┐ ┌────────┐                          │
│ └────────┘ └────────┘ └────────┘ └────────┘                          │
└──────────────────────────────────────────────────────────────────────┘
```
- **1–12 charts.** The grid adapts to the count (1→1×1, 2→2×1, 4→2×2, 6→3×2, 9→3×3, 12→4×3), or the user fixes rows × columns.
- **Double-click (double-tap on touch) a chart → full screen** within the window (the grid and the maximised chart share the same chart state, swapped with an animated `Hero`/`AnimatedSwitcher`). **Double-click again or press Esc → back to the grid.** Other charts keep collecting data while one is maximised, so no gaps appear.
- Charts can be reordered with drag-and-drop between slots.
- Right-click menu: Edit, Duplicate, Clear data, Export PNG/CSV, Remove.

### 5.2 Per-chart features
- **Multiple PIDs per chart** (suggested limit 6 for readability), each with its own colour, line width and visibility toggle in the legend.
- **Y-axis handling:** with mixed units (RPM 0–7000 vs. coolant 90 °C) one shared axis is useless, so offer:
  1. Shared axis (same unit), or
  2. Normalised 0–100 % of each PID's range in view, with real values shown in the legend/cursor.
  (Dual left/right axes were dropped in M4: two scales on one plot invite misreading; normalised covers the need.)
- Time window: 10 s / 30 s / 1 min / 5 min / all (scrolling).
- Auto-scale or fixed min/max per axis.
- Live value + min/max/avg in the legend.
- **Crosshair cursor:** hover shows all series' values at that time. With "Sync cursors" on, all charts show the same time.
- Pause/freeze (data keeps recording) then pan/zoom back in time.
- Optional warning thresholds (e.g. coolant > 105 °C draws a red band and the chart border flashes).
- Chart types: line (default); later a numeric/gauge tile for things like "Speed" that need no history.

### 5.3 Chart configuration dialog
- Searchable PID list showing **only PIDs the vehicle supports** (with a "show all" override), grouped (Engine, Fuel, Air, Emissions, Electrical…).
- Title, colours, axis mode, time window, thresholds.
- Per-PID sampling priority (High / Normal / Low).

### 5.4 Layouts / profiles
- Save, load and rename dashboard layouts ("Default", "Fuel trims", "Warm-up", "Turbo").
- Ship 2–3 presets. Last layout auto-restores on start.

---

## 6. PID polling engine (most important for performance)

An ELM327 over Bluetooth handles roughly **10–30 requests/s** (clones fewer). With 12 charts × several PIDs, naive polling gives a sample rate near 1 Hz, so:
1. **De-duplicate:** a PID used in 3 charts is polled once. Charts subscribe to the `DataStore`.
2. **Batch requests on CAN:** Mode 01 allows up to **6 PIDs in one request** (`01 0C 0D 05 0F 11 04`). One round-trip gives 6 values. Fall back to single PIDs if the ECU or clone rejects it.
3. **Response-count hint:** append the expected frame count (`010C1`) so the ELM returns as soon as the reply arrives instead of waiting for its timeout. This is a large speedup on many adapters.
4. **Priority scheduling:** High-priority PIDs (RPM, speed, load) every cycle, Normal every 2nd, Low (coolant, fuel level, ambient) every 5–10th.
5. **Adaptive:** measure real round-trip time, show the **effective Hz** in the toolbar, and auto-drop PIDs that keep returning `NO DATA`.
6. **Pause polling** while the user performs DTC or info actions, then resume.

Data storage: a ring buffer per PID (`Float64List` for timestamps and values), sized for e.g. 30 min. Charts redraw at a fixed UI rate (e.g. 20 fps via a `Ticker`) separate from the sample rate, and decimate (min/max per pixel column) when the window holds more points than pixels. On phones the UI rate can drop to 10 fps to save battery.

---

## 7. PID definitions

- Standard PIDs are a typed Dart table (`packages/obd_core/lib/src/obd/pids.dart`, done in M2): name, unit, byte count, decoder, min/max, group. That is safer than parsing formula strings, and the core needs no assets.
- User-defined PIDs (Mode 22, calculated PIDs; later) will be data-driven JSON with formula strings.
- Cover all standard SAE J1979 Mode 01 PIDs, including bit-encoded ones (`0101`, `0103` fuel system status, `0113` O2 sensor location, …) with custom decoder functions.
- Evaluate formulas with a small safe expression parser (e.g. the `math_expressions` package), compiled once per PID.
- **Units:** metric/imperial switch (°C/°F, km/h/mph, kPa/psi, L/gal).
- **Calculated PIDs** (later): user-defined expressions on other PIDs, e.g. instant fuel consumption from MAF + speed, boost = MAP − baro.
- **Manufacturer PIDs (Mode 22)** (later): custom header + command + formula, importable from Torque-style CSV.

---

## 8. Recording, replay and the terminal

- **Recording:** one button logs all polled PIDs to CSV (timestamp, PID, value) with a header holding VIN, protocol and date. It shows file size and elapsed time.
- **Replay:** open a log and the dashboard plays it like live data (play/pause/seek/speed). Uses `ReplayTransport`/`DataStore` directly. Useful for analysing a drive at home.
- **Terminal/console tab:** send raw AT/OBD commands, with history and a timestamped TX/RX log. It pauses polling while open-and-active. Essential for debugging clones.
- **Debug log file** of all adapter traffic (toggle in settings), for bug reports.

---

## 9. Settings
- Units, theme (dark/light; dark default for in-car use), language (strings ready for translation).
- Polling: request timeout, max PIDs per batch, adapter speed profile ("clone-safe" vs "fast").
- Auto-connect on start, auto-reconnect.
- Default chart time window, UI refresh rate.

---

## 10. Things worth adding (beyond the request)

- **Built-in emulator / demo mode**: produces realistic fake data and DTCs without a car. Needed for development and nice for users. The open-source `ELM327-emulator` (Python) can also run as a virtual serial/TCP adapter for integration tests.
- **Multi-ECU awareness**: show which ECU (engine/transmission/hybrid…) each DTC or value came from.
- **Safety:** a "Don't operate while driving" notice, a passenger-mode hint, and the clear-DTC confirmation above.
- **Connection health**: dropped-packet counter, reconnect status, adapter voltage warnings (< 11.8 V engine off / < 13.2 V running).
- **Report export** (PDF/HTML) for a mechanic or before a sale/inspection.
- **Keyboard shortcuts:** Ctrl+R read DTCs, Space pause, F11 window full screen, Esc restore chart, 1–9 jump to chart.
- **Crash-safe logging**: flush periodically so a dropped connection loses nothing.

Explicitly **out of scope** (risky or not possible on generic ELM327): ECU coding/programming, key programming, bidirectional tests, odometer changes.

---

## 11. Project structure

```
elm327obd/
├── pubspec.yaml
├── packages/
│   └── obd_core/                      pure Dart, no Flutter
│       ├── lib/src/transport/         transport.dart tcp.dart replay.dart emulator.dart
│       ├── lib/src/elm/               driver.dart (queue, init, errors) capabilities.dart
│       ├── lib/src/obd/               commands.dart isotp.dart pids.dart decoders.dart
│       │                              dtc.dart vin.dart readiness.dart
│       ├── lib/src/services/          poller.dart datastore.dart recorder.dart player.dart
│       └── test/                      fixtures/ (captured responses) + *_test.dart
├── lib/
│   ├── main.dart
│   ├── platform/                      serial_desktop.dart usb_serial_android.dart
│   │                                  bt_classic_android.dart ble.dart
│   ├── state/                         riverpod providers (connection, dashboard, dtc…)
│   ├── ui/
│   │   ├── shell/                     adaptive nav (rail on desktop, bottom bar on phone)
│   │   ├── connection/                connection_page.dart device_scan.dart
│   │   ├── dashboard/                 chart_grid.dart chart_view.dart chart_painter.dart
│   │   │                              chart_config_sheet.dart layouts.dart
│   │   ├── dtc/ readiness/ info/ freeze_frame/ terminal/ settings/
│   │   └── theme/
│   └── l10n/                          translations (ARB)
├── assets/data/                       pids_mode01.json dtc_generic.json wmi.json
├── android/ linux/ macos/ windows/
└── integration_test/                  against the ELM327 emulator over TCP
```

---

## 12. Milestones

| # | Milestone | Done when |
|---|---|---|
| 1 ✅ | **Core link**: transports (serial, TCP first), ELM driver, init, terminal tab, emulator | Can talk to the emulator and a real adapter from the terminal |
| 2 ✅ | **Diagnostics**: MIL/status, Mode 03/07/0A DTCs with descriptions, clear DTC, readiness, VIN/Mode 09 | Full read-out of a real car; unit tests with captured fixtures |
| 3 ✅ | **Live data**: PID definitions, supported-PID discovery, poller with batching/priority, DataStore | Stable ≥ 10 Hz on a single PID over Wi-Fi/USB |
| 4 ✅ | **Dashboard**: 12-slot grid, multi-PID charts, double-click maximise/restore, config dialog, layouts | Mockup behaviour works; 12 charts stay smooth |
| 5 ✅ | **Bluetooth & mobile**: BLE (all), BT Classic (Android), USB OTG (Android), permissions, phone layout | Works on Android + one desktop with a cheap clone and one quality adapter (e.g. OBDLink/Vgate) |
| 6 ✅ | **Recording & replay**, freeze frame, report export | Log a drive, replay it at home |
| 7 ✅ | **Polish**: units, themes, shortcuts, packaging per OS | Installable builds |
| 8 | Later: Mode 06, Mode 22 custom PIDs (calculated PIDs ✅ and gauges ✅ done in 0.8.0) | — |

---

## 13. Testing strategy
- **Unit tests** for every decoder, DTC parser, ISO-TP reassembly and VIN decode, using **real captured responses** (with and without headers/spaces, multi-ECU, multi-frame).
- **Driver tests** with a fake transport that injects delays, partial reads, `SEARCHING...`, `NO DATA`, `?`, and disconnects.
- **Integration tests** against the ELM327 emulator (TCP).
- **Manual matrix:** at least one CAN car (2008+), ideally one older KWP/ISO 9141 car; one genuine adapter and one clone; each transport.

---

## 14. Open questions
1. ~~Platforms~~: decided: Linux, Windows, macOS and Android.
2. Do you already own adapter(s)? Which transport matters most to test first?
3. Language(s) for the UI (English only, or also Greek, for example)?
4. Should gauges/numeric tiles count toward the 12 slots, or only charts?
