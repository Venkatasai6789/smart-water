# Implementation Plan: Tank Calibration (Tare) and Notification Logic

Companion to `CALIBRATION_NOTIFICATION_PROMPT_PACK.md`. This file is the plan the IDE and agents follow. Place it in the repo root so every agent can read it.

---

## 1. Goals and success criteria

| # | Goal | Measurable result |
|---|---|---|
| G1 | Empty tanks read 0% | After tare, an empty tank shows 0.0% (display 0%) and stays there for 5 minutes with no drift above 1% |
| G2 | Tare one, some or all tanks | Selecting Ground only changes Ground's calibration; Rain and Recycle values are byte-identical afterwards |
| G3 | Accurate measurement | At three known water heights per tank, the app's height differs from a ruler by 0.5 cm or less (green) or 1 cm or less (amber) |
| G4 | FULL notification | At 90% or more, one notification in the Android shade within 3 seconds of the board event |
| G5 | LOW notification | At 10% or less, one notification within 3 seconds |
| G6 | Daily switch notification | In Daily Auto, when Ground drops to LOW and Rain takes over, one "Daily supply switched to Rain" notification; and one when Ground recovers |
| G7 | Reliable delivery | Works with the screen locked, the app in the background and the app swiped away (foreground service running); missed events show on reconnect |
| G8 | Verifiable from terminal | `tools/serial_probe.py` on COM6 shows the same distances and levels as the app |

---

## 2. Root-cause analysis (prove each before fixing)

### 2.1 Wrong levels (41%, 48%, 42% on empty tanks)
- The firmware still has `EMPTY_DISTANCE_CM = 20` and `FULL_DISTANCE_CM = 2` hard-coded.
- Back-calculation, `d = 20 - level x 18 / 100`: Ground about 12.6 cm, Rain about 11.4 cm, Recycle about 12.4 cm. These are the real sensor-to-bottom distances, so the sensors work and the calibration is wrong.
- Consequence: the tanks are only about 10 cm deep (empty 11 to 13 cm, full around 3 to 4 cm). That is a small prototype tank, so resolution matters (section 3.4).
- Fix: a per-tank zero (tare), stored in NVS, and an `UNCAL` state so a fake default is never used again.

### 2.2 Notifications not appearing
Ranked by likelihood. The agent confirms each with evidence and writes `docs/NOTIFY_DIAGNOSIS.md`.

| # | Suspected cause | How to check |
|---|---|---|
| 1 | The app dedupes events by id only. Event ids restart at 1 on every board reboot, and the board was rebooted during flashing, so new events look "already seen" | Fake server `/admin/reboot`, then inject an event: the old code drops it |
| 2 | Missing or invalid small icon, so `show()` fails silently | Run `adb logcat` while posting a test notification, look for `invalid_icon` or `PlatformException` |
| 3 | Notification permission not granted (Android 13 and above) or channel importance low or disabled | Diagnostics screen shows permission and channel importance; `adb shell dumpsys notification` |
| 4 | Channel created earlier with low importance (cannot be changed in code later) | Use a new channel id `tank_alerts_v2` |
| 5 | Plugin not initialised in the background isolate, or notifications posted from the UI isolate while the service holds the connection | Check which isolate posts; apply the single-owner rule |
| 6 | The firmware never emits the event (switch, low) | Serial `events` command, or `notify test` from the CLI |
| 7 | Battery optimisation kills the service | `adb shell dumpsys deviceidle whitelist`, behaviour after 10 minutes with the screen off |
| 8 | Phone not on the board's Wi-Fi, so no events | Expected. Must be visible in the UI and settings text |

### 2.3 Missing events
- `DAILY_SWITCH`, `DAILY_NO_SOURCE`, `DAILY_MANUAL_STOPPED`, `RECYCLE_LOW_WAIT` do not exist in the firmware today. They are added in contract v1.1.

### 2.4 Soil fault banner
- Not part of this change. The soil value is invalid (outside 20 to 4075 raw). Check the sensor wiring (`HARDWARE_WIRING.md` section 5), then capture dry and wet values. The `SENSOR_FAULT` notification covers it.

---

## 3. Design decisions

### 3.1 Decisions (change any, tell the agents)

| # | Decision | Reason |
|---|---|---|
| D1 | LOW is 10% **or less** (recover at 20%), the same latch for chip, pump cutoff and notification | You expect an alert at 10%. One rule means chip, pump and alert never disagree. The old rule was "below 10" |
| D2 | FULL stays 90% or more, re-arm below 85% | Your requirement |
| D3 | Uncalibrated tanks are `UNCAL`, never usable | A fake default caused the wrong values. The cost is that a tank cannot supply water until calibrated |
| D4 | Percent is by **water height** | Correct for straight-sided tanks; volume differs for tapered or round-bottom tanks |
| D5 | Tare defines 0% as the current surface, including any film of water on the bottom | Matches how you described the tanks |
| D6 | Calibration only allowed when both channels are Off | Prevents a pump starting or stopping because the level jumps during calibration |
| D7 | Event dedupe key is `boot:id` | Ids restart on reboot |
| D8 | Daily switch alerts only for automatic changes | You did not tap anything; user taps need no alert |
| D9 | No cloud push. Alerts need the phone on the board's Wi-Fi; a foreground service keeps the link alive in the background | The system is offline by design |
| D10 | Display zero snap: 3% or less shows 0, 97% or more shows 100. Event rules use the raw float | Removes flicker like 0, 1, 0, 2 on an empty tank without hiding real events |

### 3.2 Measurement pipeline
5 pings per read (60 ms apart) leads to a median, then an EMA (alpha 0.35), then a spike guard (a jump over 3 cm held for up to 2 cycles). One tank per tick, 100 ms apart. Level float `(empty - d) / (empty - full) x 100`, clamped.

### 3.3 Tare algorithm
21 pings, 100 ms apart, at least 15 valid, median becomes `emptyCm`. Spread is the largest deviation inside the middle 80%. Reject above 0.6 cm (`UNSTABLE`). Store to NVS. If `fullCm` is not valid (height under 3 cm), the tank stays `UNCAL` until height or full is set.

### 3.4 Resolution warning (important for 10 cm tanks)
With about 8 cm of measurable height, a 0.3 cm ultrasonic wobble is about 3.7%. Zero snap at 3% and the 3 s event debounce absorb most of it. The app warns when `resPct` is above 5. To improve: mount the sensor lower so the measurable height is larger (while keeping full at least 3 cm from the sensor), or use a deeper tank.

---

## 4. Architecture

```text
Phone app (Flutter)                       ESP32 firmware
 UI -> Calibration screen  --WS/HTTP-->    cal_api -> cal (tare, height, set) -> NVS
 UI -> Home/Tank widgets   <--state 1 s--  events (FULL, LOW, SWITCH...) + state JSON
 Foreground service  <-----events push---  event ring (30) + boot counter
   |-> notifications (single owner)        serial_cli (COM6) -> same cal/events functions
   |-> persistent shade notification
Terminal (COM6, 115200)  <---- SWM {...} lines, CLI commands
```

---

## 5. Phases

| Phase | What happens | Who | Gate to continue |
|---|---|---|---|
| 0 | Snapshot (`git tag pre-cal-notify`), apply contract v1.1, ownership file, user approves the plan | Lead | Approval |
| 1 | **Parallel build:** F1 firmware calibration, F2 firmware events, A1 data layer plus fake server, A2 calibration UI, A3 notifications, Q tests | 6 agents | Each reports clean build and unit tests |
| 2 | Integration against the fake server (no hardware): full test matrix rows marked "fake" | Q, A1 to A3 | All "fake" rows pass |
| 3 | Flash COM6, terminal cross-check, event smoke test | G | `dist` matches the app, test events appear |
| 4 | Field calibration of three tanks with you (section 6) | H | Verification within 1 cm for all tanks |
| 5 | Notification acceptance on the real phone (section 7) | H | Every row confirmed by you in the shade |
| 6 | Sign-off and final report | Lead | All goals G1 to G8 met |

Estimated effort for the agents: phase 1 is the longest; phases 3 to 5 depend on you being at the hardware (about 45 to 60 minutes).

Rollback: `git checkout pre-cal-notify` for code; calibration in NVS can be wiped with the CLI `cal reset all` (the board returns to UNCAL, not to the old 20/2 defaults).

---

## 6. Field calibration procedure (per tank; do all three)

Pumps disconnected or supply off, Daily and Garden Off. Use a ruler or caliper.

1. **Mount check.** Sensor faces straight down, at least 3 cm from walls, nothing in the beam. Tank is empty (or at the level you want to call 0%, for example a water film).
2. **Open the Calibration screen**, select the tank. Check the live distance is steady (changes under 0.3 cm). Wait if the surface is moving.
3. **Tare.** Tap "Zero selected tanks". Expect: result card with new empty distance (about 11 to 13 cm for your tanks), spread under 0.3 cm, level 0.0%.
   Terminal cross-check: `tare 0` (Ground), `dist` shows the same distance.
4. **Set the height.** Measure the maximum water height you want to call 100% (for example 8 cm), enter it with "Set tank height". The full distance is `empty - height` and must be at least 2.5 cm (prefer 3 to 4 cm).
5. **Verify at three levels.** Add water to about 25%, 50% and 90% of that height. At each level measure the real water height with the ruler, type it into the Verify card, and note the verdict. Target: within 0.5 cm (green). Record the numbers in `docs/CALIBRATION_REPORT.md`.
6. **Check 90% and 10% behaviour.** At 90% or more, the FULL chip appears; at 10% or less, the LOW chip appears (see section 7 for the alerts).
7. **Reboot test.** Press EN on the board; the tank still shows the same calibration (persistence) and no `UNCAL`.
8. **Repeat for the other tanks.** To zero several at once, select them (or "All tanks") and tap tare once. Check that unselected tanks did not change (compare the table before and after).

If a verification is off by more than 1 cm: re-check sensor alignment and repeat the tare with a calmer surface; check for a tilted sensor, water ripples, foam or a wall within 3 cm.

---

## 7. Test matrix (also used by QA, agent H and the integration tests)

Legend: **F** = automated against the fake server. **B** = on the real board and phone.

| # | Scenario | Expected | F | B |
|---|---|---|---|---|
| T1 | Fresh board, no calibration | All tanks `UNCAL`, no numbers, banner "Tank not calibrated" | x | x |
| T2 | Tare Ground only | Only Ground calibration changes; Rain and Recycle identical | x | x |
| T3 | Tare selected pair (Ground and Recycle) | Exactly those two change | x | x |
| T4 | Tare all | All three read 0.0%, display 0% | x | x |
| T5 | Tare with moving water | Error `UNSTABLE`, nothing stored | x | x |
| T6 | Tare with a channel running | Error `BUSY_CAL`, offer "Turn Off", nothing changes | x | x |
| T7 | Unplug one sensor, tare it | `NO_ECHO`, other tanks unaffected | x | x |
| T8 | Reboot after calibration | Values persist, `boot` increments | x | x |
| T9 | Verify at 3 heights | Within 0.5 cm green, 1 cm amber | | x |
| T10 | Level crosses 90% upward | `TANK_FULL` once; notification once | x | x |
| T11 | Level wobbles 89 to 91 | No repeat until it falls below 85 and rises again | x | x |
| T12 | Level crosses 10% downward | `TANK_LOW` once; notification once; chip LOW | x | x |
| T13 | Level exactly 10.0% | LOW (10 or less) | x | x |
| T14 | Daily Auto, Ground at 9%, Rain 50% | Relay changes Ground to Rain; `DAILY_SWITCH` r=LOW; notification "Daily supply switched to Rain" | x | x |
| T15 | Ground rises to 20% or more | `DAILY_SWITCH` r=RECOVERED; notification "back on Ground" | x | x |
| T16 | Both Ground and Rain low in Daily Auto | `DAILY_NO_SOURCE`; notification | x | x |
| T17 | Daily Manual on Ground, Ground falls to LOW | Pump stops; `DAILY_MANUAL_STOPPED`; no swap to Rain | x | x |
| T18 | User taps Rain in Daily Manual | No `DAILY_SWITCH` notification | x | x |
| T19 | Garden Auto, Recycle low | `RECYCLE_LOW_WAIT`; Daily unaffected | x | x |
| T20 | Soil sensor unplugged | `SENSOR_FAULT` (soil) after 10 s; notification | x | x |
| T21 | Board reboots, then a new event | Notification still arrives (boot:id key) | x | x |
| T22 | Phone out of Wi-Fi when a tank fills, reconnect | Missed events replayed; more than 3 collapse into one summary | x | x |
| T23 | App in background, screen locked | Notification appears with sound and heads-up | | x |
| T24 | App swiped away, service running | Notification still appears | | x |
| T25 | Notification permission denied | Diagnostics screen explains; a banner asks to enable | x | x |
| T26 | Shade notification text | Shows live "Ground x% - Rain y% - Recycle z%" and updates every 5 s | | x |
| T27 | `notify test TANK_FULL 1` from COM6 terminal | Appears in event list and as notification | | x |
| T28 | Serial and app agree | `dist` and the app's gd, rd, cd differ by 0.3 cm or less | | x |
| T29 | `sim level 0 95` while channels Off | FULL event; pump never starts; override ends after 60 s | x | x |
| T30 | `sim level` while a channel runs | Refused | x | x |

Pass rule: every row passes on its applicable columns. Failures are recorded with evidence (log, screenshot, serial output).

---

## 8. COM6 terminal cross-check (how the IDE does it)

Prerequisite: ESP32 on COM6 (Silicon Labs CP210x USB to UART Bridge). Close other serial programs first.

```text
pio device list                                   # confirm COM6, VID:PID 10C4:EA60
pio device monitor -p COM6 -b 115200              # live log; Ctrl+C to leave (frees the port)
python tools/serial_probe.py --port COM6 --seconds 30
python tools/serial_probe.py --port COM6 --cmd "cal show"
python tools/serial_probe.py --port COM6 --cmd "tare 0"
python tools/serial_probe.py --port COM6 --cmd "dist"
python tools/serial_probe.py --port COM6 --cmd "events"
python tools/serial_probe.py --port COM6 --cmd "notify test TANK_FULL 1"
```

Cross-check rules:
- The three distances in `dist` must agree with the app's Hardware Debugger (gd, rd, cd) within 0.3 cm.
- After `tare`, `cal show` must list the new empty distance and the app must show 0.0% for that tank.
- Never keep `pio device monitor` open when uploading: the upload fails with "Access is denied".
- If the PC joins the `SmartWater_ESP32` Wi-Fi, `http://192.168.4.1/api/state` can be compared with the serial values at the same moment.

---

## 9. Risks and mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| Small tank (about 8 cm of height) gives coarse percentages | Alerts may fire at 88% or 92% instead of exactly 90% | Zero snap, 3 s debounce, resolution warning, mounting advice, document the tolerance |
| Android kills the background service | Missed alerts | Foreground service with persistent notification, battery exemption prompt, replay on reconnect |
| Event ring is RAM only | Events lost on reboot | The app stores received events; `boot` makes new events distinguishable |
| Calibration sampling blocks the web server | App appears frozen for 3 s | Sampling in a task or chunks, ack after completion, UI shows progress |
| LOW now 10% or less changes pump behaviour slightly | A tank at exactly 10% no longer supplies water | Decision D1, easy to revert in `config.h` |
| UNCAL blocks pumps until calibration | System idle after a reset | Banner and wizard; this is intended behaviour |
| `sim level` misuse | False events | Only with both channels Off, auto-expires after 60 s, marked in the log |
| Phone Wi-Fi without internet drops the network | No connection, no alerts | Already handled with forced Wi-Fi usage and DNS captive trick in the earlier pack |

---

## 10. Definition of done

1. All three tanks calibrated, report in `docs/CALIBRATION_REPORT.md`, each verified within 1 cm at three levels.
2. Tare works for one, some and all tanks (T2 to T4 pass on hardware).
3. FULL, LOW and Daily-switch notifications confirmed in the Android shade (T10 to T16, T21 to T24).
4. `docs/NOTIFY_DIAGNOSIS.md` names the original root cause with evidence.
5. Terminal cross-check log in `docs/SERIAL_VERIFY_LOG.md` shows serial and app agreement.
6. `flutter analyze` clean, `flutter test` and `pio test -e native` pass.
7. Final report lists anything not verified.
