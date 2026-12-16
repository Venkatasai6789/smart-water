# Smart Water: Offline ESP32 + App Integration (Antigravity Master Prompt)

Paste everything below the line into Antigravity as ONE task.
Ask it for an implementation plan first and wait for approval before it edits files.

---

## 0. TASK

Connect the existing Flutter app to the real ESP32 hardware so that **every value on every screen comes from the board**, with **no internet, no Blynk, no MQTT broker, no cloud**.

The ESP32 creates its **own Wi-Fi network (SoftAP)**. The phone joins that network and talks directly to the board. All demo/mock data is removed from the production path.

Deliver, in this order:
1. Firmware (new project, replaces the Blynk sketch).
2. Flutter data layer (real device service, connection handling, notifications).
3. Per-screen wiring (section 6).
4. Tests and a hardware test plan.
5. Flash instructions (section 8).

This document **supersedes** the MQTT parts of `LOGIC_V2.md` (sections 4 and the `swm/...` topics). **Keep the Logic v2 control model unchanged**: two independent channels, Daily (Ground/Rain, Off/Auto/Manual) and Garden (Recycle, Off/Auto/Manual). Reuse the control code from `LOGIC_V2.md` section 3 as-is.

> Note: the current screenshots still show the OLD single "Operating Mode: Off | Daily | Garden" card and the single "Control Logic: Auto | Manual" card. These must become the two-channel cards described in `LOGIC_V2.md` section 6 and in section 6.3 below.

---

## 1. What changes and what stays

| Item | Before | Now |
|---|---|---|
| Transport | Blynk cloud / MQTT broker over home Wi-Fi + internet | ESP32 SoftAP + local WebSocket and HTTP, phone connected directly to the board |
| Internet | Required | **Not used at all** |
| Blynk | Auth token, `BLYNK_WRITE`, `Blynk.run()` | **Delete completely** (library, defines, handlers, publish function) |
| Link loss behaviour | All relays OFF | AUTO channels keep running locally. MANUAL channels switch OFF if no app heartbeat for 30 s (Logic v2 L6) |
| Notifications | Blynk | Local notifications on the phone, generated from board events |
| Time | Not needed | Phone sends its clock to the board on connect (no NTP, no internet) |
| Control logic | Single mode | Logic v2 (two channels), unchanged |

---

## 2. How offline operation works (user flow)

1. Board powers up and starts its own Wi-Fi: SSID `SmartWater_ESP32`, WPA2, board IP `192.168.4.1`.
2. User opens phone Wi-Fi settings and joins `SmartWater_ESP32` (first time only; the phone remembers it).
3. User opens the app. The app connects to `ws://192.168.4.1/ws` and shows live data within 1 second.
4. Walk away or switch Wi-Fi: the board keeps running AUTO logic by itself. The app shows "Disconnected" and the last known values greyed out.

### 2.1 Phone problems to handle in the app (important)

A Wi-Fi network without internet is often ignored by phones. The app must handle this:

- **Android routes traffic over mobile data** when the joined Wi-Fi has no internet. Fix in two places:
  - App: when connecting, call `WiFiForIoTPlugin.forceWifiUsage(true)` (package `wifi_iot`) so traffic goes through Wi-Fi, and call `forceWifiUsage(false)` on disconnect.
  - Board: run a tiny DNS server that answers every name with `192.168.4.1`, and answer the connectivity checks `/generate_204` and `/gen_204` with HTTP 204 so Android marks the network as usable and stops dropping it.
- Android blocks plain `http://`/`ws://` by default: add `android:usesCleartextTraffic="true"` (or a network security config allowing `192.168.4.1`).
- iOS: add `NSLocalNetworkUsageDescription` and `NSAppTransportSecurity > NSAllowsLocalNetworking = true`.
- Use the fixed IP `192.168.4.1` (configurable in a hidden settings field). Do not rely on mDNS.
- Android 13+: request `POST_NOTIFICATIONS` at first launch.

---

## 3. Firmware spec

Project: `firmware/swm_firmware/` (PlatformIO, also compilable in Arduino IDE).

### 3.1 Libraries
`ESPAsyncWebServer` (mathieucarbou fork for ESP32 core 3.x), `AsyncTCP`, `ArduinoJson` 7.x, `LiquidCrystal_I2C`, built-in `WiFi`, `DNSServer`, `Preferences`, `Update`.

Remove: `BlynkSimpleEsp32`.

### 3.2 Network

```cpp
const char* AP_SSID = "SmartWater_ESP32";
const char* AP_PASS = "CHANGE_ME_8PLUS";      // read from NVS; never hard-code in the final build
IPAddress apIP(192,168,4,1);

WiFi.mode(WIFI_AP);
WiFi.softAPConfig(apIP, apIP, IPAddress(255,255,255,0));
WiFi.softAP(AP_SSID, AP_PASS, /*channel*/ 1, /*hidden*/ 0, /*max clients*/ 4);
dns.start(53, "*", apIP);                      // captive-style: every name -> board
```

- Max 4 clients. Telemetry is tiny, so this is fine.
- LCD screen 4 (old "WIFI CONNECTED / OFFLINE") becomes `AP:SmartWater` / `CLIENTS: n`.

### 3.3 Endpoints

| Method / path | Purpose |
|---|---|
| `WS /ws` | Live channel. Board pushes `state` once per second and immediately on any change. Pushes `event` messages. Receives commands and heartbeats. |
| `GET /api/state` | Same JSON as the WebSocket state (for testing in a phone browser and as a fallback poll every 2 s if WebSocket fails) |
| `POST /api/cmd` | Body `{"cmd":"...","v":N}` (fallback when WebSocket is down) |
| `GET /api/events?since=ID` | Missed events after reconnect |
| `GET /api/usage` | Per-pump runtime today (and optional last 7 days) |
| `POST /api/time` | Body `{"epoch":1764000000,"tzMin":330}` |
| `GET /api/info` | Device ID, firmware version, build date |
| `POST /api/cal` | Calibration (section 3.7) |
| `GET /generate_204`, `/gen_204` | Return 204 (Android connectivity check) |
| `POST /update` | OTA firmware upload (Basic Auth, only when both channels are OFF) |

### 3.4 Threading rule (avoid crashes)

Async handlers run on a different core from `loop()`. **Handlers must not touch relays or control state directly.** They push a command into a FreeRTOS queue; `loop()` pops and executes it using the Logic v2 handlers (`onDailyMode`, `onDailyTank`, `onGardenMode`, `onGardenPump`, `onEstop`). State JSON is built from a snapshot copied under a mutex.

### 3.5 Commands (WebSocket and `/api/cmd`)

Request: `{"id":123,"cmd":"daily","v":1}`  Response: `{"t":"ack","id":123,"ok":true,"err":""}`

| cmd | v | Effect |
|---|---|---|
| `daily` | 0 off, 1 auto, 2 manual | `onDailyMode` |
| `dailytank` | 0 none, 1 Ground, 2 Rain (3 rejected) | `onDailyTank` |
| `garden` | 0 off, 1 auto, 2 manual | `onGardenMode` |
| `gardenpump` | 0 off, 1 on | `onGardenPump` |
| `estop` | 1 stop, 0 release | `onEstop` |
| `hb` | any | App heartbeat, sent every 5 s. Feeds `linkOk()` (30 s timeout) |

Rejections return `ok:false` with `err` (`DAILY_NOT_MANUAL`, `GARDEN_NOT_MANUAL`, `RECYCLE_GARDEN_ONLY`, `ESTOP_ACTIVE`, `TANK_LOW`, `BAD_VALUE`).

### 3.6 State JSON (pushed every 1 s and on change)

```json
{
  "t":"state","seq":1042,
  "g":78,"r":100,"c":37,
  "gs":"OK","rs":"OK","cs":"OK",
  "gd":4.4,"rd":2.0,"cd":12.6,
  "full":[false,true,false],
  "soil":52,"soilRaw":2410,"soilSt":"OK",
  "dm":1,"gm":1,"dt":0,
  "ds":1,"gp":false,
  "estop":false,
  "alert":"DAILY SUPPLY ACTIVE","alertCode":"DAILY_ACTIVE",
  "dRun":124,"gRun":0,
  "use":{"g":780,"r":240,"c":1080},
  "up":8040,"clients":1,"timeSynced":true,
  "lastEvt":17,
  "cfg":{"low":10,"rec":20,"full":90,"fullClear":85,"maxRun":600,
         "soilDry":35,"soilWet":55,"emptyCm":[20,20,20],"fullCm":[2,2,2]},
  "fw":"2.0.0","id":"ESP32_SWM_01"
}
```

Field meanings:

| Field | Meaning |
|---|---|
| `g`,`r`,`c` | Ground, Rain, Recycle level in percent. `-1` means sensor fault |
| `gs`,`rs`,`cs` | `OK`, `LOW`, `FULL`, `FAULT`. `LOW` uses the 10% cutoff, 20% recovery. `FULL` at 90% or more, clears below 85% |
| `gd`,`rd`,`cd` | Raw ultrasonic distance in cm (`-1` fault) |
| `full` | Per tank "full" latch, with hysteresis |
| `soil`,`soilRaw`,`soilSt` | Soil percent (`-1` fault), raw ADC, `DRY` (35 or below), `OK`, `WET` (55 or above), `FAULT` |
| `dm`,`gm` | Daily and Garden mode: 0 off, 1 auto, 2 manual |
| `dt` | Manual Daily tank: 0 none, 1 Ground, 2 Rain |
| `ds` | Daily source running: 0 none, 1 Ground, 2 Rain |
| `gp` | Recycle pump running |
| `dRun`,`gRun` | Seconds the current Daily run / Recycle run has lasted |
| `use` | Seconds each pump ran today (see 3.8) |
| `up`, `clients` | Uptime seconds, connected phones |

### 3.7 Calibration (persisted in NVS via `Preferences`)

`POST /api/cal` accepts:
- `{"tank":0,"empty":20.0,"full":2.0}` (per tank: 0 Ground, 1 Rain, 2 Recycle)
- `{"soilDry":3000,"soilWet":1500}`
- `{"capture":"empty","tank":0}` stores the current filtered distance as the empty point (same for `full`, `soilDry`, `soilWet`).

Rules: accepted only when both channels are OFF; `empty` must exceed `full` by at least 5 cm; values survive reboot; tanks marked `calibrated` only after both points are stored (uncalibrated tanks report `FAULT`, per `LOGIC_V2.md` 3.2).

### 3.8 Time and "Today's Usage"

No internet means no NTP. On every connect the app sends `/api/time`. The board keeps `epochAtSync + (millis()-syncMillis)/1000`. A day rollover at local midnight resets the `use` counters. Counters are saved to NVS when a pump stops and every 5 minutes. If time was never synced, "today" means "since boot" and `timeSynced:false` is reported (the app shows a small "Time not synced" note). Optional: a DS3231 RTC on the same I2C bus as the LCD removes this limitation.

### 3.9 Events and full-tank detection (the notification source)

The board generates events, so nothing is lost if the phone was not connected at that moment. Keep a ring buffer of the last 30 events: `{id, ts, code, tank, value}`.

| Code | Trigger | Re-arm |
|---|---|---|
| `TANK_FULL` (tank 0/1/2) | Level reaches **90% or more** | Level below 85% |
| `TANK_LOW` | Level drops below 10% | Level 20% or more |
| `SENSOR_FAULT` | Tank or soil sensor invalid for 10 s | Valid again |
| `GARDEN_TIMEOUT` | 10 minute limit reached | Lock cleared |
| `ESTOP` | Emergency stop latched | Released |
| `LINK_LOST_MANUAL` | Manual channel turned off by heartbeat timeout | n/a |

Each is pushed live as `{"t":"event","id":18,"ts":1764000000,"code":"TANK_FULL","tank":1,"v":91}` and served from `/api/events?since=ID`. Optional hardware add-on: a buzzer on a spare GPIO that beeps for `TANK_FULL`, so there is an alert even with no phone nearby. The LCD also shows `RAIN TANK FULL` as an alert screen.

### 3.10 What to delete from the old sketch
`BLYNK_*` defines, `BlynkSimpleEsp32.h`, `Blynk.config/run/connect`, all `BLYNK_WRITE`, `BLYNK_CONNECTED`, `publishBlynkData`, the WiFi-STA connect and the "WiFi/Blynk disconnect turns everything OFF" block in `maintainConnections()`, the old single `operatingMode`, `activeSource`, `activateSource()`, and all `delay()` inside control paths.

### 3.11 Safety carried over from the old sketch (keep)
Invalid sensor reading can never start a pump; emergency stop beats everything and stays latched; boot starts with both channels OFF and relays pre-loaded OFF (`relayPinInit`); 10 minute max Garden run; Recycle is never used for Daily.

---

## 4. Flutter data layer

Keep the existing state management and widgets. Replace the mock with a real service.

```
lib/services/
  device_service.dart          // abstract interface (keep, per LOGIC_V2 patch)
  esp32_device_service.dart    // NEW: real implementation
  mock_device_service.dart     // keep ONLY for unit tests and a debug-build toggle, off by default
  connection_manager.dart      // NEW
  notification_service.dart    // NEW
  time_sync.dart               // NEW (can live inside esp32_device_service)
```

### 4.1 Packages
`web_socket_channel`, `http`, `connectivity_plus`, `wifi_iot` (Android), `flutter_local_notifications`, `permission_handler`, `flutter_foreground_task` (keeps the connection alive in the background on Android), `shared_preferences`.

### 4.2 Connection manager

States: `disconnected`, `connecting`, `connected`, `stale`.

- On app start and on every Wi-Fi change: try `ws://192.168.4.1/ws` (3 s timeout).
- Auto-reconnect with 2 s, 4 s, 8 s then fixed 10 s back-off.
- On connect: send `/api/time`, start the 5 s heartbeat, call `/api/events?since=<lastSeenEventId>` and raise notifications for anything missed, then fetch `/api/info` and `/api/usage`.
- If no state message for 5 s: `stale`. Keep values but grey them out and show "Last updated hh:mm:ss". After 15 s: `disconnected`.
- If WebSocket cannot open but `GET /api/state` works: poll every 2 s and send commands through `POST /api/cmd`.
- `disconnected` locks every control with the reason "Device offline" (already in `lockReason`).
- Every command waits for the board's `ack`. No ack in 3 s: revert the UI and show an error. The visible state always comes from the next `state` message, never from the tap.

### 4.3 Model
Use the Logic v2 `DeviceState` and add: `levelPct` per tank (null on fault), `tankStatus`, `rawDistanceCm`, `soilRaw`, `soilStatus`, `full[3]`, `useSeconds[3]`, `dailyManualTank`, `clients`, `timeSynced`, `cfg` (thresholds), `fw`, `deviceId`. Parse defensively (missing or null fields never crash).

### 4.4 Notification service

Local notifications only (no push server).

- Android channels: "Tank alerts" (high importance) and "System alerts".
- `TANK_FULL`: title `Ground tank is full` (or Rain / Recycle), body `Level 92%. Risk of overflow, stop filling.`
- Trigger from the live `event` stream and from missed events after reconnect. Deduplicate by event id and persist the last seen id.
- Also derive a fallback from `full[]` flipping false to true, in case an event was missed.
- Re-notify only after the tank has dropped below 85% and filled again (the board already enforces this).
- The notification bell on Home shows an unread badge and opens a list of recent events (stored locally, last 50).
- Extras (each can be toggled in settings): low level, sensor fault, garden timeout, emergency stop, manual channel turned off by link loss.
- **Honest limit to show in the app's help text:** with no internet there is no cloud push. Notifications arrive only while the phone is joined to the ESP32 Wi-Fi (the foreground service keeps the connection alive with the screen off). Missed events are delivered when the phone reconnects.

---

## 5. Remove all demo behaviour
- Delete any hard-coded sample values on every screen (Venkat greeting data, 9%/56%/9%, 52%, "13 mins / 4 mins / 18 mins", "2h 25m", "22.4 cm", and so on). The greeting name comes from a local setting.
- Mock stays behind a debug-only toggle in the Hardware Debugger screen, default OFF.
- Until the first real message arrives, show skeleton placeholders, not fake numbers.

---

## 6. Screen-by-screen data map

Each row says exactly which board field feeds each element. `st` is the state JSON in 3.6.

### 6.1 Home tab ("Your Water Overview")

| UI component | Data source | Behaviour |
|---|---|---|
| Header connection dot (green dot on the bug icon) | Connection manager | Green connected, amber stale, red disconnected |
| Greeting chip "Hi, Name • N pumps running" | Local name + count of (`ds != 0`) + (`gp`) | "No pumps running" when 0 |
| Bell icon + red badge | Event list | Unread count of notification events |
| Debug icon | n/a | Opens Hardware Debugger |
| Filter chips All / Daily / Garden | Local UI | All = 3 tanks, Daily = Ground + Rain, Garden = Recycle only |
| Water Tanks card, mode chip (top right) | `dm`, `gm` | e.g. "Daily Auto • Garden Off". Both shown, replacing the single "AUTO • DAILY" |
| Tank fill and big % (Ground / Rain / Recycle) | `g`, `r`, `c` | Animated to real value. `-1` shows "--" and a FAULT chip |
| Tank status chip | `gs`, `rs`, `cs` and pump running | `LOW` orange, `RUNNING` (lime) when that tank's pump is on, `FULL` (green) at 90% or more, `FAULT` (grey) |
| Fill colour | Status | Orange when LOW, blue/teal normal, green FULL |
| Pipe animation | `ds`, `gp` | Daily pipe animates for the running Ground/Rain; Recycle pipe animates when `gp`; both at once is allowed |
| "Supplying: X" pill | `ds`, `gp` | "Supplying: Rain", "Supplying: Recycle (Garden)", "Supplying: Ground + Recycle", or "Idle" |
| Quick Actions: Daily Auto | `dm == 1` active; tap sends `daily=1` | One channel only |
| Quick Actions: Garden Auto | `gm == 1` active; tap sends `garden=1` | One channel only |
| Quick Actions: Water garden | `gm == 2 && gp`; tap sends `garden=2`, then `gardenpump=1` | Disabled when Recycle LOW or emergency stop |
| Quick Actions: Stop all | Tap sends `daily=0` and `garden=0` | |
| Soil Moisture card, gauge and big % | `soil` | `--` on fault |
| Soil status chip (OK / DRY / WET) | `soilSt` | DRY orange, OK green, WET blue, FAULT grey |
| Gauge caption | `soilSt` | DRY "Soil is dry, watering needed", OK "Soil moisture optimal", WET "Soil is wet" |
| Gauge threshold tick marks | `cfg.soilDry`, `cfg.soilWet` | Draw the two orange ticks at 35 and 55 from config |
| Manage Pumps rows (Ground, Rain, Recycle) | `ds`, `gp`, `lockReason` | Switch ON when that pump runs; locked per Logic v2 rules; subtitle shows the lock reason (full text, wrapped, not cut off) |
| Today's Usage rows | `use.g`, `use.r`, `use.c` | Seconds converted to minutes ("13 mins"). Tap opens usage detail |
| Today's Usage note | `timeSynced` | If false, show "Since boot, time not synced" |
| Global banner | `alert`, `alertCode`, connection | Disconnected, Emergency stop, Recycle low, Garden timeout, Garden waits, sensor faults |

### 6.2 Tank Detail (Ground, Rain, Recycle)

| UI component | Data source |
|---|---|
| Big tank graphic and % | `g` / `r` / `c` |
| Status chip + caption ("Below 10% - Protected against dry-run") | `gs`/`rs`/`cs`, `cfg.low`, `cfg.rec`, `cfg.full` (FULL caption: "Tank full. Stop filling.") |
| Pump Switch card | `ds` (Ground/Rain) or `gp` (Recycle); commands `dailytank` or `gardenpump`; `lockReason` |
| Level Sensor card ("22.4 cm distance") | `gd` / `rd` / `cd` plus status chip. Fault shows "No echo" |
| Priority Rule card | Static text: Ground "Daily priority 1", Rain "Daily backup", Recycle "Garden only. Never used for daily" |
| Protection Limits card | `cfg.low`, `cfg.rec`, `cfg.maxRun` |
| Bottom mode strip ("Mode: Daily • Auto" with "Change in Control") | `dm` for Ground/Rain, `gm` for Recycle; link to the Control tab |
| Fix | The two cards at the bottom show "BOTTOM OVERFLOWED BY 1.00 PIXELS": give the Priority Rule and Protection Limits cards a minimum height or `IntrinsicHeight`, and check text scale 1.3x |

### 6.3 Control tab ("Control Center")

Replace the old Operating Mode + Control Logic cards with two cards (see `LOGIC_V2.md` section 6, point 4a).

| UI component | Data source / command |
|---|---|
| Subtitle "Mode: ..." | `dm`, `gm`: "Daily Auto • Garden Off" plus "Pump running" if any pump is on |
| DAILY SUPPLY card, pill Off / Auto / Manual | Shows `dm`; tap sends `daily` 0/1/2 |
| Daily helper text | Auto: "Ground first. Rain takes over when Ground drops below {cfg.low}%." Manual: "Pick Ground or Rain." |
| Daily manual tank buttons (Ground / Rain) | Shows `dt`, `ds`; sends `dailytank` 1/2. Only one on at a time. Locked in Auto/Off, or if that tank is LOW/FAULT |
| GARDEN WATERING card, pill Off / Auto / Manual | Shows `gm`; tap sends `garden` 0/1/2 |
| Garden helper text | Auto: "Waters when soil is {cfg.soilDry}% or drier, stops at {cfg.soilWet}%. Recycle only." |
| Recycle manual switch + run timer mm:ss | `gp`, `gRun` (max 10:00); sends `gardenpump` 0/1 |
| "Running together" chip | `ds != 0 && gp` |
| "Auto is ON. Manual switches are locked." strip | `dm == 1` for Daily card, `gm == 1` for Garden card (one strip per card) |
| Stop Pump button | Sets manual selections off: `dailytank=0` and `gardenpump=0` |
| Slide to emergency stop | Sends `estop=1`. When latched show a "Release emergency stop" button sending `estop=0`. Both channels stay OFF after release |

### 6.4 Hardware tab ("Hardware Telemetry")

| UI component | Data source |
|---|---|
| Device ID (copy) | `id` |
| MQTT Topic row | **Replace with** "Connection": `ws://192.168.4.1/ws` (copy) |
| New rows | Wi-Fi network (`SmartWater_ESP32`), connected phones (`clients`), Time sync (`timeSynced`) |
| Firmware Version | `fw` |
| Uptime | `up`, formatted "2h 25m" |
| Low-level Cutoff | `cfg.low` and `cfg.rec`: "10% (Recovers at 20%)" |
| Full alert level (new row) | `cfg.full` and `cfg.fullClear`: "90% (Re-arms below 85%)" |
| Max Runtime Safeguard | `cfg.maxRun`: "10 Minutes" |
| Soil Thresholds | `cfg.soilDry`, `cfg.soilWet` |
| Sensor Calibration card -> Hardware Debugger | See below |

**Hardware Debugger & Scenarios screen**
- Live raw values: `gd`, `rd`, `cd`, `soilRaw`, relay states, `seq`, message age.
- Calibration: per tank "Capture EMPTY" and "Capture FULL" buttons (send `/api/cal capture`), soil "Capture DRY (in air)" and "Capture WET (in water)". Disabled unless both channels are OFF.
- Firmware update button: opens `http://192.168.4.1/update` in the browser.
- Debug toggle: "Use mock device" (debug builds only, default OFF).
- The old "Scenarios" list is only active in mock mode.

---

## 7. Hardware notes the code must respect

| Item | Requirement |
|---|---|
| Ultrasonic ECHO | HC-SR04 echo is 5 V. Use a divider (1 kOhm / 2 kOhm) into GPIO 34, 35, 36 (input only pins, fine) |
| Soil sensor | GPIO 32 is ADC1, which keeps working while Wi-Fi is on. Do not move it to an ADC2 pin |
| Sensor cross-talk | Read one ultrasonic sensor at a time, at least 100 ms apart (already done). Prefer reading one tank per control tick instead of all three in one 0.8 s block |
| Relays | Keep active LOW as in the old sketch unless your relay test says otherwise |
| Motors | Separate pump supply sized for the sum of motor currents plus inrush, flyback diode across each DC motor, common GND only |
| Full-tank detection | 90% with the 20 cm / 2 cm calibration means a distance of about 3.8 cm. This is above the HC-SR04 minimum range, but check it after real calibration |
| AP password | Set a password of at least 8 characters, stored in NVS |

---

## 8. Flashing the new firmware (first flash by cable, later OTA)

**Arduino IDE**
1. Install the "esp32 by Espressif" board package. Install libraries: ESPAsyncWebServer (mathieucarbou), AsyncTCP, ArduinoJson 7, LiquidCrystal_I2C.
2. Board: `ESP32 Dev Module`. Partition scheme: one with OTA (for example "Minimal SPIFFS (1.9MB APP with OTA)"). Upload speed 115200.
3. Open `firmware/swm_firmware/swm_firmware.ino`, connect the board by USB, press Upload. If it stops at "Connecting...", hold the BOOT button until upload starts.
4. Open Serial Monitor at 115200. You should see the AP name and `192.168.4.1`.
5. Phone: join `SmartWater_ESP32`, open `http://192.168.4.1/api/state` in the browser. If JSON appears, the board side works.

**PlatformIO:** `pio run -t upload`, then `pio device monitor`.

**Later updates (OTA):** join the board Wi-Fi, open `http://192.168.4.1/update`, log in, choose the new `.bin`. The board refuses OTA while any pump is running.

Safety before the first flash: pumps disconnected, relays powered but loads off (see `LOGIC_V2.md` test plan).

---

## 9. Tests

**Flutter unit tests**
- JSON parsing with missing/null fields and `-1` faults.
- Event deduplication and "re-notify only after re-arm".
- `lockReason` for every channel mode, tank state, e-stop, offline.
- Connection manager: reconnect back-off, stale and disconnected timing, commands reverted on missing ack.

**Hardware test plan (pumps disconnected first)**

| # | Scenario | Expected |
|---|---|---|
| H1 | Boot, join Wi-Fi, open app | Live values within 1 s, all relays OFF |
| H2 | Move a hand in front of each ultrasonic sensor | The matching tank % and cm change in the app |
| H3 | Put a tank to 90% or more | App notification "{Tank} tank is full", FULL chip, LCD alert |
| H4 | Stay above 90%, then drop below 85% and refill | One notification per fill, not repeated |
| H5 | Phone out of Wi-Fi when a tank fills, reconnect later | Missed event delivered on reconnect |
| H6 | Soil sensor in dry soil, Garden Auto | Recycle relay ON, app shows watering |
| H7 | Daily Auto + Garden Auto, dry soil | Ground and Recycle relays ON together |
| H8 | Turn off phone Wi-Fi | AUTO channels keep running; MANUAL channel turns OFF after 30 s |
| H9 | Emergency stop | All relays OFF, latched, release leaves both channels OFF |
| H10 | Calibrate a tank empty/full, reboot | Calibration persists |
| H11 | Today's Usage after running pumps | Minutes match real runtime; resets at midnight after time sync |
| H12 | Android with mobile data on | App still reaches the board (forceWifiUsage works) |
| H13 | OTA with a pump running | Rejected |

**Acceptance:** with the home router and mobile data both switched off, the app shows live tank levels, soil moisture, pump states and usage from the board; all Logic v2 controls work; a full tank (90% or more) raises a notification; `flutter analyze` is clean and tests pass.
