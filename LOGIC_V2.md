# Smart Water: Control Logic v2 (Daily and Garden run independently)

This document **supersedes** the control logic in the earlier files:

| File | Sections replaced by this document |
|---|---|
| `README.md` | 1 (control modes table), 2 (A2, A4, A5), 5 (all), 6 (S1), 7.2 (screens 1 and 2), 8.2 and 8.3 (topics and state JSON), 12 (tests T7 to T19) |
| `FLUTTER_UI_PROMPT_GUIDE.md` | 3.1 to 3.3 (rules and data), Prompts 3, 6, 7, 8 and 13 (logic parts) |

Use the **Antigravity patch prompt in section 6** to bring the Flutter side in line.

---

## 1. Why Recycle never ran, and why Daily turned off

Three design mistakes in the current sketch cause both symptoms.

### 1.1 One mode for the whole system

```cpp
OperatingMode operatingMode = MODE_OFF;   // OFF, DAILY or GARDEN: only ONE at a time
```

Choosing GARDEN means DAILY is no longer running, so Ground and Rain stop. There is no state where both are active.

### 1.2 One active source

```cpp
int activeSource = SOURCE_NONE;           // only ONE pump can exist

void activateSource(int source) {
  ...
  allRelaysOff();                         // every switch kills ALL other pumps
  ...
}
```

Even if both modes had been allowed, turning on any pump first turns every other pump off.

### 1.3 Mode changes switch everything off

```cpp
BLYNK_WRITE(V10) {
  ...
  allRelaysOff();                         // changing mode stops the other channel too
}
```

### 1.4 Garden also borrowed Ground and Rain

```cpp
int selectAutomaticGardenSource() {
  if (isSourceAvailable(SOURCE_RECYCLE)) return SOURCE_RECYCLE;
  return selectDailySource();             // fallback uses the DAILY pumps
}
```

With independent channels this would fight with Daily for the same pump, so it is removed.

---

## 2. The new logic

### 2.1 Two independent channels

| Channel | Pumps it owns | Modes |
|---|---|---|
| **Daily** | Ground, Rain (only one of these two at a time) | OFF, AUTO, MANUAL |
| **Garden** | Recycle | OFF, AUTO, MANUAL |

**Golden rule R1: a command for one channel never changes the other channel.**

### 2.2 Behaviour

| Channel | Mode | Behaviour |
|---|---|---|
| Daily | OFF | Ground and Rain off |
| Daily | AUTO | **Ground first.** Rain only when Ground is unusable (below 10%, back above 20%). Both unusable: pumps off, alert. |
| Daily | MANUAL | The user picks Ground **or** Rain (or none). If the picked tank is low or faulty, the pump stops, with no silent swap. Recycle cannot be picked. |
| Garden | OFF | Recycle off |
| Garden | AUTO | Starts when soil is dry (35% or below), stops when wet (55% or above). Uses **Recycle only**. If Recycle is low, it waits and shows an alert. Max run 10 min, then a lock until the soil is wet, the mode changes, or a 30 min cooldown ends. |
| Garden | MANUAL | The Recycle pump switch runs now, **regardless of soil**. Stops at 10 min max, or when Recycle is low, or when the user switches it off. |
| both | any | **Emergency stop** turns everything off, stays latched, and beats everything. |

### 2.3 What can run together

| Daily pump | Recycle pump | Allowed |
|---|---|---|
| Ground or Rain | Recycle | **Yes (new)** |
| Ground | Rain | **No.** Daily takes one source at a time. |

### 2.4 Which switches lock

| Switch | Locked when |
|---|---|
| Ground / Rain | Emergency stop, device offline, Daily is OFF ("Set Daily to Manual"), **Daily is AUTO ("Auto is ON")**, that tank is low or faulty |
| Recycle | Emergency stop, device offline, Garden is OFF ("Set Garden to Manual"), **Garden is AUTO ("Auto is ON")**, Recycle is low or faulty |

Auto on one channel locks only that channel's manual switches. Recycle is no longer "locked in Daily mode", because Recycle was never part of Daily. The UI simply labels it "Garden only".

### 2.5 Assumptions made (change any of them if wrong)

| # | Assumption | If you disagree |
|---|---|---|
| L1 | **Auto/Manual is per channel**, not one global switch. A global Manual switch would stop Daily Auto whenever you water the garden by hand, which is exactly the bug you reported. | Say so and the global version can be restored |
| L2 | Daily and Garden use **separate outlet lines**, and the power supply handles two motors. | Set `ALLOW_PARALLEL_PUMPS = false` (section 3.3). Garden then waits while Daily runs. |
| L3 | In Daily Manual, **only one of Ground or Rain** runs at a time. | Allowing both is a small change, but it needs both pumps to share a line safely. |
| L4 | Garden uses **Recycle only**, with no fallback to Ground or Rain. | Fallback can be added back, but then Daily and Garden may compete for one pump. |
| L5 | At boot everything is **OFF** (both channels OFF). Channels are not restored after a power cut. | A saved-state option can be added. |
| L6 | If the link is lost, **AUTO channels keep running locally**, and **MANUAL channels switch OFF** (nobody is confirming them). | Easy to change |
| L7 | Emergency stop release leaves both channels OFF. | n/a |

---

## 3. Firmware: corrected control code

Replace the old mode, source and relay code with the following. Sensing, calibration and the LCD helpers from `README.md` sections 4 and 7 stay.

### 3.1 State

```cpp
enum ChannelMode : uint8_t { CH_OFF = 0, CH_AUTO = 1, CH_MANUAL = 2 };
enum Tank        : uint8_t { T_GROUND = 0, T_RAIN = 1, T_RECYCLE = 2 };

ChannelMode dailyMode      = CH_OFF;
ChannelMode gardenMode     = CH_OFF;
int         dailyManualTank = -1;       // T_GROUND, T_RAIN or -1 (none)
bool        gardenManualOn  = false;
bool        estopLatched    = false;

float level[3]  = {-1, -1, -1};         // percent, -1 = sensor fault
bool  usable[3] = {false, false, false};
bool  needInit[3] = {true, true, true};

const float TANK_LOW_CUTOFF = 10.0;
const float TANK_RECOVER_AT = 20.0;
const bool  ALLOW_PARALLEL_PUMPS = true;   // false if all pumps share ONE outlet line

const unsigned long DAILY_SWITCH_GAP_MS = 300;   // Ground <-> Rain break-before-make
const unsigned long POWER_STAGGER_MS    = 500;   // never energise two relays at once
const unsigned long GARDEN_COOLDOWN_MS  = 30UL * 60UL * 1000UL;
```

### 3.2 Tank usability with hysteresis (run after every level update)

```cpp
void updateUsability() {
  for (int t = 0; t < 3; t++) {
    float l = level[t];

    if (l < 0 || !cal[t].calibrated) {      // fault or uncalibrated: never usable
      usable[t] = false;
      needInit[t] = true;
      continue;
    }
    if (needInit[t]) {                      // first good reading
      usable[t] = (l >= TANK_LOW_CUTOFF);
      needInit[t] = false;
      continue;
    }
    if (usable[t]  && l <  TANK_LOW_CUTOFF) usable[t] = false;
    if (!usable[t] && l >= TANK_RECOVER_AT) usable[t] = true;
  }
}
```

### 3.3 What each channel wants

```cpp
// ---------- DAILY: returns T_GROUND, T_RAIN or -1 ----------
int dailyDesired() {
  if (estopLatched || dailyMode == CH_OFF) return -1;

  if (dailyMode == CH_MANUAL) {
    if (dailyManualTank == T_GROUND && usable[T_GROUND]) return T_GROUND;
    if (dailyManualTank == T_RAIN   && usable[T_RAIN])   return T_RAIN;
    if (dailyManualTank != -1) setAlert("SELECTED TANK LOW");   // no silent swap
    return -1;
  }

  // AUTO: ground first
  if (usable[T_GROUND]) return T_GROUND;
  if (usable[T_RAIN])   return T_RAIN;
  setAlert(level[T_GROUND] < 0 && level[T_RAIN] < 0 ? "DAILY SENSOR ERR"
                                                    : "DAILY WATER LOW");
  return -1;
}

// ---------- GARDEN: returns true when Recycle should run ----------
bool  gardenDemand = false, gardenLocked = false;
unsigned long gardenStartMs = 0, gardenLockMs = 0;

void gardenReset() { gardenDemand = false; gardenStartMs = 0; }

bool gardenWithinRunLimit() {
  if (gardenStartMs == 0) gardenStartMs = millis();
  if (millis() - gardenStartMs >= IRRIGATION_MAX_TIME) {
    gardenLocked    = true;
    gardenLockMs    = millis();
    gardenManualOn  = false;
    gardenReset();
    setAlert("GARDEN TIMEOUT");
    return false;
  }
  return true;
}

bool gardenDesired() {
  if (estopLatched || gardenMode == CH_OFF) { gardenReset(); return false; }

  if (!usable[T_RECYCLE]) {                         // Recycle only, no fallback
    gardenReset();
    setAlert("RECYCLE LOW");
    return false;
  }

  if (gardenMode == CH_MANUAL) {
    if (!gardenManualOn) { gardenReset(); return false; }
    return gardenWithinRunLimit();
  }

  // AUTO: soil decides
  if (soilMoisture < 0) { gardenReset(); setAlert("SOIL SENSOR ERR"); return false; }

  if (gardenLocked) {
    if (soilMoisture >= SOIL_WET_THRESHOLD ||
        millis() - gardenLockMs >= GARDEN_COOLDOWN_MS) gardenLocked = false;
    else return false;
  }

  if (!gardenDemand && soilMoisture <= SOIL_DRY_THRESHOLD) gardenDemand = true;
  if ( gardenDemand && soilMoisture >= SOIL_WET_THRESHOLD) gardenDemand = false;

  if (!gardenDemand) { gardenStartMs = 0; return false; }
  return gardenWithinRunLimit();
}
```

### 3.4 Applying the relays safely (non-blocking)

```cpp
int  activeDaily       = -1;      // energised daily relay: T_GROUND, T_RAIN or -1
bool gardenOn          = false;   // energised recycle relay
unsigned long lastRelayChange = 0;

void setRelay(int tank, bool on) {
  const int pin[3] = {GROUND_RELAY, RAIN_RELAY, RECYCLE_RELAY};
  digitalWrite(pin[tank], on ? RELAY_ON : RELAY_OFF);
}

void applyOutputs(int dailyWant, bool gardenWant) {
  unsigned long now = millis();

  // ---- Daily channel: one of Ground/Rain, break-before-make ----
  if (dailyWant != activeDaily) {
    if (activeDaily != -1) {                       // 1) turn the current one OFF
      setRelay(activeDaily, false);
      activeDaily = -1;
      lastRelayChange = now;
    } else if (now - lastRelayChange >= DAILY_SWITCH_GAP_MS) {   // 2) then the new one ON
      setRelay(dailyWant, true);
      activeDaily = dailyWant;
      lastRelayChange = now;
    }
  }

  // ---- Garden channel: Recycle, independent of Daily ----
  if (!ALLOW_PARALLEL_PUMPS && activeDaily != -1) {
    if (gardenWant) setAlert("GARDEN WAITS");
    gardenWant = false;
  }
  if (gardenWant != gardenOn) {
    if (!gardenWant) {
      setRelay(T_RECYCLE, false);
      gardenOn = false;
      lastRelayChange = now;
    } else if (now - lastRelayChange >= POWER_STAGGER_MS) {      // stagger motor start
      setRelay(T_RECYCLE, true);
      gardenOn = true;
      lastRelayChange = now;
    }
  }
}
```

The `dailyWant != -1` check is implicit: when `dailyWant` is `-1` and `activeDaily` is `-1` the two are equal, so nothing happens.

### 3.5 Main control tick (every 500 ms)

```cpp
void controlTick() {
  // MANUAL channels need a live app (heartbeat or MQTT); AUTO channels do not.
  if (!linkOk()) {
    if (dailyMode  == CH_MANUAL) { dailyMode  = CH_OFF; dailyManualTank = -1; }
    if (gardenMode == CH_MANUAL) { gardenMode = CH_OFF; gardenManualOn  = false; }
  }

  if (estopLatched) { applyOutputs(-1, false); setAlert("EMERGENCY STOP"); return; }

  int  d = dailyDesired();
  bool g = gardenDesired();
  applyOutputs(d, g);
}
```

`linkOk()` is true while MQTT is connected and the app heartbeat (`swm/cmd/hb`, sent every 5 s) was received within the last 30 s.

### 3.6 Command handlers

Each handler touches **only its own channel**.

```cpp
void onDailyMode(int v) {
  if (v < 0 || v > 2) return;
  dailyMode = (ChannelMode)v;
  dailyManualTank = -1;                       // garden is untouched
  publishStateNow();
}

void onDailyTank(int v) {                      // 0 none, 1 Ground, 2 Rain
  if (dailyMode != CH_MANUAL) { setAlert("DAILY NOT MANUAL"); return; }
  if (v == 3) { setAlert("RECYCLE=GARDEN ONLY"); return; }
  if (v == 0)               dailyManualTank = -1;
  else if (v == 1 || v == 2) dailyManualTank = v - 1;   // T_GROUND=0, T_RAIN=1
  publishStateNow();
}

void onGardenMode(int v) {
  if (v < 0 || v > 2) return;
  gardenMode     = (ChannelMode)v;
  gardenManualOn = false;
  gardenLocked   = false;                     // a mode change clears the timeout lock
  gardenReset();                              // daily is untouched
  publishStateNow();
}

void onGardenPump(int v) {                     // 0 off, 1 on
  if (gardenMode != CH_MANUAL) { setAlert("GARDEN NOT MANUAL"); return; }
  gardenManualOn = (v == 1);
  if (!gardenManualOn) gardenStartMs = 0;
  publishStateNow();
}

void onEstop(int v) {
  if (v == 1) {
    estopLatched = true;
    dailyMode = CH_OFF;  gardenMode = CH_OFF;
    dailyManualTank = -1; gardenManualOn = false;
  } else {
    estopLatched = false;                     // release leaves both channels OFF
  }
  publishStateNow();
}
```

### 3.7 Boot safety (unchanged rule, repeated)

```cpp
void relayPinInit(uint8_t pin) {
  digitalWrite(pin, RELAY_OFF);   // pre-load OFF level
  pinMode(pin, OUTPUT);           // then enable the output
}
```

### 3.8 Hardware note for two motors at once

- Give the pumps a **separate supply** rated for the **sum** of both motor currents plus the inrush.
- Put a flyback diode (or snubber) across every DC motor.
- Share only GND with the ESP32.
- The 500 ms stagger in the code limits simultaneous inrush. If the supply still dips (the ESP32 resets, or the LCD flickers), the supply is too weak, so set `ALLOW_PARALLEL_PUMPS = false`.

---

## 4. MQTT contract v2

### 4.1 State message (`swm/state`, retained)

```json
{
  "g": 78, "r": 100, "c": 37,
  "gs": "OK", "rs": "OK", "cs": "OK",
  "soil": 35, "soilSt": "DRY",
  "dm": 1, "gm": 1,
  "ds": 1, "gp": true,
  "estop": false,
  "alert": "DAILY SUPPLY ACTIVE",
  "dRun": 124, "gRun": 40,
  "rssi": -61, "up": 8040
}
```

| Field | Meaning |
|---|---|
| `dm` | Daily mode: 0 OFF, 1 AUTO, 2 MANUAL |
| `gm` | Garden mode: 0 OFF, 1 AUTO, 2 MANUAL |
| `ds` | Daily source running: 0 none, 1 Ground, 2 Rain |
| `gp` | Recycle pump running (true/false) |
| `dRun`, `gRun` | Seconds the daily pump / Recycle pump has been running |

The old `mode`, `ctl`, `src` and `pump` fields are removed.

### 4.2 Commands

| Topic | Payload | Effect |
|---|---|---|
| `swm/cmd/daily` | `0`, `1`, `2` | Daily OFF / AUTO / MANUAL |
| `swm/cmd/dailytank` | `0`, `1`, `2` | Manual Daily pump: none / Ground / Rain (`3` is rejected) |
| `swm/cmd/garden` | `0`, `1`, `2` | Garden OFF / AUTO / MANUAL |
| `swm/cmd/gardenpump` | `0`, `1` | Manual Recycle pump off / on |
| `swm/cmd/estop` | `1`, `0` | Emergency stop / release |
| `swm/cmd/hb` | any | App heartbeat every 5 s |
| `swm/cmd/cal`, `swm/cmd/soilcal` | unchanged | Calibration |

Replaced and removed: `swm/cmd/mode`, `swm/cmd/control`, `swm/cmd/tank`.

---

## 5. LCD updates (16 x 2)

Screens 3 and 4 and the alert layout from `README.md` section 7 are unchanged. Two screens change.

**Screen 1: tank levels and running pumps**
```
0123456789ABCDEF
G: 40% R: 44%
C: 37% ON:G+C
```
`ON:` shows the pumps currently running: `---`, `G`, `R`, `C`, `G+C` or `R+C`.

```cpp
void pumpsLabel(char* out) {                    // out: 4+ chars
  const char* d = (activeDaily == T_GROUND) ? "G" : (activeDaily == T_RAIN) ? "R" : "";
  if (*d && gardenOn)  snprintf(out, 5, "%s+C", d);
  else if (*d)         snprintf(out, 5, "%s", d);
  else if (gardenOn)   snprintf(out, 5, "C");
  else                 snprintf(out, 5, "---");
}
```

**Screen 2: both channels**
```
0123456789ABCDEF
DAILY AUTO GND
GARDEN AUTO ON
```
```
DAILY MAN  RAIN
GARDEN OFF OFF
```
Format strings: `"DAILY %-4s %-4s"` (mode `OFF `, `AUTO`, `MAN `; source `GND`, `RAIN`, `----`) and `"GARDEN %-4s %-3s"` (source `ON` or `OFF`).

New alert texts (16 characters or fewer):

| Alert | Row 0 | Row 1 |
|---|---|---|
| Recycle low | `RECYCLE LOW` | `GARDEN WAITING` |
| Garden waits (no parallel) | `GARDEN WAITS` | `DAILY RUNNING` |
| Daily not manual | `DAILY NOT MANUAL` | `SET MANUAL FIRST` |

---

## 6. Antigravity patch prompt (Flutter side)

Paste this as **one** task. It overrides any earlier "one pump at a time" or single-mode rule from the guide.

```text
TASK: Update the app's data model, mock service and UI to the "Logic v2" control model.
This OVERRIDES any earlier rule saying "only one pump at a time" or "one operating mode".
Produce an implementation plan first and WAIT for my approval.

NEW MODEL
Two independent channels:
  DAILY  owns the Ground and Rain pumps. Modes: Off, Auto, Manual. Only ONE of
         Ground/Rain runs at a time.
  GARDEN owns the Recycle pump. Modes: Off, Auto, Manual.
A command to one channel NEVER changes the other. Daily and Garden may run together.

1) lib/models/device_state.dart
   Replace OperatingMode/ControlMode/activeSource/pumpOn with:
     enum ChannelMode { off, auto, manual }
     ChannelMode dailyMode, gardenMode
     TankId? dailySource            // ground, rain or null
     bool gardenPumpOn              // Recycle running
     int dailyRunSec, gardenRunSec
   JSON (replaces the old one):
     {"g":78,"r":100,"c":37,"gs":"OK","rs":"OK","cs":"OK","soil":35,"soilSt":"DRY",
      "dm":1,"gm":1,"ds":1,"gp":true,"estop":false,"alert":"...","dRun":124,"gRun":40,
      "rssi":-61}
     dm/gm: 0 off, 1 auto, 2 manual. ds: 0 none, 1 ground, 2 rain.
   Helpers:
     bool isPumpOn(TankId t): ground -> dailySource==ground, rain -> dailySource==rain,
                              recycle -> gardenPumpOn
     bool isTankLocked(TankId t) and String? lockReason(TankId t) with this priority:
       Emergency stop; Device offline;
       ground/rain: dailyMode off -> "Set Daily to Manual first";
                    dailyMode auto -> "Auto is ON";
                    tank fault -> "Tank sensor fault"; tank low -> "Tank low"
       recycle:     gardenMode off -> "Set Garden to Manual first";
                    gardenMode auto -> "Auto is ON";
                    tank fault -> "Tank sensor fault"; tank low -> "Tank low"
     Recycle is NOT locked because of Daily mode. In the UI label it "Garden only".

2) lib/services/device_service.dart
   Replace setMode/setControl/setManualTank with:
     Future<bool> setDailyMode(ChannelMode m);
     Future<bool> setDailyTank(TankId? t);      // ground, rain or null; recycle is invalid
     Future<bool> setGardenMode(ChannelMode m);
     Future<bool> setGardenPump(bool on);
     Future<bool> setEstop(bool on);
   Keep: confirm-or-revert within 3 seconds.

3) lib/services/mock_device_service.dart: simulate exactly this behaviour
   - Daily Auto: Ground first; Rain when Ground < 10% (usable again at >= 20%).
   - Daily Manual: chosen tank (Ground or Rain) runs; if it drops below 10% it stops
     and does NOT swap. Switching Ground to Rain turns Ground off, waits 300 ms, turns
     Rain on.
   - Garden Auto: starts when soil <= 35, stops at >= 55, Recycle only. If Recycle
     < 10% it waits with alert "Recycle low". Max run 10 minutes then locks until
     soil >= 55, a mode change, or a 30 minute cooldown.
   - Garden Manual: Recycle runs when gardenPumpOn, regardless of soil, 10 minute max.
   - Daily and Garden run together. Starting both from idle energises them 500 ms apart.
   - Emergency stop: everything off, both channels Off, latched until released.
     Release leaves both channels Off.
   - Pumps lower their tank 1% every 2 seconds. Soil rises while Recycle runs.
   Add debug scenarios: "Both running" (Daily Auto + Garden Auto, soil dry),
   "Ground low, Rain supplying", "Recycle low", "Garden timeout".

4) UI CHANGES
   a) Control tab: replace the single Mode and Auto/Manual cards with TWO cards.
      DAILY SUPPLY card (blue accent): SegmentedPill Off | Auto | Manual.
        Auto text: "Ground first. Rain takes over when Ground drops below 10%."
        Manual: two big radio-style tank buttons Ground | Rain (only one on at a time,
        hand-over message "Switching Ground to Rain..."). They are locked when Daily is
        Auto or Off, with the lock reason.
      GARDEN WATERING card (teal accent): SegmentedPill Off | Auto | Manual.
        Auto text: "Waters when soil is 35% or drier, stops at 55%. Uses Recycle only."
        Manual: one Recycle PumpSwitch with a run timer mm:ss (max 10:00).
        Locked when Garden is Auto or Off, with the lock reason.
      Both cards can be active at once. Show a small "Running together" chip in the
      header when both pumps are on. Emergency stop slide pill stays at the bottom.
   b) Home: the hero system chip reads e.g. "Daily Auto - Garden Manual". The PipeFlow
      shows the Daily pipe AND the Recycle pipe animated at the same time when both run.
      Quick actions now each touch ONE channel:
        "Daily Auto"   -> setDailyMode(auto)
        "Garden Auto"  -> setGardenMode(auto)
        "Water garden" -> setGardenMode(manual) then setGardenPump(true)
        "Stop all"     -> setDailyMode(off) and setGardenMode(off)
      A tile is shown active when its channel setting is currently true.
      The pump list rows use DeviceState.lockReason per pump.
   c) Tank Detail: pump card and lock text use lockReason. Recycle's priority card says
      "Garden only. Never used for daily supply." Ground/Rain cards state their Daily
      priority. The mode strip shows the relevant channel (Daily for Ground/Rain, Garden
      for Recycle) with a link to the Control tab.
   d) Global banner: "Recycle low", "Garden timeout" and "Garden waits" appear as
      warnings without affecting Daily controls.

5) UNIT TESTS
   - lockReason for all channel modes x tank low/fault x estop x offline, per pump.
   - Mock: Daily Auto + Garden Auto + dry soil results in Ground AND Recycle on together.
   - Mock: a Garden command never changes Daily state, and a Daily command never
     changes Garden state.
   - Mock: Daily Manual with Recycle as target is rejected.

ACCEPTANCE
- With Daily Auto and Garden Manual, turning the Recycle switch on and off never
  changes the Daily pump.
- Daily Auto locks the Ground and Rain switches everywhere; Garden Auto locks Recycle
  everywhere; the lock reason is always visible.
- flutter analyze is clean and the tests pass.
```

---

## 7. Test plan (replaces README T7 to T19)

Run these first with the pumps disconnected.

| # | Scenario | Expected |
|---|---|---|
| L1 | Daily AUTO, Garden AUTO, Ground 80%, Rain 100%, soil dry, Recycle 50% | **Ground and Recycle ON together** (staggered 500 ms) |
| L2 | Then soil reaches 55% | Recycle OFF, **Ground stays ON** |
| L3 | Daily AUTO, Ground falls below 10% | Rain ON, Recycle not affected |
| L4 | Ground rises to 15% | Stays on Rain (recovers at 20%) |
| L5 | Ground above 20% | Returns to Ground |
| L6 | Daily AUTO running, Garden set to MANUAL, Recycle switch ON | **Daily keeps running**, Recycle ON |
| L7 | Daily set to MANUAL while Garden AUTO is watering | Garden keeps watering |
| L8 | Daily MANUAL, Ground ON, user picks Rain | Ground OFF, 300 ms gap, Rain ON, Recycle not affected |
| L9 | Daily MANUAL, command Recycle (`3`) | Rejected, alert "RECYCLE=GARDEN ONLY", no relay change |
| L10 | Daily MANUAL, chosen tank drops below 10% | That pump stops, alert, **no tank swap** |
| L11 | Garden AUTO, Recycle below 10% | Recycle OFF, alert "RECYCLE LOW", **Daily unaffected**, no fallback to Ground/Rain |
| L12 | Garden MANUAL ON for 10 min | Recycle OFF at the limit, alert "GARDEN TIMEOUT", Daily unaffected |
| L13 | Garden AUTO lock after timeout, soil reaches 55% | Lock cleared |
| L14 | Emergency stop while both run | Everything OFF, both channels OFF, latched across WiFi loss and reconnect |
| L15 | Release emergency stop | Both channels remain OFF |
| L16 | WiFi drops, Daily AUTO and Garden AUTO | Both **keep running** locally |
| L17 | WiFi drops, a MANUAL channel running | That channel goes OFF, alert "LINK LOST" |
| L18 | `ALLOW_PARALLEL_PUMPS = false`, Daily running, Garden wants water | Recycle waits, alert "GARDEN WAITS" |
| L19 | Boot | No relay clicks, both channels OFF |
| L20 | Soil sensor unplugged | Garden AUTO paused ("SOIL SENSOR ERR"), Daily unaffected |
| L21 | UI: Daily AUTO | Ground and Rain switches locked with "Auto is ON"; Recycle switch follows Garden only |
| L22 | UI: Garden AUTO | Recycle switch locked with "Auto is ON"; Ground/Rain follow Daily only |
| L23 | LCD | Screens 1 and 2 show the right pump letters, exactly 16 characters per row |
