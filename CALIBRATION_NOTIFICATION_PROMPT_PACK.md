# Smart Water: Calibration (Tare) + Notification Fix: Prompt Pack

Paste **Part 1 (Orchestrator)** into Antigravity. It applies the contract changes in Part 2, then starts all sub-agents in Part 3 in parallel. Companion file: `IMPLEMENTATION_PLAN_CALIBRATION_NOTIFICATIONS.md` (root causes, field procedure, test matrix, acceptance).

Builds on: `docs/CONTRACT.md` (v1.0 from the earlier pack), `LOGIC_V2.md`, `docs/HARDWARE_WIRING.md`.

## What went wrong (from your screenshot and report)

| Symptom | Cause |
|---|---|
| Empty tanks show 41%, 48%, 42% | The firmware still uses the default calibration `EMPTY = 20 cm`. Back-calculating with `level = (20 - d) / 18` gives real distances of about 12.6, 11.4 and 12.4 cm, so the true empty distance of each tank is about 11 to 13 cm, not 20. Each tank needs its own zero (tare) |
| "FULL" and "LOW" chips appear but no phone notification | Several likely causes, listed in the plan section 2 (event ids restart at 0 after a board reboot so the app ignores new events, missing or invalid notification icon, permission or channel problems, notifications posted from the wrong isolate in the background). The agent must prove the real cause with the diagnostics screen, not guess |
| No notification when Daily switches Ground to Rain | The firmware has no such event at all, so nothing can be sent |
| Soil fault banner | Separate issue: soil sensor value is invalid (disconnected or at the rail). Check `HARDWARE_WIRING.md` section 5. The app is right to warn |

---

# PART 1: ORCHESTRATOR PROMPT

```text
You are the lead engineer for the Smart Water project (ESP32 firmware + Flutter app, fully offline over the board's SoftAP).
The ESP32 is connected to this computer on COM6 (Silicon Labs CP210x USB to UART Bridge). Use COM6 only.

GOALS
1. Professional per-tank calibration: every tank reads 0% when empty (TARE), can be tared individually, selectively or all at once,
   with a guided calibration wizard, verification, validation and persistence. Measurements must match reality.
2. Notification logic that actually works and is provable: FULL (90% or more), LOW (10% or less), Daily source switch
   (for example Ground low, so Rain takes over), plus other safety events. Alerts must reach the Android notification shade.
3. Everything is cross-checkable from the terminal on COM6.

STEP 0 (you, before spawning anyone)
a. Safety snapshot: `git tag pre-cal-notify` (or copy firmware/ and lib/ to backup/pre-cal-notify/). Tell me the tag name.
b. Update docs/CONTRACT.md to v1.1 by applying "PART 2: CONTRACT v1.1 DELTA" from this pack. Keep the old text, mark changed lines.
c. Create docs/OWNERSHIP_V2.md from "PART 4". For this task ONLY the owners listed there may edit the listed files.
d. Read docs/HARDWARE_WIRING.md. Show me a short plan and WAIT for my approval.

STEP 1 (after approval): spawn IN ONE MESSAGE, in parallel:
   F1 FW-CAL        firmware calibration, tare, filtering, NVS, serial CLI
   F2 FW-EVENTS     firmware events (full, low, switch), boot id, state JSON, wiring of F1 handlers
   A1 APP-DATA      Flutter models, service, fake server updated to contract v1.1
   A2 APP-CAL       Flutter calibration wizard and tare UI, zero and low-resolution handling in tank widgets
   A3 APP-NOTIFY    Flutter notification rewrite, background service, diagnostics screen
   Q  QA            tests and static checks
Agents work only against docs/CONTRACT.md v1.1. A1 updates tools/fake_esp32_server.dart first, so A2 and A3 can develop without the board.

STEP 2 (after F1 and F2 report a clean `pio run`): spawn G (COM6-VERIFY) to flash and cross-check from the terminal.
STEP 3 (after G passes): spawn H (FIELD-CAL) to run the guided calibration and the notification acceptance test with me.

RULES
- No hard-coded sample values. No change to Logic v2 control rules except the LOW threshold wording in the contract delta.
- Do not touch any serial port except agents G and H, and only COM6. Close any serial monitor before an upload.
- Do not run erase_flash. Do not git push.
- Never claim a notification works unless it was seen in the Android notification shade (agent H) or exercised by the integration test with the diagnostics log.
- Every agent reports: files changed, commands run and results, anything unverified, open questions.
Final report: what was verified on hardware, what was not, remaining risks.
```

---

# PART 2: CONTRACT v1.1 DELTA (apply to docs/CONTRACT.md)

## 2.1 Definitions that change
| Item | v1.0 | v1.1 |
|---|---|---|
| LOW | below 10% | **10% or less**. Clears at 20% or more. Same threshold for status chip, pump usability and the notification (one rule, so they never disagree) |
| FULL | 90% or more, clears below 85% | unchanged |
| Uncalibrated tank | status FAULT | new status **`UNCAL`**. Level is null in the app. Tank is never usable by a pump until calibrated |
| Level resolution | integer | firmware keeps a float; state carries both |
| Zero snap | none | level at or below 3% is reported as 0; level at or above 97% as 100 (applies to display level only, not to the 90% and 10% rules, which use the raw float) |

## 2.2 State message additions (keep all v1.0 fields)
```json
{
  "boot": 17,
  "lv": [0.4, 0.0, 41.3],
  "lowf": [false, true, false],
  "gs": "OK",  "rs": "LOW", "cs": "UNCAL",
  "cal": {
    "emptyCm": [11.82, 11.40, 12.44],
    "fullCm":  [3.80, 3.80, 4.20],
    "heightCm": [8.02, 7.60, 8.24],
    "ok": [true, true, false],
    "at": [1764000000, 1764000000, 0],
    "spreadCm": [0.12, 0.10, 0.00],
    "resPct": [3.7, 3.9, 0.0]
  },
  "soilCal": {"dry": 3000, "wet": 1500, "ok": false}
}
```
| Field | Meaning |
|---|---|
| `boot` | Boot counter stored in NVS, +1 on every start. Used to namespace event ids |
| `lv` | Float level percent per tank, one decimal, null (JSON `-1`) on fault. `g`,`r`,`c` stay as integer display values after zero snap |
| `lowf` | Per tank LOW latch (on at 10% or less, off at 20% or more) |
| `gs`,`rs`,`cs` | `OK`, `LOW`, `FULL`, `FAULT`, `UNCAL` |
| `cal.emptyCm` | Sensor-to-bottom distance at 0% |
| `cal.fullCm` | Sensor distance at 100% |
| `cal.heightCm` | `emptyCm - fullCm`, the measurable water height |
| `cal.spreadCm` | Noise measured at the last tare (smaller is better) |
| `cal.resPct` | Resolution: percent per 0.3 cm of noise. Over 5 means the app warns "Low resolution" |
| `cal.at` | Epoch of the last calibration (0 if never or time not synced) |

`cfg.emptyCm`, `cfg.fullCm`, `cfg.calibrated` from v1.0 stay for compatibility and mirror `cal`.

## 2.3 Calibration API (replaces the `capture` forms of v1.0 `POST /api/cal`)
`GET /api/cal` returns the `cal` and `soilCal` objects above.
`POST /api/cal` body is `{"op": "...", ...}`. The same payload can be sent as WebSocket command `{"id":9,"cmd":"cal","v":{...}}`.

| op | Fields | Effect |
|---|---|---|
| `tare` | `mask` (1 Ground, 2 Rain, 4 Recycle, 7 all) | Take 21 samples per selected tank, store the median as `emptyCm` (0%). Selected tanks only |
| `captureFull` | `mask` | Store the current median as `fullCm` (tank filled to the intended maximum) |
| `setHeight` | `tank`, `heightCm` | `fullCm = emptyCm - heightCm` (use when you know the water height; recommended) |
| `set` | `tank`, `emptyCm`, `fullCm` | Manual values |
| `reset` | `mask` | Mark tanks uncalibrated (status `UNCAL`) |
| `soilDry`, `soilWet` | none | Capture current soil raw value |

Rules, all enforced by the firmware:
- Allowed only when Daily and Garden are both OFF. Otherwise error `BUSY_CAL`.
- Sampling: 21 pings, 100 ms apart, at least 15 valid. Result is the median. Spread is the largest deviation inside the middle 80%. If spread is above 0.6 cm: error `UNSTABLE` (nothing stored).
- Valid distance 2.5 to 100 cm (configurable). Otherwise `OUT_OF_RANGE`. No echo: `NO_ECHO`.
- `heightCm` must be at least 3 cm and `fullCm` must be at least 2.5 cm (sensor blind zone). Otherwise `FULL_TOO_CLOSE` or `HEIGHT_TOO_SMALL`.
- A tank becomes `ok` only when `emptyCm` and a valid `fullCm` are both set.
- Everything persists in NVS and survives reboot.

Response (ack) contains per-tank results:
`{"t":"ack","id":9,"ok":true,"err":"","res":[{"tank":0,"emptyCm":11.82,"fullCm":3.80,"spreadCm":0.12,"samples":21,"levelNow":0.0}]}`
Error codes added: `UNSTABLE`, `NO_ECHO`, `OUT_OF_RANGE`, `FULL_TOO_CLOSE`, `HEIGHT_TOO_SMALL`, `NOT_TARED`, `BAD_MASK`.

## 2.4 Measurement pipeline (firmware)
Per tank, every sensor cycle: 5 pings 60 ms apart, discard invalid, median, then an EMA (alpha 0.35) on distance, plus a spike guard (a jump of more than 3 cm is held for up to 2 cycles before it is accepted). Level float = `(emptyCm - d) / (emptyCm - fullCm) * 100`, clamped 0 to 100. One tank is read per tick, at least 100 ms apart. Percent is by **water height**, which is linear for straight-sided tanks (document this).

## 2.5 Events (replace the event table; keep ring buffer of 30, persist nothing but the boot counter)
Event JSON: `{"t":"event","id":18,"boot":17,"ts":1764000000,"up":8040,"code":"TANK_FULL","tank":1,"to":-1,"v":91,"r":""}`
Dedupe key in the app: `boot:id` (**not** `id` alone: ids restart at 1 after every reboot).
`GET /api/events?since=ID&boot=B`: if `B` differs from the current boot, return the whole ring (older events cannot be told apart), else events with id greater than `since`.

| code | `tank` | `to` | Trigger | Re-arm |
|---|---|---|---|---|
| `TANK_FULL` | 0 to 2 | n/a | level 90% or more (float) | below 85% |
| `TANK_LOW` | 0 to 2 | n/a | level 10% or less | 20% or more |
| `DAILY_SWITCH` | from tank | to tank | Daily AUTO changed source on its own. `r` is `LOW`, `FAULT` or `RECOVERED` (Ground came back, Daily returned to Ground) | each change |
| `DAILY_NO_SOURCE` | -1 | -1 | Daily wants water but neither Ground nor Rain is usable | usable again |
| `DAILY_MANUAL_STOPPED` | tank | n/a | Daily MANUAL pump stopped because its tank is low or faulty (no silent swap) | tank usable and re-selected |
| `RECYCLE_LOW_WAIT` | 2 | n/a | Garden wants water but Recycle is not usable | usable again |
| `SENSOR_FAULT` | 0 to 2, or 3 for soil | n/a | invalid for 10 s | valid again |
| `GARDEN_TIMEOUT`, `ESTOP`, `LINK_LOST_MANUAL` | as v1.0 | | as v1.0 | |
| `CAL_DONE` | tank | n/a | tare or full captured (log only, never a notification) | |

A user-initiated change (tapping Rain in Daily Manual) is **not** a `DAILY_SWITCH`.

## 2.6 Serial CLI on COM6 (115200, newline terminated)
Also prints `SWM {"d":[..],"lv":[..],"soilRaw":N,"ds":N,"gp":b,"boot":N}` every 2 s (one JSON line, prefix `SWM `) so a script can parse it.

| Command | Effect |
|---|---|
| `help` | List commands |
| `status` | One-shot state dump |
| `dist` | 10 raw readings per tank with min, max, median |
| `cal show` | Calibration table |
| `tare 0|1|2|all|0,2` | Same rules as the API (refuses when a channel is ON) |
| `height <tank> <cm>` | `setHeight` |
| `set <tank> <empty> <full>` | Manual values |
| `cal reset <tank>|all` | Reset |
| `events` | Print the event ring |
| `notify test <code> [tank]` | Inject a synthetic event (marked `r:"TEST"`), useful for notification testing without moving water |
| `sim level <tank> <pct>|off` | Override a level for 60 s for event tests; **only while both channels are OFF**; never starts a pump |

---

# PART 3: SUB-AGENT PROMPTS

```text
PREAMBLE (all agents)
Read docs/CONTRACT.md (v1.1), docs/OWNERSHIP_V2.md, docs/HARDWARE_WIRING.md and IMPLEMENTATION_PLAN_CALIBRATION_NOTIFICATIONS.md.
Edit only files you own for this task. Do not change the contract. Parse JSON defensively. No demo values. Do not touch serial
ports unless you are agent G or H (COM6 only). Report: files changed, commands and results, unverified items, open questions.
```

## AGENT F1: FW-CAL (firmware calibration)

```text
ROLE: embedded engineer. Make the ultrasonic measurement accurate and give it professional calibration.

OWN: firmware/swm_firmware/src/cal.cpp, cal.h, sensors.cpp, sensors.h, storage.cpp, storage.h (calibration keys), serial_cli.cpp, serial_cli.h, cal_api.cpp, cal_api.h

TASKS
1. Measurement pipeline per contract 2.4: 5 pings per read, median, EMA alpha 0.35, spike guard, one tank per tick, 100 ms spacing.
   Valid range from config (default 2.5 to 100 cm). Remove the hard-coded 35 cm limit and the hard-coded EMPTY/FULL constants.
2. Per-tank calibration struct {emptyCm, fullCm, ok, calAt, spreadCm} in NVS (namespace "swm_cal"), loaded at boot. If nothing is stored, tanks are UNCAL
   (never fall back to 20/2 silently).
3. Level math with float output, clamp 0 to 100, zero snap at 3% or less to 0 and 97% or more to 100 for the DISPLAY level only; keep the raw float for event thresholds.
4. Implement calibration ops per contract 2.3: tare (mask), captureFull (mask), setHeight, set, reset, soilDry, soilWet.
   Sampling: 21 pings, 100 ms apart, at least 15 valid, median, spread = largest deviation of the middle 80%. Reject UNSTABLE (spread above 0.6 cm),
   NO_ECHO, OUT_OF_RANGE, FULL_TOO_CLOSE, HEIGHT_TOO_SMALL, NOT_TARED, BAD_MASK, BUSY_CAL. Selective masks must change ONLY the selected tanks.
   The sampling must not block the async web server for more than 2.5 s; run it in a dedicated task or chunked over loop iterations and return the result
   through the ack (A1 expects an ack after completion, up to 5 s).
5. resPct = 0.3 / heightCm * 100 (noise guess), provided in cal for the app warning.
6. Expose the interface for F2:
   struct TankReading { float distCm; float levelRaw; float levelDisp; bool valid; bool calibrated; };
   TankReading tankReading(int tank);  void calToJson(JsonObject out);  CalResult calExecute(JsonObjectConst req); bool calBusyAllowed();
   void registerCalApi(AsyncWebServer&);   // GET /api/cal, POST /api/cal (F2 calls this one line)
7. Serial CLI per contract 2.6 (help, status, dist, cal show, tare, height, set, cal reset, events via F2's accessor, notify test, sim level), plus the 2 s `SWM {...}` line.
   `sim level` and `notify test` call F2's hooks `eventInject(...)` and `simLevelOverride(...)`; declare them extern, F2 implements.
8. Host tests (pio test -e native): level math, zero snap, median and spread calculation, tare rejects unstable data, mask handling, validation rules.

DONE WHEN: `pio run` compiles clean, host tests pass, `dist` and `tare` work through a simulated serial stream in tests.
```

## AGENT F2: FW-EVENTS (firmware events and state)

```text
ROLE: embedded engineer. Make events trustworthy and complete, and expose them.

OWN: firmware/swm_firmware/src/events.cpp, events.h, control.cpp, control.h, api.cpp, api.h, config.h (thresholds only)

TASKS
1. Boot counter in NVS (namespace "swm_boot"), incremented at start, included in state (`boot`) and in every event.
2. Level rules use F1's `levelRaw` float: LOW latch on at 10 or less, off at 20 or more (`lowf`); FULL latch on at 90 or more, off below 85 (`full`).
   Status LOW uses the same latch; usability for pumps uses it too (tank not usable while the LOW latch is on). UNCAL tanks: status `UNCAL`, never usable.
3. Events per contract 2.5: TANK_FULL, TANK_LOW, DAILY_SWITCH (auto only, with r = LOW, FAULT or RECOVERED, and from/to), DAILY_NO_SOURCE,
   DAILY_MANUAL_STOPPED, RECYCLE_LOW_WAIT, SENSOR_FAULT (10 s debounce), GARDEN_TIMEOUT, ESTOP, LINK_LOST_MANUAL, CAL_DONE.
   Fire each event exactly once per episode (re-arm rules in the table). A user command that changes the Daily tank must not create DAILY_SWITCH.
   First reading after boot: if a tank is already at or above 90% or at or below 10%, fire the event once (the app dedupes by boot:id).
   Debounce: require the condition on 2 consecutive sensor cycles before firing.
4. Ring buffer of 30 with `ts` (epoch if time synced, else 0) and `up` (uptime seconds). Push events over the WebSocket the moment they occur.
   `GET /api/events?since=ID&boot=B` behaviour per contract 2.5.
5. State JSON: add boot, lv, lowf, cal, soilCal, new status values, keep every v1.0 field. Call F1's calToJson. Register F1's handlers with one call to registerCalApi.
6. Implement `eventInject(code, tank, to, v, reason)` and `simLevelOverride(tank, pct, seconds)` for the serial CLI. Both are refused unless Daily and Garden are OFF
   (simLevelOverride must never be able to start a pump).
7. Host tests: threshold crossings with noise around 90 and 10, re-arm, Daily switch Ground to Rain and back, no event on user-initiated change, event ids reset after boot but keys differ.

DONE WHEN: `pio run` clean, host tests pass, JSON field names match contract 2.2 and 2.5 exactly (add a test comparing against sample JSON in the contract).
```

## AGENT A1: APP-DATA (Flutter models, service, fake server)

```text
ROLE: Flutter engineer. Update the data layer to contract v1.1. Do this FIRST: other agents depend on the fake server.

OWN: lib/models/device_state.dart, lib/models/event.dart, lib/models/calibration.dart, lib/services/device_service.dart, esp32_device_service.dart,
     connection_manager.dart, tools/fake_esp32_server.dart, pubspec.yaml

TASKS
1. Models: boot, lv (float levels, nullable), lowf, TankStatus.uncal, Calibration {emptyCm, fullCm, heightCm, ok, calAt, spreadCm, resPct} per tank, SoilCal.
   Event model with boot, id, ts, up, code, tank, to, v, r. Dedupe key `boot:id`.
2. DeviceService additions: Future<CalResult> tare(Set<TankId>), captureFull(Set<TankId>), setHeight(TankId, double), setCalibration(TankId, double empty, double full),
   resetCalibration(Set<TankId>), captureSoil(dry or wet), Future<Calibration> fetchCalibration(), Future<List<DeviceEvent>> fetchEvents(boot, since).
   Calibration commands use an ack timeout of 8 s (sampling takes about 2.5 s).
3. Connection manager: after reconnect call fetchEvents(lastBoot, lastId). Persist lastBoot and lastId together.
4. Update tools/fake_esp32_server.dart to the full v1.1 contract: float levels, UNCAL, tare with simulated noise, validations and error codes, LOW and FULL latches,
   DAILY_SWITCH, DAILY_NO_SOURCE, DAILY_MANUAL_STOPPED, boot counter that can be bumped via /admin/reboot (ids restart), /admin/set?g=95&r=5&c=50,
   /admin/inject?code=TANK_FULL&tank=1. The fake server must reproduce the id-reset-after-reboot bug scenario so A3 and QA can test it.
5. Defensive parsing and unit tests for all new fields.

DONE WHEN: flutter analyze clean, parser tests pass, the app runs against the fake server and shows float levels and calibration data.
```

## AGENT A2: APP-CAL (Flutter calibration wizard and tare UI)

```text
ROLE: Flutter UI engineer. Build a professional, safe calibration experience. Keep the existing theme and widgets.

OWN: lib/screens/calibration/*, lib/widgets/calibration/*, lib/widgets/home/tank_card.dart (status and zero handling only), lib/widgets/tank_detail/*
     (status and calibration strip only), the "Calibration" entry card inside lib/screens/hardware/hardware_screen.dart (only that widget)

ENTRY POINTS
- Hardware tab, Sensor Calibration card: button "Calibrate tanks" opens the Calibration screen.
- Tank Detail overflow menu (the three dots): "Zero this tank" and "Calibrate this tank".
- Home banner when any tank is UNCAL: "Tank not calibrated. Calibrate now" (opens the screen).

CALIBRATION SCREEN
1. Tank selector chips: Ground, Rain, Recycle, plus "All tanks" and multi-select. A tare applies to exactly the selected tanks.
2. Live table per tank: raw distance (cm, from gd, rd, cd), level (lv, one decimal), status chip, emptyCm, fullCm, heightCm, spread, calibration date, resolution warning
   ("Low resolution: reads in steps of about X%" when resPct is above 5).
3. Buttons:
   - "Zero selected tanks (Tare)": confirmation dialog "Tanks must be empty (or at your chosen zero level), pumps off." Sends tare with mask. Shows a progress indicator for about 3 s,
     then a result card per tank: new empty distance, spread, and "Level now 0.0%". Map errors to plain text:
     UNSTABLE "Water surface is moving. Wait a few seconds and retry", NO_ECHO "No echo. Check sensor wiring and that nothing blocks it",
     OUT_OF_RANGE "Distance out of range", BUSY_CAL "Turn Daily and Garden Off first" (offer a button that does that), NOT_TARED "Zero the tank first".
   - "Set tank height": numeric field in cm (water height at 100%). Validates at least 3 cm. Shows the resulting full distance.
   - "Capture full level": for filling the tank to its maximum.
   - "Manual values" (advanced, collapsed): empty and full distance fields.
   - "Reset calibration" (confirm).
4. Verify card: user types the real water height measured with a ruler; the app shows expected height (lv times heightCm / 100), the difference in cm and percent, and a green/amber/red verdict
   (within 0.5 cm green, within 1 cm amber, else red). Stores a small local log of verifications.
5. Wizard mode "Guided calibration" for one or all tanks, step by step: 1 empty the tank and check the distance is stable; 2 tare; 3 enter tank height or fill to full and capture;
   4 add a known amount of water and verify; 5 done summary. Every step shows what the board reported.
6. Soil section: "Capture DRY (probe in air)" and "Capture WET (probe in water)".
7. Disabled states with reasons: offline, e-stop (allow), a channel is running (offer "Turn both channels Off").

OTHER UI RULES
- Status UNCAL: tank shows "Not calibrated", grey, no percentage. Never show a fake number.
- Level display uses the integer `g`, `r`, `c` (zero-snapped); the calibration screen shows `lv` with one decimal.
- LOW chip also at exactly 10%. Tank detail caption "10% or less - Protected against dry-run".

DONE WHEN: widget tests for selection logic (single, multi, all), error mapping, verdict thresholds, disabled states; flows work against the fake server including UNSTABLE and BUSY_CAL; flutter analyze clean.
```

## AGENT A3: APP-NOTIFY (notification rewrite)

```text
ROLE: Flutter engineer. Make Android notifications reliable and provable. FIRST find the real cause, then fix it.

OWN: lib/services/notification_service.dart, lib/services/background_service.dart, lib/state/event_store.dart, lib/screens/notifications_screen.dart,
     lib/screens/notification_diagnostics_screen.dart, android/app/src/main/AndroidManifest.xml, android/app/src/main/res/drawable*/ic_stat_water*, android notification config

STEP 1: DIAGNOSE (write findings in docs/NOTIFY_DIAGNOSIS.md before changing code)
Check each suspected cause and record evidence:
 a. Event dedupe by id only: ids restart at 1 after a board reboot, so new events are ignored when lastSeenId is higher. (Use boot:id.)
 b. Small icon missing or invalid (flutter_local_notifications fails silently or throws invalid_icon). Use a real drawable `ic_stat_water` (white on transparent).
 c. POST_NOTIFICATIONS never requested, or denied; channel importance set low; channel created before permission with old settings (channel settings are immutable after creation: use new channel ids `tank_alerts_v2`).
 d. initialize() not awaited before the first show().
 e. Posting from a background isolate that never initialised the plugin.
 f. Both isolates posting (duplicates) or neither (the service owns the WebSocket but the UI owns notifications).
 g. App killed or Wi-Fi switched away: no connection, so no events (expected; must be explained in the UI).
 h. Battery optimisation killing the service.
 i. Wrap every show() in try/catch and log the error.

STEP 2: IMPLEMENT
1. Single owner rule: when the Android foreground service is running it owns the WebSocket and posts all notifications; the UI isolate only displays. When no service, the UI isolate owns it.
   Dedupe with persisted keys `boot:id` (SharedPreferences, call reload() before reading in either isolate).
2. Notification matrix (channel `tank_alerts_v2`, importance max, priority high, visibility public, own notification id per code+tank so repeats update instead of stacking forever):
   | Event | Title | Body |
   | TANK_FULL | "{Tank} tank is full" | "Level {v}%. Stop filling to avoid overflow." |
   | TANK_LOW | "{Tank} tank is low" | "Level {v}%. Refill soon." |
   | DAILY_SWITCH LOW | "Daily supply switched to {To}" | "{From} tank is low ({v}%). {To} is now supplying." |
   | DAILY_SWITCH FAULT | same title | "{From} sensor fault. {To} is now supplying." |
   | DAILY_SWITCH RECOVERED | "Daily supply back on {To}" | "{From} recovered above 20%." |
   | DAILY_NO_SOURCE | "No water for daily supply" | "Ground and Rain tanks are both low." |
   | DAILY_MANUAL_STOPPED | "{Tank} pump stopped" | "Selected tank is low. Choose another tank." |
   | RECYCLE_LOW_WAIT | "Garden is waiting" | "Recycle tank is low." |
   | SENSOR_FAULT | "Sensor fault ({Tank or Soil})" | "Check sensor wiring." |
   | GARDEN_TIMEOUT, ESTOP, LINK_LOST_MANUAL | clear one-line titles | short reason |
   CAL_DONE is never notified. TANK_FULL cannot be turned off; others have toggles in Settings (default on).
3. Replay after reconnect: fetchEvents(boot, id). If more than 3 events are pending, post one summary "While you were away: ..." and still store all in the event list.
4. App-side fallback: a per-tank state machine on state.full[] and state.lowf[] flips (false to true) with a 3 s grace; if the firmware event did not arrive, post it once
   (dedupe by tank, code and 60 s window).
5. Foreground service (flutter_foreground_task): Android 14 service type `dataSync` plus permissions FOREGROUND_SERVICE and FOREGROUND_SERVICE_DATA_SYNC. Its persistent low-priority notification
   shows live values, updated every 5 s: "Ground 41% - Rain 48% - Recycle 42% - Connected". When disconnected: "Searching for SmartWater_ESP32". This is the shade notification the user sees.
   Offer the battery-optimisation exemption (permission_handler ignoreBatteryOptimizations) after the first successful connection, with a plain explanation.
6. Diagnostics screen (Settings): permission state, channel importance (read back from the system), service running, connection state, last event received, last notification posted (with any error),
   and buttons "Send test notification" (local) and one button per event type that injects a local fake event through the same pipeline. A second section "Board test" calls the fake
   or real board's `notify test` over the WebSocket command `{"cmd":"notifytest","v":{"code":"TANK_FULL","tank":1}}` (F2 handles it as `eventInject`).
7. Settings text: "Alerts arrive only while this phone is connected to the SmartWater_ESP32 Wi-Fi. Missed alerts appear when you reconnect."

DONE WHEN: docs/NOTIFY_DIAGNOSIS.md names the root cause with evidence; unit tests for dedupe with reboot (same id, different boot), re-arm, summary collapsing and the matrix texts;
integration test against the fake server: forcing 91% posts exactly one notification, 9% posts one, Ground low in Daily Auto posts DAILY_SWITCH, reboot with id reset still posts; flutter analyze clean.
```

## AGENT Q: QA

```text
ROLE: QA engineer. Own tests and static checks; do not edit production code (report defects with file and fix suggestion).

OWN: test/**, integration_test/**, firmware/test/**, docs/CAL_NOTIFY_TEST_MATRIX.md

TASKS
1. Contract conformance for v1.1 (state, cal, events, errors).
2. Firmware host tests review: noise around 90% and 10% never double-fires; selective tare changes only selected tanks; sim level cannot start a pump; DAILY_SWITCH only for automatic changes.
3. Flutter integration tests against the fake server: the full matrix in IMPLEMENTATION_PLAN section 7, including reboot id reset, offline replay, UNCAL display, tare all vs selective.
4. Static checks: no 20.0 or 2.0 default calibration constants used for levels in firmware; no Blynk; no `lastSeenId` compared without `boot`.
5. Write docs/CAL_NOTIFY_TEST_MATRIX.md with a results column.
DONE WHEN: all automated tests pass and defects are listed.
```

## AGENT G: COM6-VERIFY (after F1 and F2 build clean)

```text
ROLE: deployment and bench engineer. The ESP32 is connected on COM6 (Silicon Labs CP210x USB to UART Bridge). Use COM6 ONLY.

OWN: platformio.ini (port lines only), tools/serial_probe.py, docs/SERIAL_VERIFY_LOG.md

SAFETY: ask me to confirm the pump supply is OFF and relay loads disconnected before uploading. Do not run erase_flash.

STEPS
1. Verify COM6 exists and is CP210x (VID:PID 10C4:EA60): `pio device list` or PowerShell `Get-PnpDevice -Class Ports`. If missing: data cable, other USB port, CP210x VCP driver.
2. Make sure no program holds COM6 (Arduino Serial Monitor, PuTTY, old `pio device monitor`).
3. `pio run -e esp32dev`, then `pio run -e esp32dev -t upload` (platformio.ini: upload_port = COM6, monitor_port = COM6). If stuck on "Connecting......", ask me to hold BOOT. If errors at 460800, use 115200.
4. Write tools/serial_probe.py (pyserial): `python tools/serial_probe.py --port COM6 --seconds 30` reads the `SWM {...}` lines, prints a table (time, three distances, three levels, soil raw, ds, gp, boot), min, max, median and noise per tank, and flags
   missing sensors. `--cmd "tare all"` sends a CLI command and prints the reply. Close the port on exit.
5. Terminal cross-check: run `help`, `status`, `dist`, `cal show`. Confirm the three distances are close to the values the app shows (compare with the app's Hardware Debugger gd, rd, cd).
   If this PC can also join SmartWater_ESP32 Wi-Fi, compare against `http://192.168.4.1/api/state` (the serial and the HTTP values must agree within 0.3 cm).
6. Event path smoke test from the terminal: `notify test TANK_FULL 1`, `notify test TANK_LOW 0`, `notify test DAILY_SWITCH 0`; confirm they show in `events` and in the app event list.
7. Close the serial port when finished, so the next upload is not blocked.
8. Record everything in docs/SERIAL_VERIFY_LOG.md.
DONE WHEN: flash succeeded, the CLI responds, distances agree between serial and app, test events appear.
```

## AGENT H: FIELD-CAL (after G passes, with me present)

```text
ROLE: calibration technician and acceptance tester. Work WITH me step by step. COM6 is used only for monitoring (tools/serial_probe.py) and CLI commands.

OWN: docs/CALIBRATION_REPORT.md, docs/NOTIFY_ACCEPTANCE_REPORT.md

1. Follow IMPLEMENTATION_PLAN section 6 for each tank: tare, set height, verify against a ruler at 3 water levels, record results.
   Stop and report if verification error exceeds 1 cm or the resolution warning appears.
2. Run the notification acceptance matrix (IMPLEMENTATION_PLAN section 7): with real or simulated levels (`sim level` while both channels are Off) check FULL at 90% or more, LOW at 10% or less,
   Daily switch Ground to Rain, no source, soil fault, and replay after a board reboot. Ask me to confirm each notification appeared in the Android notification shade (screen locked and unlocked, app in the background, app swiped away with the service running).
3. Record pass or fail with evidence in the two report files.
DONE WHEN: every tank has calibration values and a verification result, and every notification row has a confirmed result.
```

---

# PART 4: FILE OWNERSHIP FOR THIS TASK (docs/OWNERSHIP_V2.md)

| Agent | Owns (edits only these) |
|---|---|
| F1 FW-CAL | `firmware/swm_firmware/src/{cal,sensors,storage,serial_cli,cal_api}.*` |
| F2 FW-EVENTS | `firmware/swm_firmware/src/{events,control,api}.*`, `config.h` thresholds |
| A1 APP-DATA | `lib/models/*`, `lib/services/{device_service,esp32_device_service,connection_manager}.dart`, `tools/fake_esp32_server.dart`, `pubspec.yaml` |
| A2 APP-CAL | `lib/screens/calibration/*`, `lib/widgets/calibration/*`, tank card and tank detail status widgets, the calibration entry card on the hardware tab |
| A3 APP-NOTIFY | `lib/services/{notification_service,background_service}.dart`, `lib/state/event_store.dart`, notifications and diagnostics screens, `AndroidManifest.xml`, notification drawables |
| Q | `test/**`, `integration_test/**`, `firmware/test/**`, `docs/CAL_NOTIFY_TEST_MATRIX.md` |
| G | `platformio.ini` port lines, `tools/serial_probe.py`, `docs/SERIAL_VERIFY_LOG.md` |
| H | `docs/CALIBRATION_REPORT.md`, `docs/NOTIFY_ACCEPTANCE_REPORT.md` |
| Lead | `docs/CONTRACT.md`, `docs/OWNERSHIP_V2.md` |

Cross-agent calls that are agreed in advance: F2 calls `registerCalApi`, `calToJson`, `tankReading` (F1). F1 calls `eventInject`, `simLevelOverride`, `eventsDump` (F2). Both are declared in headers by their owner before the other starts, and listed in the contract delta, so neither waits for the other.
