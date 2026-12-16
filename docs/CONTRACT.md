# Shared Contract (v1.0 + v1.1 Delta)

> **Contract Version**: v1.1  
> **Status**: Approved Delta applied. All v1.0 specifications are preserved; changes and additions are highlighted with `[v1.1]` tags.

---

## 2.1 Topology
- ESP32 runs SoftAP only. SSID `SmartWater_ESP32`, WPA2, password stored in NVS (default set at first flash, at least 8 chars). IP `192.168.4.1`, max 4 clients, channel 1.
- Board runs a DNS server answering every name with `192.168.4.1`, and answers `/generate_204` and `/gen_204` with HTTP 204.
- Phone joins that Wi-Fi. App talks to `ws://192.168.4.1/ws` and `http://192.168.4.1`.

---

## 2.2 Control model (Logic v2, from LOGIC_V2.md)
Two independent channels. A command to one never changes the other.
- DAILY owns Ground and Rain pumps. Modes: 0 off, 1 auto, 2 manual. Only one of Ground/Rain at a time. Auto: Ground first, Rain when Ground is 10% or less (`[v1.1]` changed from "below 10%"), usable again at 20% or more. Manual: user picks Ground or Rain; if that tank is low the pump stops, no silent swap. Recycle can never be picked.
- GARDEN owns the Recycle pump. Modes: 0 off, 1 auto, 2 manual. Auto: starts at soil 35% or drier, stops at 55% or wetter, Recycle only, waits with alert if Recycle is low. Manual: Recycle runs on request regardless of soil. Max run 10 minutes, then locked until soil is wet, mode changes, or 30 minute cooldown.
- Emergency stop beats everything, stays latched, release leaves both channels OFF.
- Daily and Garden may run together (Ground or Rain, plus Recycle).
- Boot: everything OFF, relays pre-loaded OFF before pins become outputs.
- Link loss: AUTO channels keep running locally. MANUAL channels turn OFF if no heartbeat for 30 s.

---

## 2.3 Thresholds & Definitions `[v1.1 Delta]`

| Item | v1.0 | v1.1 |
|---|---|---|
| LOW | below 10% | **10% or less**. Clears at 20% or more. Same threshold for status chip, pump usability and the notification (one rule, so they never disagree) |
| FULL | 90% or more, clears below 85% | unchanged |
| Uncalibrated tank | status FAULT | new status **`UNCAL`**. Level is null in the app. Tank is never usable by a pump until calibrated |
| Level resolution | integer | firmware keeps a float; state carries both (`g`,`r`,`c` integer zero-snapped, `lv` raw float) |
| Zero snap | none | level at or below 3% is reported as 0; level at or above 97% as 100 (applies to display level only, not to the 90% and 10% rules, which use the raw float) |

Threshold constants:
low cutoff $\le 10\%$, recover $\ge 20\%$, full alert $\ge 90\%$, full re-arm $< 85\%$, soil dry $\le 35\%$, soil wet $\ge 55\%$, max garden run 600 s, garden cooldown 1800 s.

---

## 2.4 State message (WebSocket push every 1 s and on any change; also `GET /api/state`)

### v1.0 State Schema:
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

### `[v1.1 Addition]` State Message Fields (backward-compatible superset):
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
| `boot` `[v1.1]` | Boot counter stored in NVS, +1 on every start. Used to namespace event ids (`boot:id`) |
| `lv` `[v1.1]` | Float level percent per tank, one decimal, null (`-1` in JSON) on fault/uncal. `g`,`r`,`c` stay as integer display values after zero snap |
| `lowf` `[v1.1]` | Per tank LOW latch (on at 10% or less, off at 20% or more) |
| `gs`,`rs`,`cs` | `OK`, `LOW`, `FULL`, `FAULT`, `UNCAL` (`UNCAL` added in `[v1.1]`) |
| `cal.emptyCm` `[v1.1]` | Sensor-to-bottom distance at 0% |
| `cal.fullCm` `[v1.1]` | Sensor distance at 100% |
| `cal.heightCm` `[v1.1]` | `emptyCm - fullCm`, the measurable water height |
| `cal.spreadCm` `[v1.1]` | Noise measured at the last tare (smaller is better) |
| `cal.resPct` `[v1.1]` | Resolution: percent per 0.3 cm of noise. Over 5 means the app warns "Low resolution" |
| `cal.at` `[v1.1]` | Epoch of the last calibration (0 if never or time not synced) |
| `cal.ok` `[v1.1]` | Boolean per tank indicating calibrated status |

*Note: `cfg.emptyCm`, `cfg.fullCm`, `cfg.calibrated` from v1.0 stay for backward compatibility and mirror `cal`.*

---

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
| `cal` `[v1.1]` | object `v` | Calibration command payload (see 2.7) |
| `notifytest` `[v1.1]` | object `v` | Test notification injection (`{"code":"TANK_FULL","tank":1}`) |

Error codes: `DAILY_NOT_MANUAL`, `GARDEN_NOT_MANUAL`, `RECYCLE_GARDEN_ONLY`, `ESTOP_ACTIVE`, `TANK_LOW`, `BAD_VALUE`, `BUSY_CAL`, `UNSTABLE`, `NO_ECHO`, `OUT_OF_RANGE`, `FULL_TOO_CLOSE`, `HEIGHT_TOO_SMALL`, `NOT_TARED`, `BAD_MASK`.

---

## 2.6 Events `[v1.1 Delta]`
Event JSON: `{"t":"event","id":18,"boot":17,"ts":1764000000,"up":8040,"code":"TANK_FULL","tank":1,"to":-1,"v":91,"r":""}`  
Dedupe key in the app: `boot:id` (**not** `id` alone; event IDs restart at 1 after every reboot).  
`GET /api/events?since=ID&boot=B`: if `B` differs from the current boot, return the whole ring (older events cannot be told apart), else events with id greater than `since`. Ring buffer of last 30 events.

| code | `tank` | `to` | Trigger | Re-arm |
|---|---|---|---|---|
| `TANK_FULL` | 0 to 2 | n/a | level 90% or more (float) | below 85% |
| `TANK_LOW` | 0 to 2 | n/a | level 10% or less | 20% or more |
| `DAILY_SWITCH` `[v1.1]` | from tank | to tank | Daily AUTO changed source on its own. `r` is `LOW`, `FAULT` or `RECOVERED` (Ground came back, Daily returned to Ground) | each change |
| `DAILY_NO_SOURCE` `[v1.1]` | -1 | -1 | Daily wants water but neither Ground nor Rain is usable | usable again |
| `DAILY_MANUAL_STOPPED` `[v1.1]` | tank | n/a | Daily MANUAL pump stopped because its tank is low or faulty (no silent swap) | tank usable and re-selected |
| `RECYCLE_LOW_WAIT` `[v1.1]` | 2 | n/a | Garden wants water but Recycle is not usable | usable again |
| `SENSOR_FAULT` | 0 to 2, or 3 for soil | n/a | invalid for 10 s | valid again |
| `GARDEN_TIMEOUT` | n/a | n/a | 10 minute limit | lock cleared |
| `ESTOP` | n/a | n/a | latched | released |
| `LINK_LOST_MANUAL` | n/a | n/a | manual channel switched off by heartbeat timeout | n/a |
| `CAL_DONE` `[v1.1]` | tank | n/a | tare or full captured (log only, never a notification) | n/a |

*Note: A user-initiated manual change (e.g. tapping Rain in Daily Manual) is **not** a `DAILY_SWITCH`.*

---

## 2.7 Calibration API `[v1.1 Delta]`
`GET /api/cal` returns the `cal` and `soilCal` objects.  
`POST /api/cal` body is `{"op": "...", ...}`. The same payload can be sent as WebSocket command `{"id":9,"cmd":"cal","v":{...}}`.

| op | Fields | Effect |
|---|---|---|
| `tare` | `mask` (1 Ground, 2 Rain, 4 Recycle, 7 all) | Take 21 samples per selected tank, store median as `emptyCm` (0%). Selected tanks only |
| `captureFull` | `mask` | Store current median as `fullCm` (tank filled to intended maximum) |
| `setHeight` | `tank`, `heightCm` | `fullCm = emptyCm - heightCm` (recommended when water height is known) |
| `set` | `tank`, `emptyCm`, `fullCm` | Manual distance values |
| `reset` | `mask` | Mark tanks uncalibrated (status `UNCAL`) |
| `soilDry`, `soilWet` | none | Capture current soil raw value |

Rules enforced by firmware:
- Allowed only when Daily and Garden are both OFF. Otherwise error `BUSY_CAL`.
- Sampling: 21 pings, 100 ms apart, at least 15 valid. Result is median. Spread = largest deviation of middle 80%. If spread > 0.6 cm: error `UNSTABLE` (nothing stored).
- Valid distance 2.5 to 100 cm. Otherwise `OUT_OF_RANGE`. No echo: `NO_ECHO`.
- `heightCm` must be $\ge 3$ cm and `fullCm` must be $\ge 2.5$ cm (sensor blind zone). Otherwise `FULL_TOO_CLOSE` or `HEIGHT_TOO_SMALL`.
- Tank becomes `ok` only when both `emptyCm` and valid `fullCm` are set.
- All calibration persists in NVS (`swm_cal`) across reboots.

Ack response:  
`{"t":"ack","id":9,"ok":true,"err":"","res":[{"tank":0,"emptyCm":11.82,"fullCm":3.80,"spreadCm":0.12,"samples":21,"levelNow":0.0}]}`

---

## 2.8 Serial CLI on COM6 `[v1.1]` (115200 baud, newline terminated)
Periodic broadcast: `SWM {"d":[..],"lv":[..],"soilRaw":N,"ds":N,"gp":b,"boot":N}` every 2 s (prefix `SWM `).

| Command | Effect |
|---|---|
| `help` | List commands |
| `status` | One-shot state dump |
| `dist` | 10 raw readings per tank with min, max, median |
| `cal show` | Calibration table |
| `tare 0|1|2|all|0,2` | Same rules as API (refuses when any channel is ON) |
| `height <tank> <cm>` | `setHeight` |
| `set <tank> <empty> <full>` | Manual values |
| `cal reset <tank>|all` | Reset |
| `events` | Print event ring |
| `notify test <code> [tank]` | Inject synthetic event (`r:"TEST"`) |
| `sim level <tank> <pct>|off` | Override level for 60 s; only while both channels are OFF; never starts a pump |

---

## 2.9 Other endpoints & Connection Rules
- `GET /api/info`: `{"id","fw","build","ssid","ip"}`
- `GET /api/usage`: `{"today":{"g":780,"r":240,"c":1080},"timeSynced":true}`
- `POST /api/time`: `{"epoch":1764000000,"tzMin":330}`
- `POST /update`: OTA, Basic Auth, refused while any pump runs.
- **Connection rules**: `disconnected`, `connecting`, `connected`, `stale` (no state for 5 s). Disconnected locks controls with reason "Device offline".
- **Lock reasons (priority order)**:
  1. Emergency stop -> "Emergency stop"
  2. Device offline -> "Device offline"
  3. Ground/Rain: Daily off -> "Set Daily to Manual first", Daily auto -> "Auto is ON", tank fault -> "Tank sensor fault", tank uncalibrated -> "Tank not calibrated", tank low -> "Tank low"
  4. Recycle: Garden off -> "Set Garden to Manual first", Garden auto -> "Auto is ON", tank fault -> "Tank sensor fault", tank uncalibrated -> "Tank not calibrated", tank low -> "Tank low". Recycle labelled "Garden only".
