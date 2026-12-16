# Smart Water: Sub-Agent Prompt Pack (all sections at once)

How to use: paste **Part 1 (Orchestrator prompt)** into Antigravity first. It creates the shared contract file, then launches every sub-agent below **in parallel**. Each sub-agent prompt (Part 3) is self-contained and can also be pasted into its own agent manually.

Related files (already in the project): `LOGIC_V2.md` (control logic, reuse its firmware code), `SMART_WATER_OFFLINE_INTEGRATION_PROMPT.md` (background and screen data map).

---

# PART 1: ORCHESTRATOR PROMPT

```text
You are the lead engineer for the Smart Water project (ESP32 firmware + Flutter app).
GOAL: the Flutter app shows REAL data from the ESP32 over the ESP32's OWN Wi-Fi (SoftAP),
fully offline: no internet, no Blynk, no MQTT. All demo data is removed from the production path.

STEP 0 (you, before spawning anyone)
1. Create docs/CONTRACT.md containing EXACTLY the text of "PART 2: SHARED CONTRACT" from this pack.
   This file is the single source of truth. No sub-agent may edit it. If an agent needs a change,
   it reports to you; you update the contract and notify the affected agents.
2. Create the file ownership table from Part 4 in docs/OWNERSHIP.md. An agent edits ONLY files it owns.
3. Show me a short plan and WAIT for my approval.

STEP 1 (after approval): spawn these agents IN PARALLEL, in ONE message, each with its prompt from Part 3:
  A  FW-CORE        firmware control logic (Logic v2), sensors, relays, safety, NVS
  B  FW-NET         firmware SoftAP, DNS, WebSocket, REST, events, OTA, time, usage
  C  APP-DATA       Flutter models, Esp32DeviceService, connection manager, time sync, fake server
  D  APP-NOTIFY     Flutter notification service, event list, background connection
  E  APP-HOME       Home tab wiring
  F  APP-CONTROL    Control tab wiring (two-channel cards, e-stop)
  G  APP-TANK       Tank detail screen wiring
  H  APP-HARDWARE   Hardware tab + Hardware Debugger + calibration UI
  I  QA             tests, fake-server integration tests, hardware test checklist

Agents work only against docs/CONTRACT.md. The firmware and the app do NOT wait for each other:
agent C builds a fake ESP32 server (tools/fake_esp32_server.dart) that obeys the contract so
agents D to H can develop and test without the board.

STEP 2 (after A and B report a clean build): spawn agent J (FLASH-COM6) to flash the real board.
STEP 3 (after J succeeds): spawn agent K (INTEGRATION) to test the app against the real board.

RULES FOR EVERYONE
- Keep the existing state management, theme and widgets. Do not redesign screens.
- No hard-coded sample values on any screen. Until the first real message arrives show skeleton placeholders.
- A mock device service may exist only for unit tests and a debug-only toggle (default OFF).
- Never invent contract fields. Parse JSON defensively: missing or null fields must never crash.
- Every agent finishes with: files changed, what was verified (command and result), open questions.
- Do not run `git push`, do not delete files outside your ownership, do not touch any serial port
  except agents J and K, and only COM6.

When all agents are done, produce a final report: what works, what was verified on hardware,
what is still unverified, and a list of risks.
```

---

# PART 2: SHARED CONTRACT (copy verbatim into docs/CONTRACT.md)

## 2.1 Topology
- ESP32 runs SoftAP only. SSID `SmartWater_ESP32`, WPA2, password stored in NVS (default set at first flash, at least 8 chars). IP `192.168.4.1`, max 4 clients, channel 1.
- Board runs a DNS server answering every name with `192.168.4.1`, and answers `/generate_204` and `/gen_204` with HTTP 204.
- Phone joins that Wi-Fi. App talks to `ws://192.168.4.1/ws` and `http://192.168.4.1`.

## 2.2 Control model (Logic v2, from LOGIC_V2.md)
Two independent channels. A command to one never changes the other.
- DAILY owns Ground and Rain pumps. Modes: 0 off, 1 auto, 2 manual. Only one of Ground/Rain at a time. Auto: Ground first, Rain when Ground is below 10% (usable again at 20% or more). Manual: user picks Ground or Rain; if that tank is low the pump stops, no silent swap. Recycle can never be picked.
- GARDEN owns the Recycle pump. Modes: 0 off, 1 auto, 2 manual. Auto: starts at soil 35% or drier, stops at 55% or wetter, Recycle only, waits with alert if Recycle is low. Manual: Recycle runs on request regardless of soil. Max run 10 minutes, then locked until soil is wet, mode changes, or 30 minute cooldown.
- Emergency stop beats everything, stays latched, release leaves both channels OFF.
- Daily and Garden may run together (Ground or Rain, plus Recycle).
- Boot: everything OFF, relays pre-loaded OFF before pins become outputs.
- Link loss: AUTO channels keep running locally. MANUAL channels turn OFF if no heartbeat for 30 s.

## 2.3 Thresholds
low cutoff 10%, recover 20%, full alert 90%, full re-arm below 85%, soil dry 35%, soil wet 55%, max garden run 600 s, garden cooldown 1800 s.

## 2.4 State message (WebSocket push every 1 s and on any change; also `GET /api/state`)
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
         "soilDry":35,"soilWet":55,"emptyCm":[20,20,20],"fullCm":[2,2,2],
         "calibrated":[true,true,true],"soilCalibrated":true},
  "fw":"2.0.0","id":"ESP32_SWM_01"
}
```
| Field | Meaning |
|---|---|
| `g`,`r`,`c` | Ground, Rain, Recycle percent. `-1` = sensor fault |
| `gs`,`rs`,`cs` | `OK`, `LOW`, `FULL`, `FAULT` |
| `gd`,`rd`,`cd` | Raw ultrasonic distance in cm, `-1` fault |
| `full` | Per tank full latch (on at 90% or more, off below 85%) |
| `soil`,`soilRaw`,`soilSt` | Soil percent (`-1` fault), raw ADC, `DRY`/`OK`/`WET`/`FAULT` |
| `dm`,`gm` | Daily / Garden mode: 0 off, 1 auto, 2 manual |
| `dt` | Manual Daily tank: 0 none, 1 Ground, 2 Rain |
| `ds` | Daily source running: 0 none, 1 Ground, 2 Rain |
| `gp` | Recycle pump running |
| `dRun`,`gRun` | Seconds the current Daily / Recycle run has lasted |
| `use` | Seconds each pump ran today (since boot if `timeSynced` is false) |
| `lastEvt` | Id of the newest event |

## 2.5 Commands (WebSocket message or `POST /api/cmd`)
Request `{"id":123,"cmd":"daily","v":1}`  Response `{"t":"ack","id":123,"ok":true,"err":""}`

| cmd | v | Effect |
|---|---|---|
| `daily` | 0,1,2 | Daily mode |
| `dailytank` | 0 none, 1 Ground, 2 Rain (3 rejected) | Manual Daily tank |
| `garden` | 0,1,2 | Garden mode |
| `gardenpump` | 0 off, 1 on | Manual Recycle pump |
| `estop` | 1 stop, 0 release | Emergency stop |
| `hb` | any | App heartbeat every 5 s |

Error codes: `DAILY_NOT_MANUAL`, `GARDEN_NOT_MANUAL`, `RECYCLE_GARDEN_ONLY`, `ESTOP_ACTIVE`, `TANK_LOW`, `BAD_VALUE`, `BUSY_CAL`.

## 2.6 Events
`{"t":"event","id":18,"ts":1764000000,"code":"TANK_FULL","tank":1,"v":91}`
Tank index: 0 Ground, 1 Rain, 2 Recycle. Ring buffer of last 30. `GET /api/events?since=ID` returns `{"events":[...]}`.

| code | Trigger | Re-arm |
|---|---|---|
| `TANK_FULL` | level 90% or more | below 85% |
| `TANK_LOW` | below 10% | 20% or more |
| `SENSOR_FAULT` | sensor invalid for 10 s (`tank` 0..2, or 3 for soil) | valid again |
| `GARDEN_TIMEOUT` | 10 minute limit | lock cleared |
| `ESTOP` | latched | released |
| `LINK_LOST_MANUAL` | manual channel switched off by heartbeat timeout | n/a |

## 2.7 Other endpoints
| Endpoint | Purpose |
|---|---|
| `GET /api/info` | `{"id","fw","build","ssid","ip"}` |
| `GET /api/usage` | `{"today":{"g":780,"r":240,"c":1080},"timeSynced":true}` |
| `POST /api/time` | `{"epoch":1764000000,"tzMin":330}` |
| `POST /api/cal` | `{"tank":0,"empty":20.0,"full":2.0}`, `{"soilDry":3000,"soilWet":1500}`, or `{"capture":"empty\|full\|soilDry\|soilWet","tank":0}`. Allowed only when both channels are OFF, else `BUSY_CAL`. `empty` must exceed `full` by at least 5 cm |
| `POST /update` | OTA, Basic Auth, refused while any pump runs |

## 2.8 Connection rules (app side)
States: `disconnected`, `connecting`, `connected`, `stale`. No state message for 5 s means stale (values greyed with "Last updated hh:mm:ss"); 15 s means disconnected. Reconnect back-off 2, 4, 8 then every 10 s. If WebSocket fails but `GET /api/state` works, poll every 2 s and send commands by HTTP. Disconnected locks all controls with reason "Device offline". Every command waits for its `ack` for 3 s, otherwise the UI reverts. Visible state always comes from the next `state` message, never from the tap.

## 2.9 Lock reasons (priority order)
Emergency stop; Device offline; for Ground/Rain: Daily off -> "Set Daily to Manual first", Daily auto -> "Auto is ON", tank fault -> "Tank sensor fault", tank low -> "Tank low"; for Recycle: Garden off -> "Set Garden to Manual first", Garden auto -> "Auto is ON", tank fault, tank low. Recycle is labelled "Garden only".

---

# PART 3: SUB-AGENT PROMPTS

Every agent prompt starts with the same preamble. Paste the preamble plus the agent's section.

```text
PREAMBLE (all agents)
Read docs/CONTRACT.md and docs/OWNERSHIP.md first. Work only against the contract. Edit only the
files you own. Do not edit the contract. Do not touch serial ports (only agents J and K may, and
only COM6). No hard-coded demo values. Parse JSON defensively. When finished, report: files
changed, commands you ran and their results, anything unverified, and open questions for the lead.
```

## AGENT A: FW-CORE (firmware control logic)

```text
ROLE: embedded firmware engineer. You own the control side of the ESP32 firmware.
PROJECT: firmware/swm_firmware/ (PlatformIO; must also compile in Arduino IDE). The old sketch with Blynk is in the
repo root or attached; treat it as a pin and calibration reference only.

OWN: firmware/swm_firmware/src/control.cpp, control.h, sensors.cpp, sensors.h, relays.cpp, relays.h,
     config.h, storage.cpp, storage.h, lcd_ui.cpp, lcd_ui.h

TASKS
1. config.h: pins (Ground trig 13 / echo 34, Rain trig 18 / echo 35, Recycle trig 19 / echo 36, soil 32,
   relays 25 / 26 / 27, LCD I2C SDA 21 SCL 22 address 0x27 16x2), RELAY_ACTIVE_LOW true, all thresholds from the contract.
2. sensors: filtered ultrasonic read (median of 3, at least 2 valid, reject under 1 cm or over 35 cm), read ONE tank per
   control cycle at least 100 ms apart (non-blocking friendly), tank percent from per-tank empty/full distance, raw cm
   exposed, soil average of 10 samples with rail rejection (20 or below, 4075 or above) and dry/wet calibration.
3. Tank status: LOW with hysteresis 10/20, FULL latch 90/85, FAULT. Fault if not calibrated (contract 2.4 `calibrated`).
4. Implement Logic v2 exactly as in LOGIC_V2.md section 3 (updateUsability, dailyDesired, gardenDesired,
   applyOutputs with 300 ms break-before-make and 500 ms stagger, command handlers). Garden uses Recycle only.
5. Safety: relayPinInit (pre-load OFF then output), invalid sensor never starts a pump, e-stop latched, max 600 s garden run,
   30 min cooldown, manual channels off after 30 s without heartbeat (expose `void feedHeartbeat()`), AUTO keeps running.
6. Events: ring buffer of 30 with TANK_FULL, TANK_LOW, SENSOR_FAULT (10 s debounce), GARDEN_TIMEOUT, ESTOP, LINK_LOST_MANUAL.
   Expose `Event* eventsSince(uint32_t id, size_t& n)` and `uint32_t lastEventId()`.
7. Usage counters per pump in seconds; expose `void usageTick()`, reset at local midnight using `timeNowEpoch()` provided by agent B
   (declare as extern); persist to NVS when a pump stops and every 5 minutes.
8. NVS: calibration (per tank empty/full, soil dry/wet), counters. Calibration only changes when both channels are OFF.
9. Public interface for agent B (put it in control.h and keep it stable):
   struct Snapshot { ...all fields of contract 2.4 except network ones... };
   void controlInit(); void controlTick();            // call every 500 ms from loop()
   Snapshot controlSnapshot();                        // thread-safe copy
   struct Cmd { uint8_t type; int v; };               // types: daily, dailytank, garden, gardenpump, estop, hb, cal...
   bool controlSubmit(const Cmd&, char err[24]);      // validates, queues; returns false + error code from contract 2.5
   void controlApplyQueued();                         // called from loop(), executes queued commands
10. LCD (16 chars per row, exactly): screen 1 `G:40% R:44%` / `C:37% ON:G+C`; screen 2 daily and garden mode and source;
   screen 3 soil; screen 4 `AP:SmartWater` / `CLIENTS:n`; alert screens including `RAIN TANK FULL`.
11. No delay() in control paths. No Blynk code anywhere.

DONE WHEN: `pio run` compiles with zero errors for the control files (stub agent B's symbols if B is not merged yet),
unit-testable pure functions (tank status, daily/garden decisions) have host tests under firmware/test/ run with `pio test -e native`.
```

## AGENT B: FW-NET (firmware networking)

```text
ROLE: embedded networking engineer. You own the ESP32 network layer.

OWN: firmware/swm_firmware/swm_firmware.ino (or src/main.cpp), platformio.ini, src/net.cpp, net.h, api.cpp, api.h,
     timekeeper.cpp, timekeeper.h, ota.cpp, ota.h

TASKS
1. platformio.ini: env `esp32dev` (board esp32dev, framework arduino), monitor_speed 115200, upload_speed 460800 (fallback 115200),
   lib_deps: mathieucarbou/ESPAsyncWebServer, mathieucarbou/AsyncTCP, bblanchon/ArduinoJson @ ^7, marcoschwartz/LiquidCrystal_I2C
   (or the library the old sketch used). Add a second env `native` for host tests. Do NOT hard-code upload_port here:
   agent J adds `upload_port = COM6` after the build is proven.
2. SoftAP per contract 2.1 (SSID, WPA2, 192.168.4.1, 4 clients, channel 1). AP password read from NVS key `ap_pass`;
   if absent use a build-time default from a gitignored `secrets.h`.
3. DNSServer on port 53 answering every name with 192.168.4.1. Handlers for /generate_204 and /gen_204 returning 204.
4. AsyncWebSocket at /ws: push the state JSON every 1 s and on any change (seq increments), push events as they occur,
   accept command JSON, reply with ack JSON. Handlers must NEVER touch relays or control state: call controlSubmit() only.
5. REST: GET /api/state, POST /api/cmd, GET /api/events?since=, GET /api/usage, POST /api/time, GET /api/info, POST /api/cal,
   POST /update (OTA with Basic Auth, refuse if any pump running or e-stop not latched-safe: use controlSnapshot()).
   All JSON exactly as contract 2.4 to 2.7. Build JSON with ArduinoJson from controlSnapshot().
6. Timekeeper: POST /api/time stores epoch + millis; `uint32_t timeNowEpoch()`; `bool timeSynced()`; local midnight rollover with tzMin.
7. loop(): `controlApplyQueued(); controlTick() every 500 ms; ws.cleanupClients(); dns.processNextRequest();` heartbeat messages call feedHeartbeat().
8. Remove every Blynk include, define and call. Remove the old rule that WiFi loss turns relays OFF (AP mode has no router link).
9. Serial log on boot: AP SSID, IP, firmware version, free heap. Log client connect/disconnect.

DONE WHEN: `pio run` builds clean, binary size fits the OTA partition, and a host-side JSON test checks that the state JSON from
a sample Snapshot matches contract 2.4 field names exactly.
```

## AGENT C: APP-DATA (Flutter data layer)

```text
ROLE: Flutter engineer. You own models, the real device service and connection handling.

OWN: lib/models/device_state.dart, lib/models/event.dart, lib/services/device_service.dart, esp32_device_service.dart,
     connection_manager.dart, time_sync.dart, lib/services/mock_device_service.dart (tests only), tools/fake_esp32_server.dart,
     android/app/src/main/AndroidManifest.xml (cleartext + permissions), android/app/src/main/res/xml/network_security_config.xml,
     ios/Runner/Info.plist (local network keys), pubspec.yaml (dependencies, coordinate additions with D by listing them in your report)

TASKS
1. DeviceState per contract 2.4 incl. Logic v2 types: ChannelMode {off,auto,manual}, TankId, tankStatus per tank, soilStatus,
   cfg, full[3], use[3], timeSynced. Helpers isPumpOn(TankId), isTankLocked(TankId), lockReason(TankId) per contract 2.9.
   Defensive parsing: null or missing fields give safe defaults, `-1` becomes null level with FAULT status.
2. DeviceService interface: Stream<DeviceState> state; Stream<DeviceEvent> events; Stream<ConnectionStatus> connection;
   Future<CmdResult> setDailyMode(ChannelMode), setDailyTank(TankId?), setGardenMode(ChannelMode), setGardenPump(bool), setEstop(bool);
   Future<void> postTime(); Future<List<DeviceEvent>> fetchEvents(int since); Future<Usage> fetchUsage(); Future<Info> fetchInfo();
   Future<CmdResult> calibrate(...). CmdResult carries ok + error code.
3. Esp32DeviceService: WebSocket to ws://<ip>/ws (ip default 192.168.4.1, overridable from SharedPreferences), HTTP fallback,
   command ids, 3 s ack timeout then revert, 5 s heartbeat `hb`.
4. ConnectionManager per contract 2.8: states, back-off, stale and disconnected timing, Android `WiFiForIoTPlugin.forceWifiUsage(true)`
   on connect and false on disconnect, on connect call postTime, fetchInfo, fetchUsage, fetchEvents(lastSeenId).
5. Android: usesCleartextTraffic or network security config for 192.168.4.1, permissions INTERNET, ACCESS_WIFI_STATE, CHANGE_WIFI_STATE,
   ACCESS_NETWORK_STATE, POST_NOTIFICATIONS, FOREGROUND_SERVICE. iOS: NSLocalNetworkUsageDescription, NSAllowsLocalNetworking.
6. tools/fake_esp32_server.dart: a runnable Dart server on port 8080 that implements EVERYTHING in the contract (WebSocket state push
   every second, commands with Logic v2 behaviour, events including TANK_FULL at 90%, usage, time, cal). Controls via stdin or a small
   HTTP admin path (/admin/set?g=95) to force levels. Other agents use it for development; the app takes a debug-only `--dart-define=DEVICE_HOST=...`.
7. Provide the service through the app's existing DI/state management. Default is the real service. Mock only via debug toggle.

DONE WHEN: `flutter analyze` clean; unit tests for parsing, lockReason matrix, ack timeout revert, stale and disconnected timing pass;
the app runs against the fake server and shows live values.
```

## AGENT D: APP-NOTIFY (notifications and background)

```text
ROLE: Flutter engineer for notifications and background connection.

OWN: lib/services/notification_service.dart, lib/services/background_service.dart, lib/state/event_store.dart,
     lib/screens/notifications_screen.dart, android notification icons/channels config

TASKS
1. Local notifications with flutter_local_notifications. Android channels: `tank_alerts` (high importance) and `system_alerts`.
   Request POST_NOTIFICATIONS on Android 13+ at first launch with a short explanation dialog.
2. On every DeviceEvent from the service: TANK_FULL gives "Ground tank is full" / "Rain tank is full" / "Recycle tank is full",
   body "Level {v}%. Risk of overflow, stop filling." Others: low level, sensor fault, garden timeout, emergency stop,
   manual channel turned off (link lost). Per type toggles stored in SharedPreferences (TANK_FULL cannot be turned off).
3. Deduplicate by event id; persist last seen id. On reconnect, process fetchEvents(lastSeenId) in order, collapsing duplicates.
4. Fallback: if state.full[i] flips false to true and no TANK_FULL event arrived within 3 s, raise it once.
5. EventStore keeps the last 50 events locally and an unread count; the Home bell badge reads it; NotificationsScreen lists them
   (icon, title, time, tank), "Mark all read", tap opens the matching Tank Detail.
6. Background: flutter_foreground_task (Android) keeps the WebSocket alive with the screen off, with a persistent low-priority
   notification "Connected to Smart Water". Start when connected, stop when the user disconnects or exits. iOS: document
   that background delivery is not guaranteed.
7. Settings text: "Alerts arrive only while this phone is connected to the SmartWater_ESP32 Wi-Fi. Missed alerts appear when you reconnect."

DONE WHEN: widget and unit tests for dedupe, re-arm and unread count pass; with the fake server, forcing a tank to 91% raises exactly one
notification and the bell badge shows 1; flutter analyze clean.
```

## AGENT E: APP-HOME (Home tab)

```text
ROLE: Flutter UI engineer. Wire the Home tab to live data. Do NOT redesign visuals.

OWN: lib/screens/home/*, lib/widgets/home/* (tank card, pipe flow, quick actions, soil gauge, pump list, usage card)

DATA MAP (state `st` from the service)
- Connection dot on debug icon: connected green, stale amber, disconnected red.
- Greeting chip "Hi, {name} - N pumps running": N = (ds != 0 ? 1 : 0) + (gp ? 1 : 0); name from local settings; "No pumps running" at 0.
- Bell with badge: EventStore unread count; tap opens NotificationsScreen.
- Filter chips: All = 3 tanks, Daily = Ground and Rain, Garden = Recycle.
- Water Tanks mode chip: "Daily {Off|Auto|Manual} - Garden {Off|Auto|Manual}" from dm and gm (replaces "AUTO - DAILY").
- Tank fill and big percent from g, r, c; null shows "--" with FAULT chip. Animate to new values.
- Tank chip: FAULT grey; FULL green (full[i]); RUNNING lime when that tank's pump is on (ds==1 Ground, ds==2 Rain, gp Recycle);
  LOW orange; OK none.
- Pipe flow: Daily pipe animates for the running Ground/Rain; Recycle pipe animates when gp; both can animate together.
- "Supplying" pill: "Supplying: Rain", "Supplying: Recycle (Garden)", "Supplying: Ground + Recycle", else "Idle".
- Quick actions: Daily Auto (active when dm==1, tap setDailyMode(auto)); Garden Auto (active when gm==1, tap setGardenMode(auto));
  Water garden (active when gm==2 && gp; tap setGardenMode(manual) then setGardenPump(true); disabled if Recycle LOW, FAULT or e-stop);
  Stop all (setDailyMode(off) and setGardenMode(off)). Show a small spinner until the ack, revert on failure with a snackbar.
- Soil card: big percent from soil ("--" on fault); chip from soilSt (DRY orange, OK green, WET blue, FAULT grey);
  caption DRY "Soil is dry, watering needed", OK "Soil moisture optimal", WET "Soil is wet"; the two orange gauge ticks at cfg.soilDry and cfg.soilWet.
- Manage Pumps rows: switch value from isPumpOn; locked state and subtitle from lockReason (wrap text, no ellipsis cut-off);
  Recycle row subtitle shows "Garden only" when no other reason applies.
- Today's Usage: use.g, use.r, use.c seconds to minutes ("13 mins"; under 60 s show "<1 min"); note "Since boot (time not synced)" when timeSynced is false; arrow opens usage detail.
- Global banner: disconnected, e-stop, alertCode warnings (Recycle low, Garden timeout, Garden waits, sensor faults).
- Disconnected or stale: values stay but grey out with "Last updated hh:mm:ss"; all controls locked with "Device offline".
- First paint before data: skeletons, never fake numbers.

DONE WHEN: widget tests with a fake DeviceService cover every chip state and lock reason; app against the fake server updates the Home tab
within 1 second of a state change; flutter analyze clean; no hard-coded sample numbers remain (grep for 56, 52, 13 mins in lib/).
```

## AGENT F: APP-CONTROL (Control tab)

```text
ROLE: Flutter UI engineer. Replace the old single "Operating Mode" and "Control Logic" cards with the two-channel Logic v2 cards.

OWN: lib/screens/control/*, lib/widgets/control/*

LAYOUT AND DATA
- Subtitle: "Daily {mode} - Garden {mode}" and " - Pump running" when ds != 0 or gp.
- DAILY SUPPLY card (blue accent): segmented pill Off | Auto | Manual shows dm; tap setDailyMode.
  Helper text: Auto "Ground first. Rain takes over when Ground drops below {cfg.low}%." Manual "Pick Ground or Rain. Only one runs at a time."
  Manual tank buttons Ground | Rain (radio style) show dt and ds, send setDailyTank. Switching shows "Switching Ground to Rain..." until ds changes.
  Locked in Auto or Off, and when that tank is LOW or FAULT, with the lockReason visible (full text, wrapped).
  Strip "Auto is ON. Manual switches are locked." only on this card and only when dm == 1.
- GARDEN WATERING card (teal accent): pill Off | Auto | Manual shows gm; tap setGardenMode.
  Helper text: Auto "Waters when soil is {cfg.soilDry}% or drier, stops at {cfg.soilWet}%. Recycle only." Manual "Runs the Recycle pump now, regardless of soil. Stops after 10 minutes."
  Recycle PumpSwitch with run timer mm:ss from gRun (max 10:00); sends setGardenPump. Locked when Garden is Auto or Off, Recycle LOW or FAULT, e-stop, offline.
  Auto also shows live soil percent and the "waiting: Recycle low" state from alertCode.
- "Running together" chip in the header when ds != 0 and gp.
- Stop Pump button: sends dailytank 0 and gardenpump 0 (only enabled when a manual pump runs).
- Slide to emergency stop at the bottom: sends estop=1 on completed slide. When estop is true show a red banner and a "Release emergency stop" button (estop=0);
  after release both channels show Off.
- Every control: spinner until ack; on error code show a snackbar with a readable message (map codes to text); never change the visible value until the next state message confirms.
- Garden Auto timeout state: show "Garden timeout - locked until soil is wet" when alertCode is GARDEN_TIMEOUT.

DONE WHEN: widget tests cover lockReason across channel modes, tank low or fault, e-stop and offline; changing Garden never changes Daily widgets and vice versa
(test with the fake server); flutter analyze clean.
```

## AGENT G: APP-TANK (Tank Detail)

```text
ROLE: Flutter UI engineer. Wire the Tank Detail screen (Ground, Rain, Recycle) to live data.

OWN: lib/screens/tank_detail/*, lib/widgets/tank_detail/*

DATA MAP
- Big tank graphic and percent from g, r or c ("--" on fault).
- Status chip and caption from gs, rs or cs: LOW "Below {cfg.low}% - Protected against dry-run"; FULL "Tank full. Stop filling."; FAULT "No sensor reading";
  OK "Level normal".
- Pump Switch card: value from ds (Ground or Rain) or gp (Recycle); sends setDailyTank or setGardenPump; locked with lockReason (wrapped text).
- Level Sensor card: real distance gd, rd or cd ("22.4 cm distance"; "No echo" on fault) plus the status chip.
- Priority Rule card text: Ground "Daily priority 1", Rain "Daily backup", Recycle "Garden only. Never used for daily".
- Protection Limits card: "Cutoff {cfg.low}% - Recovers {cfg.rec}%" and "Max run {cfg.maxRun/60} min".
- Bottom mode strip: Ground and Rain show "Mode: Daily - {Auto|Manual|Off}" from dm; Recycle shows "Mode: Garden - {..}" from gm; "Change in Control" link opens the Control tab.
- Layout bug to fix: the Priority Rule and Protection Limits cards currently show "BOTTOM OVERFLOWED BY 1.00 PIXELS". Use IntrinsicHeight or a minimum height, and verify at text scale 1.3.
- Grey out with "Last updated" when stale; locked when offline.

DONE WHEN: widget tests for all three tanks and all chip states; golden or overflow test at text scale 1.0 and 1.3 with no overflow; flutter analyze clean.
```

## AGENT H: APP-HARDWARE (Hardware tab and Debugger)

```text
ROLE: Flutter UI engineer. Wire the Hardware tab and the Hardware Debugger and calibration UI.

OWN: lib/screens/hardware/*, lib/widgets/hardware/*, lib/screens/debugger/*

HARDWARE TAB DATA MAP
- Device ID (copy) from id. The old "MQTT Topic" row becomes "Connection" with ws://192.168.4.1/ws (copy).
- New rows: Wi-Fi network (SmartWater_ESP32 from /api/info), Connected phones (clients), Time sync (timeSynced yes/no).
- Firmware Version from fw. Uptime from up, formatted "2h 25m".
- Low-level Cutoff "{cfg.low}% (Recovers at {cfg.rec}%)". New row Full alert "{cfg.full}% (Re-arms below {cfg.fullClear}%)".
- Max Runtime Safeguard from cfg.maxRun in minutes. Soil Thresholds "Dry {cfg.soilDry}% - Wet {cfg.soilWet}%".
- Sensor Calibration card button opens the Hardware Debugger.

HARDWARE DEBUGGER
- Live raw values: gd, rd, cd, soilRaw, relay states (ds, gp), seq, message age in ms, connection state.
- Calibration section, disabled with a clear reason unless dm == 0 and gm == 0 and not offline:
  per tank "Capture EMPTY" and "Capture FULL" (POST /api/cal capture), numeric fields to type empty and full cm, validation (empty at least 5 cm above full),
  soil "Capture DRY (sensor in air)" and "Capture WET (sensor in water)". Show cfg.calibrated and soilCalibrated as checkmarks.
  Map BUSY_CAL to "Turn both channels Off before calibrating".
- "Firmware update" button opens http://192.168.4.1/update in the external browser.
- Debug-only toggle "Use mock device" (default OFF, hidden in release builds). Scenario list only works in mock mode.
- Hidden setting for the device IP (default 192.168.4.1) saved in SharedPreferences.

DONE WHEN: widget tests for each row and for the disabled calibration state; calibration flow works against the fake server; flutter analyze clean.
```

## AGENT I: QA

```text
ROLE: QA engineer. You own all test code and the hardware checklist; you do not edit production code
(report defects to the lead with the file and a suggested fix).

OWN: test/**, integration_test/**, firmware/test/**, docs/HARDWARE_TEST_CHECKLIST.md

TASKS
1. Contract conformance tests: feed the JSON samples in docs/CONTRACT.md into the app parser; feed the firmware Snapshot to the firmware JSON builder
   and compare field names and types with the contract.
2. Logic v2 scenarios against both the fake server and firmware host tests: L1 to L23 from LOGIC_V2.md section 7 that do not need hardware.
3. Integration tests (Flutter integration_test) against tools/fake_esp32_server.dart: connect, live update within 1.5 s, command ack and revert on timeout,
   stale at 5 s and disconnected at 15 s, reconnect, TANK_FULL at 90% gives one notification, e-stop latches and release leaves both channels Off,
   Garden command never changes Daily, Recycle selected for Daily is rejected with RECYCLE_GARDEN_ONLY.
4. Static checks: grep that lib/ contains no Blynk, no mqtt, no hard-coded sample values (56, 52, 13 mins, 22.4); grep firmware for Blynk and delay( in control paths.
5. docs/HARDWARE_TEST_CHECKLIST.md: the H1 to H13 table below, as a checklist with expected results and a blank result column.

H1 Boot, join Wi-Fi, open app: live values within 1 s, relays OFF. H2 Hand in front of each ultrasonic: tank % and cm change. H3 Tank at 90% or more:
notification, FULL chip, LCD alert. H4 Stay above 90 then fall below 85 and refill: one notification per fill. H5 Phone away while tank fills, then reconnect:
missed event delivered. H6 Dry soil with Garden Auto: Recycle relay ON. H7 Daily Auto plus Garden Auto, dry soil: Ground and Recycle relays ON together.
H8 Phone Wi-Fi off: AUTO keeps running, MANUAL off after 30 s. H9 Emergency stop: all relays OFF, release leaves both Off. H10 Calibrate then reboot: persists.
H11 Today's Usage matches real runtime. H12 Android with mobile data on: app still reaches the board. H13 OTA with a pump running: rejected.

DONE WHEN: all automated tests pass in CI-style commands (`flutter test`, `flutter test integration_test`, `pio test -e native`), and the report lists every defect found.
```

---

## AGENT J: FLASH-COM6 (runs after A and B build clean)

```text
ROLE: firmware deployment engineer. You flash the REAL board. The ESP32 DevKit (ESP32-WROOM-32) is connected to this computer on
COM6 through a Silicon Labs CP210x USB-to-UART bridge. Use COM6 ONLY. Never open, probe or write to any other serial port.

OWN: platformio.ini (only to add upload_port and monitor_port), docs/FLASH_LOG.md

SAFETY BEFORE FLASHING
- Confirm with me that the pump power supply is OFF or the pumps and relay loads are disconnected. (The firmware pre-loads relays OFF at boot,
  but during upload the GPIO pins float for a moment.) If I do not confirm, stop.
- Do not flash if `pio run` has warnings about the partition table or size. Report them.

STEPS
1. Verify the port exists and is the CP210x:
   - Windows PowerShell: `Get-PnpDevice -Class Ports | Where-Object { $_.FriendlyName -like "*COM6*" }` and expect "Silicon Labs CP210x USB to UART Bridge (COM6)".
   - or `pio device list` and confirm COM6 with VID:PID 10C4:EA60.
   If COM6 is missing: tell me to check the USB data cable (many cables are charge-only), try another USB port, and install the CP210x VCP driver from
   Silicon Labs (then re-plug). Do not guess another port.
2. Make sure nothing else holds COM6: close Arduino IDE Serial Monitor, PuTTY, Serial Monitor extensions and any previous `pio device monitor`.
   If upload says "could not open port COM6: Access is denied", find and stop the process holding it, and report which one.
3. Add to platformio.ini under [env:esp32dev]: `upload_port = COM6`, `monitor_port = COM6`, `monitor_speed = 115200`, `upload_speed = 460800`.
4. Build: `pio run -e esp32dev`. Must be clean.
5. Upload: `pio run -e esp32dev -t upload`.
   - If it hangs at "Connecting......": ask me to hold the BOOT button on the board (release when "Writing at" appears), then retry.
   - If it fails at 460800 (checksum or "Failed to write"): retry with upload_speed 115200.
   - Alternative with arduino-cli: `arduino-cli compile --fqbn esp32:esp32:esp32 firmware/swm_firmware` then
     `arduino-cli upload -p COM6 --fqbn esp32:esp32:esp32 firmware/swm_firmware`.
   - Alternative with esptool: `esptool.py --chip esp32 --port COM6 --baud 460800 write_flash -z 0x10000 .pio/build/esp32dev/firmware.bin`
     (only if the bootloader and partitions are already on the chip; otherwise use the PlatformIO upload).
6. Open the monitor on COM6 at 115200 (`pio device monitor -p COM6 -b 115200`), press EN/RESET on the board if there is no output, capture 20 seconds of log.
   Expected: boot banner, AP SSID `SmartWater_ESP32`, IP 192.168.4.1, firmware version 2.0.0, all relays OFF, sensor readings every cycle.
7. Close the monitor so COM6 is free for later uploads.
8. Tell me to join `SmartWater_ESP32` on a phone and open http://192.168.4.1/api/state; confirm the JSON matches docs/CONTRACT.md.
9. Write docs/FLASH_LOG.md: commands used, results, board MAC address (from esptool or the log), flash size, firmware version, problems and fixes.

NEVER: run `erase_flash` or change fuses without asking me; flash with pumps powered; use any port other than COM6.

DONE WHEN: upload reports "Hard resetting via RTS pin", the monitor log shows the expected banner, and /api/state returns valid JSON.
```

## AGENT K: INTEGRATION (runs after J succeeds)

```text
ROLE: integration tester. The real firmware is running on the board (COM6, SoftAP SmartWater_ESP32). Use COM6 only, monitor only (115200) unless I ask for a re-flash.

OWN: docs/INTEGRATION_REPORT.md (no production code; report defects to the lead with exact repro steps)

STEPS
1. With me joined to SmartWater_ESP32, point the app to the board (default host 192.168.4.1). Verify, one by one, that each value on Home, Control, Tank Detail and Hardware
   comes from the board: compare the app against `GET /api/state` and the serial log, field by field from docs/CONTRACT.md.
2. Run H1 to H13 from docs/HARDWARE_TEST_CHECKLIST.md with the pumps disconnected, asking me to perform physical actions (hand over sensors, tank water, soil in water, Wi-Fi off).
3. Specifically verify: tank full notification at 90% or more; Daily and Garden running together; emergency stop latch; manual channel off after 30 s without the app;
   calibration persists after reset; Today's Usage after time sync; Android with mobile data on still connects.
4. Check the LCD text (16 chars per row, correct pump letters).
5. Write docs/INTEGRATION_REPORT.md: pass or fail per item, logs for failures, remaining risks.

DONE WHEN: every checklist item has a result and every failure has a repro and a suggested fix.
```

---

# PART 4: FILE OWNERSHIP (copy into docs/OWNERSHIP.md)

| Agent | Owns (edits only these) |
|---|---|
| A FW-CORE | `firmware/swm_firmware/src/{control,sensors,relays,storage,lcd_ui}.*`, `config.h` |
| B FW-NET | `firmware/swm_firmware/{swm_firmware.ino or src/main.cpp}`, `platformio.ini` (J may add the port lines), `src/{net,api,timekeeper,ota}.*` |
| C APP-DATA | `lib/models/*`, `lib/services/{device_service,esp32_device_service,connection_manager,time_sync,mock_device_service}.dart`, `tools/fake_esp32_server.dart`, Android manifest and network config, iOS Info.plist, `pubspec.yaml` |
| D APP-NOTIFY | `lib/services/{notification_service,background_service}.dart`, `lib/state/event_store.dart`, `lib/screens/notifications_screen.dart` |
| E APP-HOME | `lib/screens/home/*`, `lib/widgets/home/*` |
| F APP-CONTROL | `lib/screens/control/*`, `lib/widgets/control/*` |
| G APP-TANK | `lib/screens/tank_detail/*`, `lib/widgets/tank_detail/*` |
| H APP-HARDWARE | `lib/screens/hardware/*`, `lib/widgets/hardware/*`, `lib/screens/debugger/*` |
| I QA | `test/**`, `integration_test/**`, `firmware/test/**`, `docs/HARDWARE_TEST_CHECKLIST.md` |
| J FLASH-COM6 | `platformio.ini` (port lines only), `docs/FLASH_LOG.md` |
| K INTEGRATION | `docs/INTEGRATION_REPORT.md` |
| Lead | `docs/CONTRACT.md`, `docs/OWNERSHIP.md` |

`pubspec.yaml` is shared in practice: agents D to H list any new package they need in their report, and agent C adds them, so there are no merge conflicts.

---

# PART 5: Quick COM6 checklist for you (before agent J flashes)

1. Plug the ESP32 in with a **data** USB cable. In Device Manager, under Ports (COM & LPT), you should see **Silicon Labs CP210x USB to UART Bridge (COM6)**.
2. If it shows as an unknown device or has a warning icon, install the CP210x Universal Windows Driver from Silicon Labs, then re-plug.
3. Close anything that might hold COM6 (Arduino IDE Serial Monitor, PuTTY).
4. Turn off the pump power supply for the first flash.
5. If upload hangs on "Connecting......", hold the **BOOT** button until "Writing at" appears.
