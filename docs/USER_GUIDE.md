# User guide

How to connect an adapter, read and clear trouble codes, and use the live-data dashboard, gauges, recordings and reports.

**Contents**

1. [Connecting](#1-connecting)
2. [Status](#2-status)
3. [Trouble codes](#3-trouble-codes)
4. [Readiness monitors](#4-readiness-monitors)
5. [Vehicle information](#5-vehicle-information)
6. [Live data](#6-live-data)
7. [Dashboard: charts](#7-dashboard-charts)
8. [Dashboard: gauges](#8-dashboard-gauges)
9. [Calculated values](#9-calculated-values)
10. [Recording and replay](#10-recording-and-replay)
11. [Diagnostic report](#11-diagnostic-report)
12. [Terminal](#12-terminal)
13. [Settings and keyboard shortcuts](#13-settings-and-keyboard-shortcuts)
14. [Phones](#14-phones)
15. [Where your data is stored](#15-where-your-data-is-stored)
16. [Troubleshooting](#16-troubleshooting)

> **Safety:** don't operate the app while driving. Let a passenger use it, or record the drive and look at it afterwards.

---

## 1. Connecting

![Connection page](images/connection.png)

Plug the adapter into the car's OBD-II port (a 16-pin socket under the dashboard, usually on the driver's side) and turn the ignition **on**. The engine can be running or off. Then choose the **connection type**:

| Type | Adapter | What to do |
|---|---|---|
| **Demo (simulated car)** | none | A built-in car with two control units, trouble codes and live data. For trying the app. |
| **Wi-Fi / TCP** | Wi-Fi adapters | Join the adapter's Wi-Fi network first. Most use **192.168.0.10**, port **35000**. |
| **Bluetooth LE** | BLE adapters (Vgate iCar Pro BLE, OBDLink CX, Veepeak BLE…) | No pairing. Press **Scan** and pick the adapter; likely OBD adapters are listed first. |
| **Bluetooth (classic)** | Android and Linux: the common Bluetooth adapters (ELM327 v1.5/v2.1 clones, OBDLink LX…) | No pairing needed. Press **Choose**: the dialog lists paired devices and searches for nearby ones (likely OBD adapters first). Pick the adapter, or type its address. If the adapter insists on a PIN, the system asks for it (usually 1234 or 0000). |
| **USB cable (OTG)** | Android only: USB adapters | Plug it in with an OTG cable; Android asks for permission on the first connect. |
| **USB / Serial / Bluetooth (paired port)** | Desktop: USB adapters, and paired Bluetooth adapters | Pick the port (Windows `COM3`, macOS `/dev/cu.…`, Linux `/dev/ttyUSB0` or `/dev/rfcomm0`) and the baud rate (usually 38400). |

**OBD protocol:** leave it on *Automatic*. A fixed protocol only makes connecting a little faster.

**Reconnect automatically:** if a working link drops, the app retries after 2, 3, 5, 8 and 13 seconds and resumes live data.

Press **Connect**. The app identifies the adapter, finds the car's protocol and jumps to **Status**. The chip at the top right always shows the connection state, protocol and battery voltage. *Adapter only* means the adapter answered but the car didn't, usually because the ignition is off.

**Linux:** Bluetooth Classic adapters connect directly with **Bluetooth (classic)**. The old way still works too: `sudo rfcomm bind 0 AA:BB:CC:DD:EE:FF 1`, then choose `/dev/rfcomm0` under Serial. USB and rfcomm ports need your user in the `uucp` group (Arch) or `dialout` group (Debian, Ubuntu, Fedora).

**Windows and macOS:** pair the Bluetooth Classic adapter in the system settings; it then appears as a serial port (`COM…` or `/dev/cu.…`).

---

## 2. Status

![Status page](images/status.png)

The overview, read automatically on connect:

- **Check engine light** (MIL) on or off, with the number of stored, pending and permanent codes. **View codes** opens the Codes page.
- **Readiness** summary; tap it for details.
- **Vehicle status:** distance and time since codes were cleared, distance with the light on, warm-ups, fuel system state, OBD standard, fuel type, battery voltage.
- **Control units:** which ones answered and which of them turned the light on.

**Read status** reads everything again. **Export report** saves a printable report ([section 11](#11-diagnostic-report)).

---

## 3. Trouble codes

![Trouble codes](images/codes.png)

Three tabs:

- **Stored:** confirmed faults. These are what turn on the check engine light.
- **Pending:** seen once; they become stored if the fault happens again on a later drive.
- **Permanent:** stay until the car itself confirms the repair. Clearing can't remove them.

Each code shows a description, the system it belongs to (ignition, emissions…) and the control unit that reported it. Descriptions cover the standard (SAE J2012) codes. Manufacturer-specific codes (P1xxx, and B1/C1/U1…) only show a category; look those up in the maker's documentation.

The **freeze frame** shows the engine conditions (load, RPM, speed, temperature…) recorded when the first stored code was set.

### Clearing codes

**Clear codes** first explains what it does:

- erases stored and pending codes and the freeze frame;
- turns off the check engine light;
- **resets every readiness monitor to "incomplete"**, so the car may fail an emissions inspection until it has been driven enough (often several days of mixed driving).

If the fault is still there, the code comes back. Clear with the ignition on and the engine off; some cars refuse while the engine runs, and the app tells you so.

The copy button copies all codes as text; the document button exports the full report.

---

## 4. Readiness monitors

![Readiness monitors](images/readiness.png)

Emission self-tests the car runs while driving. Each shows ✓ **Complete**, ◷ **Incomplete** or *Not supported*, for two periods:

- **Since codes were cleared:** what an emissions inspection looks at.
- **This drive cycle:** since the engine was started.

The banner summarizes whether the car is likely to pass an inspection. Rules vary: many US states allow one incomplete monitor (two for 1996–2000 cars). Diesel cars show diesel monitors (NOx/SCR, particulate filter, boost…). **Show unsupported** lists every monitor.

---

## 5. Vehicle information

![Vehicle information](images/vehicle.png)

- **VIN** with manufacturer, country, model year and check digit, decoded offline. Cars from before about 2005 often don't report the VIN.
- **OBD standard, fuel type, protocol.**
- Per **control unit:** name, calibration IDs, calibration verification numbers, and the live-data values it supports (**Show supported PIDs**).

---

## 6. Live data

![Live page](images/live.png)

A tile per value with the current reading, a 60-second sparkline, min/avg/max and the actual update rate.

- **Start / Stop** polling. Only the values on the visible page are read, so the Live page and the Dashboard don't slow each other down.
- **Choose PIDs** picks what to watch; only values your car supports are listed (switch on *Show PIDs this vehicle does not support* to see all).
- Each tile's **⋮** menu sets its **priority**: *High* is read every cycle, *Normal* every 2nd, *Low* every 8th. Slow-changing values like temperatures can be Low.
- The chip at the top shows requests per second, values per second and the adapter's round-trip time.

---

## 7. Dashboard: charts

![Dashboard](images/dashboard.png)

Up to **12 charts** in a grid (1×1 up to 4×3), each with up to **6 values**.

**Using it**

| Action | Does |
|---|---|
| **Start / Stop** | Live data on or off |
| **Double-click** a chart (double-tap on a phone) | Full screen; again, or **Esc** / Back, to return |
| Keys **1–9** | Chart 1–9 full screen |
| Hover | Crosshair with the values at that moment, synced across charts (link button toggles sync) |
| **Mouse wheel** on a chart | Zoom the time window (5 s to 30 min) |
| **Space** or ⏸ | Freeze the view (data keeps recording); then drag a chart to scroll back in time |
| Click a legend entry | Hide / show that value |
| Drag the ⠿ handle | Move a chart to another slot |
| Red dot | Record ([section 10](#10-recording-and-replay)) |

![A chart in full screen](images/fullscreen.png)

**Editing a chart:** ⋮ → *Edit chart…*, or *Add chart* on an empty slot.

- **Line chart or Gauge** ([section 8](#8-dashboard-gauges)).
- **PIDs:** up to 6, each with a priority and optional **Warn <** / **Warn >** limits. A crossed limit draws a dashed line, a red border and a warning icon.
- **Scale:** *Real units* or *Normalized 0–100 %*.
  - *Real units:* each value goes on the **Left** or **Right** axis (the dropdown next to it), so two units fit in one chart, such as rpm on the left and km/h on the right. Each axis is *Automatic* or has a fixed **Min** and **Max**. An axis used by a single value is drawn in that value's color; with two axes, an **L** or **R** in the legend also shows which axis each value reads against. Adding a value with a new unit puts it on the right axis by itself.
  - *Normalized:* for three or more units: each value uses the full height, and the legend and cursor still show real values. The editor switches to it when a third unit is added.
- **Time window:** how many seconds or minutes the chart shows.

**Layouts:** the layout chip switches between saved layouts: *Default* (12 charts), *Gauges*, *Fuel trims* and *Warm-up*. The **•••** menu creates, duplicates, renames and deletes layouts; *Add built-in layouts* brings back the presets. The grid chip sets the size. Everything is saved automatically.

---

## 8. Dashboard: gauges

![Gauges](images/gauges.png)

Any slot can be a **gauge** (chart editor → **Gauge**): a dial for one value with:

- the value in large numbers, and its unit;
- **red zones** from the chart's warn limits; the needle and number turn red inside them;
- a white **peak marker** at the highest value seen;
- an optional range (*Gauge min / max*; empty uses the value's usual range).

Double-click a gauge for full screen, like a chart. The *Gauges* layout shows RPM, speed, coolant, boost, fuel consumption and voltage.

---

## 9. Calculated values

Values computed from other values, under **Settings → Calculated values**. Built in:

| Name | Formula | Notes |
|---|---|---|
| Fuel flow (from MAF, petrol) | `{10} * 3600 / (14.7 * 745)` | L/h; air flow ÷ 14.7 air-fuel ratio ÷ 745 g/L petrol |
| Fuel consumption (petrol) | `min({10} * 3600 / (14.7 * 745) / max({0D}, 1) * 100, 50)` | L/100 km (mpg in imperial), capped at 50 |
| Boost pressure | `{0B} - {33}` | Manifold minus barometric pressure |
| Total fuel trim B1 | `{06} + {07}` | Short + long term |
| Commanded air-fuel ratio | `{44} * 14.7` | |

**New** adds your own: a name, unit, formula, decimals and gauge range. In formulas, `{0C}` is the current value of PID 0C (in metric units). You can use `+ - * / ^`, parentheses, `min`, `max`, `abs`, `sqrt` and `round`. **Insert PID** adds a reference at the cursor. Mistakes are shown as you type, and while connected the result from current values is shown under the field.

Calculated values appear under **Calculated** when choosing values for the Live page, charts and gauges; they are recorded like any other value. Watching one makes the app poll its inputs. The fuel figures assume a petrol engine; diesel needs its own formula.

---

## 10. Recording and replay

![Logs page](images/logs.png)

**Record** (Logs page, or the red dot on Dashboard and Live) saves every value being read to a CSV file. Live data starts if it wasn't running. The file is written about once a second, so a crash or lost connection loses almost nothing.

Files go to `Documents/ELM327 OBD/recordings` on desktop and the app's folder (`Android/data/…/files/recordings`) on Android. Each line is `time_s,pid,name,value,unit` in metric units, with the VIN and adapter in `#` header lines, so it opens in any spreadsheet.

The **Logs** page lists recordings with date, length, values and VIN. **▶ Replay** plays one on the Dashboard and Live pages without a connection:

![Replaying a drive](images/replay.png)

The bar at the top has play/pause, a position slider, speed (0.5× to 8×) and **Exit replay**. The ⋮ menu shares a recording (Android) or shows it in its folder (desktop), and deletes it.

---

## 11. Diagnostic report

**Export report** (Status page, Codes page, or **Ctrl+E**) creates a single HTML page with the vehicle and VIN, check-engine status, every code with its description, freeze frames, readiness and control units. On desktop it opens in your browser (**Print → Save as PDF** for a PDF); on Android the share sheet opens. Reports are saved in `Documents/ELM327 OBD/reports`.

<p align="center"><img src="images/report.png" alt="Diagnostic report" width="600"></p>

---

## 12. Terminal

![Terminal](images/terminal.png)

Raw adapter traffic with timestamps (`>` sent, `<` received), for checking what an adapter does. Type AT or OBD commands (e.g. `ATZ`, `ATRV`, `010C`, `03`), use ↑/↓ for history, or the quick buttons. The copy button copies the whole log, which is useful for bug reports.

---

## 13. Settings and keyboard shortcuts

![Settings](images/settings.png)

- **Appearance:** light, dark or system theme; **metric or imperial** units (°F, mph, miles, psi, gal/h, mpg). Warning limits keep their meaning when you switch; recordings always stay metric.
- **Connection:** connect when the app starts; reconnect automatically; on phones, keep the screen on while connected.
- **Live data:** *Several PIDs per request* and *Fast replies* make polling faster. The app switches them off by itself if the car or a clone adapter can't handle them; turn them off here if an adapter misbehaves.
- **Calculated values** ([section 9](#9-calculated-values)), **Keyboard shortcuts**, **About** and open-source licenses.

| Keys | Action |
|---|---|
| Ctrl+R or F5 | Read the current page again |
| Ctrl+P | Start / stop live data (Dashboard, Live) |
| Ctrl+E | Export report |
| Ctrl+1 … 9 | Go to page 1 … 9 |
| Ctrl+, | Settings |
| 1 … 9, Esc, Space | Dashboard: full screen chart, leave it, freeze view |

---

## 14. Phones

![Phone layout](images/phone.png)

On phones the main pages are in the bottom bar; **More** has Readiness, Vehicle, Logs, Connection, Terminal and Settings. Charts stack in one column. Double-tap for full screen, **Back** to leave it. While connected, the screen stays on (Settings).

Android 7.0 or newer. On Android 12+ the app asks for **Nearby devices** permission for Bluetooth. Wi-Fi adapters work even though their network has no internet: the app sends its traffic over Wi-Fi rather than mobile data.

---

## 15. Where your data is stored

The app saves its settings as soon as you change them, and loads them again at start-up. Installing a newer version keeps them.

**Saved settings:**
- Connection (type, address or port, adapter, protocol, auto-reconnect)
- Dashboard layouts with all their charts, and which layout is open
- Values watched on **Live**
- Theme, units and your calculated values

**Settings file:**

| System | File |
|---|---|
| Linux | `~/.local/share/com.example.elm327obd/shared_preferences.json` (or `$XDG_DATA_HOME/com.example.elm327obd/` if that is set) |
| Windows | `%APPDATA%\ELM327 OBD contributors\ELM327 OBD\shared_preferences.json` (usually `C:\Users\<you>\AppData\Roaming\…`; paste the folder part into the Explorer address bar) |
| macOS | `~/Library/Containers/com.example.elm327obd/Data/Library/Preferences/com.example.elm327obd.plist` |
| Android | Inside the app's private storage (not reachable without root) |

**Recordings and reports:**

| System | Folder |
|---|---|
| Linux, Windows | `Documents/ELM327 OBD/` (`recordings` and `reports`) |
| macOS | `~/Library/Containers/com.example.elm327obd/Data/Documents/ELM327 OBD/` (the app is sandboxed) |
| Android | `Android/data/com.example.elm327obd/files/`, reachable over USB |

**Back up or move your settings (Linux, Windows):** close the app and copy `shared_preferences.json`. To restore it, or to take it to another computer, put the file back in the same place on that computer while the app is closed.

**Start fresh:** close the app and delete the settings file (on Android: system Settings → Apps → ELM327 OBD → Storage → Clear data). Recordings and reports are kept unless you delete their folder too.

On Android, uninstalling the app removes its settings, recordings and reports. Copy recordings off the phone first if you want to keep them.

---

## 16. Troubleshooting

| Problem | Try |
|---|---|
| "The adapter did not answer" | Check the port and baud rate (38400; some adapters use 9600 or 115200). For Wi-Fi, check you're on the adapter's network. |
| *Adapter only* / "UNABLE TO CONNECT" | Turn the ignition on (engine running or not). Try a fixed protocol in Connection. |
| Cannot open /dev/ttyUSB0 or /dev/rfcomm0 (Linux) | Join the `uucp` / `dialout` group and log in again. |
| Bluetooth LE adapter not found | Turn Bluetooth on; on Android allow *Nearby devices*. Some adapters only advertise for a minute after power-up. |
| Live data slow | Use fewer values or lower priorities for slow ones. Clone adapters are slower; see the rate chip. |
| "This looks like a clone adapter" | Works, but some speed-ups may switch off. If values go missing, turn off *Fast replies* in Settings. |
| A value shows "not supported" | The car doesn't report it; the Vehicle page lists what each control unit supports. |
| Clearing codes refused | Switch the engine off, ignition on, and try again. |

The **Terminal** page and its copy button show exactly what the adapter answered, which helps with bug reports.
