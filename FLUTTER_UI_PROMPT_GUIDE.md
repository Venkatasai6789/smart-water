# Smart Water: Flutter UI/UX Blueprint & Antigravity Prompt Guide

A designer's brief plus a set of copy-paste prompts for building the Flutter app in the Antigravity IDE, **one screen at a time**.

| | |
|---|---|
| Platform | Flutter (Android first, iOS-ready) |
| Hardware | 3 tanks, 3 pumps (relays), 3 ultrasonic sensors, 1 soil sensor, ESP32 |
| Transport | MQTT (see `README.md` section 8). The UI is built first on **mock data**. |
| Inspiration | Two smart-home references (orange/white home app, lime/grey widget set) |
| Scope | University project: polished, but not complicated |

---

## Table of Contents

0. [How to work with Antigravity](#0-how-to-work-with-antigravity)
1. [What we take from the references](#1-what-we-take-from-the-references)
2. [Design system](#2-design-system)
3. [Product rules the UI must obey](#3-product-rules-the-ui-must-obey)
4. [Build order](#4-build-order)
5. [Screen prompts](#5-screen-prompts)
6. [Animation specification](#6-animation-specification)
7. [Final QA checklist](#7-final-qa-checklist)

---

## 0. How to work with Antigravity

Antigravity is an agent-first IDE. You describe the goal, the agent plans, writes code, runs the app and you review. Your job becomes editor and supervisor. Practices that matter for this project:

1. **One prompt = one screen or one concern.** Never paste the whole guide into one prompt. Big prompts produce shallow work everywhere.
2. **Plan first.** Every prompt below starts with "produce an implementation plan and wait for my approval". Read the plan, fix it, then approve.
3. **Detailed bullet requirements win.** Each prompt lists layout, behaviour, animation, states and acceptance criteria so the agent can hit quality on the first pass.
4. **Equip the agent with the official Flutter and Dart tooling.** In Antigravity open Settings, then the Customizations tab, and add the Dart/Flutter MCP server and the Flutter agent skills (follow Flutter's "Get started developing with AI" page). The agent can then run analysis, tests and hot reload by itself.
5. **Save Prompt 0 as the project rules** so every later agent task inherits the same conventions.
6. **Review the artifacts.** Check the plan, the screenshots and the run output before approving. Then run `flutter analyze` yourself.
7. **Commit after every screen** (`git commit -m "home screen"`). If a later prompt breaks something, you can roll back one step.
8. **Mock first, hardware last.** The whole UI must work on fake data before MQTT is connected.

Per-prompt loop:

```
paste prompt -> read plan -> approve -> agent builds + runs -> you test in emulator
-> note issues -> follow-up prompt ("fix: ...") -> flutter analyze -> commit
```

---

## 1. What we take from the references

We borrow the **layout language and components**, not the screens themselves.

### Reference 1 (orange smart-home app)

| Reference element | Our adaptation |
|---|---|
| Onboarding with "Skip", pager dash, dark pill with arrows | 3 onboarding slides: Monitor, Control, Save water |
| "Your Smart Home Overview" with greeting row | **Home**: "Your Water Overview" |
| Room filter chips (All / Living room / Kitchen) | **Use-case chips: All / Daily / Garden** (Daily shows Ground+Rain; Garden shows Recycle+Soil) |
| Hero device card with big object and power toggle | **Hero card with three animated tanks** and a "Supplying: Ground" label |
| Scene shortcuts under the hero (Morning, Night Mood, Relax, Focus) | **Quick actions**: Daily Auto, Garden Auto, Water Garden, Stop All |
| "Manage your device" list with toggles | Pump list with power toggles for Ground / Rain / Recycle |
| Tap a room, open "Living Room" with a device grid | **Tank Detail** screen (same structure, tank-specific) |
| Orange power toggle with power icon | Pump switch with power icon, and a "sending" ring state |
| Temperature arc and slide-to-turn-off pill | Slide-to-confirm **Emergency Stop** pill |
| Profile screen with gradient header, rows with copy/edit icons | **Device & Settings** screen |
| Floating dark pill navigation with one detached circular active item | Same navigation, 3 tabs |
| Voice "Listening" screen | **Not used.** No voice feature in this project. |

### Reference 2 (lime/grey widgets)

| Reference element | Our adaptation |
|---|---|
| Lime greeting pill "Hi, Diana, 7 devices active" | Lime pill "Hi, Alex, 1 pump running" |
| Tick-mark radial gauge (Air Conditioner) | **Soil moisture gauge** with dry/wet threshold markers |
| Scene tiles (blue "Morning Scene", white "Night Scene" with lime icon) | **Quick action tiles**, active one filled blue |
| "AI Power Analytics" list rows with chevrons | **Today's usage** list: run time per tank (stretch goal) |
| Black pill buttons ("See All") | Primary action buttons |
| Grey canvas with large white rounded cards | App background and card system |

---

## 2. Design system

### 2.1 Colour palette

Light theme only for the first version.

| Role | Name | Hex | Use |
|---|---|---|---|
| Canvas | Mist | `#F2F3F5` | App background |
| Surface | White | `#FFFFFF` | Cards |
| Surface muted | Cloud | `#EEF0F3` | Rows and pills inside cards |
| Hairline | Line | `#E4E7EC` | Borders, tank glass outline |
| Ink | Ink | `#0F1115` | Primary text, nav pill, dark buttons |
| Ink soft | Slate | `#5A6270` | Secondary text |
| Ink faint | Fog | `#9AA1AE` | Disabled, offline |
| **Primary** | Water Blue | `#2B6BFF` | Primary actions, active nav circle, selected states |
| Primary tint | Blue Mist | `#E6EDFF` | Selected chip background |
| Scene tile | Periwinkle | `#A8BEFF` | Active quick-action tile (like "Morning Scene") |
| **Live** | Lime | `#DDFB3C` | "Running now" indicator, greeting pill. Text on lime is always Ink. |
| Ground tank | Deep Blue | `#2B6BFF` | Ground water + accents |
| Rain tank | Sky | `#2FB8F2` | Rain water + accents |
| Recycle tank | Teal | `#14B8A0` | Recycle water + accents |
| Warning | Ember | `#FF6B2C` | Low tank, timeout. Text on Ember is Ink. |
| Danger | Signal Red | `#E5372E` | Emergency stop, faults |
| Success | Green | `#1FA971` | Online, OK |
| Header gradient | Sky Wash | `#DCE8FF` to `#FFFFFF` | Device screen header card |

Rules:
- **Lime means "live".** Use it only for things that are running right now (active pump dot, greeting pill). If lime appears everywhere it stops meaning anything.
- Each tank keeps its own colour on every screen (hero, list, detail, calibration).
- White text is allowed only on Water Blue, Ink and Signal Red. Use Ink text on Lime, Ember and Periwinkle.

### 2.2 Typography

- Font: **Plus Jakarta Sans** (via `google_fonts`). It has the friendly geometric feel of the references.
- Numbers (percentages, cm): tabular figures so digits do not jitter while counting.

| Style | Size / weight | Use |
|---|---|---|
| Display | 34 / 800, tight line height | Screen titles ("Your Water Overview") |
| Big number | 48 / 800 | Tank % on detail screen |
| Title | 20 / 700 | Card titles |
| Body | 15 / 500 | Normal text |
| Label | 12 / 600, +0.2 tracking | Chips, captions, tab labels |

### 2.3 Shape, spacing, depth

| Token | Value |
|---|---|
| Screen padding | 20 px |
| Spacing scale | 4, 8, 12, 16, 20, 24, 32 |
| Card radius | 28 |
| Inner row radius | 20 |
| Pills, chips, buttons | fully rounded |
| Shadow | one very soft shadow only: blur 24, y 8, Ink at 6% |
| Borders | avoid, except tank glass (1 px Line) |
| Minimum tap target | 48 x 48 |

### 2.4 Iconography
Rounded outline icons, 24 px, 1.75 px stroke (Phosphor or Lucide via an icon package). Tank icon, pump/power icon, droplet, sprout/leaf (garden), home, sliders (control), cpu/chip (device). Avoid mixing icon families.

### 2.5 Core components (built once, reused everywhere)

| Component | Description |
|---|---|
| `WaterTank` | Glass tank with two animated waves, bubbles when running, % label, state tint |
| `StatusChip` | Pill: RUNNING (lime) / IDLE (muted) / LOW (ember) / FAULT (grey) / NOT CALIBRATED (grey outline) |
| `PumpSwitch` | Rounded switch with power icon thumb, sending-ring state, locked state |
| `PipeFlow` | Animated dashed pipe from tank to manifold |
| `TickGauge` | Radial tick-mark gauge (soil) |
| `SegmentedPill` | Sliding-thumb selector (Off / Daily / Garden, Auto / Manual) |
| `QuickActionTile` | Scene-style tile with icon, title, subtitle, active state |
| `SlideToConfirm` | Drag-to-confirm pill for Emergency Stop |
| `FloatingNav` | Dark pill with detached circular active item |
| `AlertBanner` | Slide-down banner for warnings and faults |

---

## 3. Product rules the UI must obey

These are the hardware-driven rules. Every screen prompt below repeats the ones that matter.

### 3.1 The truth table

| Mode | Control | Pump toggles | Which tanks |
|---|---|---|---|
| OFF | any | **Locked**, hint: "Choose Daily or Garden first" | none |
| DAILY | AUTO | **Locked** (read-only status) | Device picks Ground first, else Rain |
| DAILY | MANUAL | Enabled for Ground and Rain. **Recycle locked: "Garden only"** | user picks |
| GARDEN | AUTO | **Locked** (read-only status) | Device picks by soil + Recycle first |
| GARDEN | MANUAL | Enabled for all three tanks | user picks |
| any | any, E-stop latched | **All locked**, red banner | none |

### 3.2 Always true
1. **The app never decides logic.** The device decides. The app sends commands and shows the state the device reports.
2. **Auto ON disables every manual switch.** Locked switches show a small lock icon and an explanation. They are never silently ignored.
3. **Only one pump runs at a time.** Turning on a second tank's switch is shown as a hand-over ("Switching Ground to Rain").
4. **No optimistic lying.** After a command the control shows a "sending" state. It changes only when the device confirms. If nothing confirms within 3 seconds, it reverts and says so.
5. **Sensor fault is never shown as 0%.** It shows a FAULT state.
6. **Offline device = stale data.** Dim the dashboard, show "last seen", lock the controls.
7. **Tank below 10% = LOW.** The pump for that tank cannot be started in manual mode (switch locked, "Tank low").

### 3.3 Data the UI receives (from `README.md` section 8.3)

```json
{
  "g": 78, "r": 100, "c": 37,
  "gs": "OK", "rs": "OK", "cs": "OK",
  "soil": 35, "soilSt": "DRY",
  "mode": 1, "ctl": 0,
  "src": 1, "pump": true,
  "estop": false,
  "alert": "DAILY SUPPLY ACTIVE",
  "rssi": -61, "runSec": 124, "up": 8040
}
```

`mode`: 0 Off, 1 Daily, 2 Garden. `ctl`: 0 Auto, 1 Manual. `src`: 0 none, 1 Ground, 2 Rain, 3 Recycle. Tank health: `OK`, `LOW`, `FAULT`, `UNCALIBRATED`.

---

## 4. Build order

| Step | Prompt | Result you can see |
|---|---|---|
| 1 | Prompt 0: Project rules | (setup) |
| 2 | Prompt 1: Tokens and theme | Styled empty app |
| 3 | Prompt 2: Core widgets | A widget gallery screen |
| 4 | Prompt 3: Data layer and mock service | Fake live data |
| 5 | Prompt 4: App shell and navigation | Floating nav works |
| 6 | Prompt 6: Home | Main screen |
| 7 | Prompt 7: Tank detail | Tap a tank, detail opens |
| 8 | Prompt 8: Control centre | Auto/Manual + Emergency Stop |
| 9 | Prompt 5: Onboarding | First-launch flow |
| 10 | Prompt 9: Calibration wizard | Guided calibration |
| 11 | Prompt 10: Device and settings | Profile-style screen |
| 12 | Prompt 11: Alerts and global states | Offline, errors, sheets |
| 13 | Prompt 12: MQTT integration | Real device |
| 14 | Prompt 13: Polish and QA | Final pass |

---

## 5. Screen prompts

Copy one prompt at a time into the Antigravity agent.

---

### Prompt 0: Project rules (save as the project rules file)

```text
You are a senior Flutter engineer and product designer. We are building "Smart Water",
a mobile app that monitors 3 water tanks (Ground, Rain, Recycle), controls 3 pumps,
and shows a soil-moisture reading. The hardware is an ESP32 with 3 ultrasonic level
sensors, 1 soil sensor and 3 relays. The app talks to it over MQTT, but for now we
build everything on a mock data service.

STANDING RULES FOR EVERY TASK
1. Always produce an implementation plan first and WAIT for my approval before coding.
2. Use Flutter stable, Dart null-safety, Material 3 as the base but with fully custom
   styling. Do not ship default-looking Material widgets.
3. Packages allowed: provider, google_fonts, shared_preferences, intl, mqtt_client
   (only in the MQTT task), flutter_animate (optional). Ask before adding any other.
4. Folder structure:
   lib/
     main.dart
     theme/            tokens, theme, text styles
     models/           device_state.dart, enums
     services/         device_service.dart (abstract), mock_device_service.dart, mqtt_device_service.dart
     providers/        device_provider.dart
     screens/          onboarding, shell, home, tank_detail, control, calibration, device
     widgets/          reusable components
5. The app NEVER decides control logic. The device decides. The app sends commands and
   renders the state the device reports.
6. A command shows a "sending" state and only changes when the device confirms. If no
   confirmation within 3 seconds, revert and show a snackbar "Device did not respond".
7. A sensor fault is never shown as 0%. Show FAULT.
8. Locked controls always show a lock icon and a one-line reason. Never silently ignore taps.
9. Respect MediaQuery.disableAnimations: when true, stop waves, pulses and flows.
10. Wrap CustomPainter widgets in RepaintBoundary. Use ONE shared animation controller
    for wave motion per screen, not one per widget. Rebuild only what changes (Selector).
11. No hardcoded colours or sizes in screens. Use tokens from lib/theme.
12. All text must fit on a 360 x 640 screen without overflow. Support text scale up to 1.3.
13. Run `flutter analyze` after every task and fix all warnings. Keep functions small.
14. After each task give me: what changed, how to run it, and a short list of things
    I should test by hand.
```

---

### Prompt 1: Design tokens and theme

```text
TASK: Create the design system foundation (no screens yet).

Read the project rules first. Produce a plan, wait for approval, then build.

1) lib/theme/app_colors.dart with these exact values:
   canvas #F2F3F5, surface #FFFFFF, surfaceMuted #EEF0F3, hairline #E4E7EC,
   ink #0F1115, inkSoft #5A6270, inkFaint #9AA1AE,
   primary #2B6BFF, primaryTint #E6EDFF, periwinkle #A8BEFF,
   live (lime) #DDFB3C,
   ground #2B6BFF, rain #2FB8F2, recycle #14B8A0,
   warning #FF6B2C, danger #E5372E, success #1FA971,
   skyWashTop #DCE8FF, skyWashBottom #FFFFFF.
   Add a helper that returns the tank colour for a tank id.

2) lib/theme/app_text.dart using google_fonts "Plus Jakarta Sans":
   display 34/w800 (height 1.05), bigNumber 48/w800, title 20/w700,
   body 15/w500, label 12/w600 (letterSpacing 0.2).
   Numbers use FontFeature.tabularFigures().

3) lib/theme/app_tokens.dart: spacing scale (4,8,12,16,20,24,32), screen padding 20,
   radii (card 28, row 20, pill 999), one soft shadow (blur 24, offset y 8, ink at 6%),
   animation durations (fast 150ms, base 300ms, slow 600ms) and curves
   (easeOutCubic default, easeOutBack for thumbs).

4) lib/theme/app_theme.dart: a ThemeData (light) wiring the above. Scaffold background
   = canvas. Remove default elevation tint on cards. Custom page transition: fade +
   8px upward slide, 300ms.

5) main.dart shows a temporary "Theme preview" page: a colour swatch grid, every text
   style, and sample cards, so I can verify the look.

ACCEPTANCE
- Preview page matches the palette exactly. No Material default blue or purple appears.
- flutter analyze is clean.
```

---

### Prompt 2: Core reusable widgets

```text
TASK: Build the reusable components, and a "Widget gallery" debug page to test them.
Follow the project rules. Plan first, wait for approval.

Build in lib/widgets/ :

A) WaterTank({level 0..1 or null, color, state, isRunning, size})
   - Rounded glass tank shape (radius 24), hairline outline, subtle inner highlight on
     the left edge so it reads as glass.
   - Two layered CustomPainter sine waves in the tank colour (front 90% opacity,
     back 45%) moving at different speeds and phases. Level changes animate over 900ms
     easeOutCubic.
   - Wave amplitude: idle 3px, running 6px and 1.4x faster, level below 20% 2px.
   - When isRunning: 3 to 5 small bubbles rise and fade, looping.
   - State look: LOW tints the water Ember; FAULT shows an empty grey tank with a "?"
     and no waves; NOT CALIBRATED shows a dashed outline and "Calibrate" caption.
   - Percentage label inside/under the tank: counts up/down over 600ms, tabular figures.
   - Fixed height variants: compact (hero) and large (detail). Wrapped in RepaintBoundary.

B) StatusChip(status): RUNNING (lime bg, ink text, pulsing dot), IDLE (surfaceMuted),
   LOW (warning bg, ink text), FAULT (inkFaint outline), NOT CALIBRATED (outline).
   Pulsing dot: scale 1 to 1.8 with fading ring, 1.2s loop.

C) PumpSwitch({value, enabled, isSending, lockedReason, onChanged})
   - Pill track 64x36, thumb with a power icon (like the reference).
   - On: track primary, thumb white with primary icon. Off: track surfaceMuted.
   - isSending: thumb shows a spinning ring until the value is confirmed.
   - Locked (enabled=false): track at 40% opacity, small lock icon on the thumb;
     tapping shows a tooltip/snackbar containing lockedReason.
   - Thumb moves with a 150ms spring. HapticFeedback.selectionClick on tap.

D) SegmentedPill<T>(options, value, onChanged): sliding thumb behind the selected label,
   250ms easeOutBack, haptic selection click. Supports 2 or 3 options and per-option
   disabled state.

E) PipeFlow({color, active, direction}): a vertical or curved dashed pipe. When active,
   dash offset animates (1.2s linear loop) toward the manifold; when inactive it is
   Line colour at 100% and static.

F) TickGauge({value 0..100, dryThreshold, wetThreshold, label}): semicircle of ~48 thin
   ticks (like the reference air-conditioner dial). Ticks up to the value are filled in
   primary, the rest fade to hairline. A small dot marker sits at the value. Two small
   notches mark the dry (35) and wet (55) thresholds. Value in the middle with big
   number style. Needle/dot animates 800ms easeOutQuart; ticks fill with an 8ms stagger.

G) QuickActionTile({icon, title, subtitle, active, onTap}): 140x140 rounded tile like the
   "Morning Scene" reference. Inactive: white surface. Active: periwinkle surface.
   A small circular icon badge top-left (white or lime), subtitle at the bottom.
   Press scale 0.97 over 100ms.

H) SlideToConfirm({label, onConfirmed, color}): pill with a circular thumb and chevrons,
   like the "Turn Off >>" control. Dragging fills the track with the colour. Past 90%:
   heavy haptic, calls onConfirmed. Release before 90%: spring back.

I) FloatingNav: dark (ink) pill holding the inactive tab icons, plus a detached circular
   active item in primary colour that slides between positions (350ms easeOutCubic).
   Label appears only for the active item.

J) AlertBanner(severity, message): slides down 300ms; info/warning/danger variants.

GALLERY PAGE: a scrollable debug page showing each widget in all states, with sliders
and toggles to change level, state, running, locked, sending.

ACCEPTANCE
- 60fps while three tanks animate at once on a mid-range phone.
- Disabling animations in system settings freezes waves, pulses and flows.
- Every widget has all states reachable in the gallery.
```

---

### Prompt 3: Data layer and mock service

```text
TASK: Build the data layer so the whole UI can run without hardware.
Follow the project rules. Plan first, wait for approval.

1) lib/models/device_state.dart
   enum TankHealth { ok, low, fault, uncalibrated }
   enum OperatingMode { off, daily, garden }
   enum ControlMode { auto, manual }
   enum TankId { ground, rain, recycle }
   class DeviceState with fields:
     int? ground, rain, recycle          (null = fault)
     TankHealth groundHealth, rainHealth, recycleHealth
     int? soil, String soilStatus        (DRY / OK / WET / UNKNOWN)
     OperatingMode mode, ControlMode control
     TankId? activeSource, bool pumpOn, bool estop
     String alert, int rssi, int runSec, bool online, DateTime? lastSeen
   Include fromJson matching this payload:
   {"g":78,"r":100,"c":37,"gs":"OK","rs":"OK","cs":"OK","soil":35,"soilSt":"DRY",
    "mode":1,"ctl":0,"src":1,"pump":true,"estop":false,"alert":"...","rssi":-61,"runSec":124}
   Include copyWith and helper getters:
     bool isTankLocked(TankId t)  -> true if estop, offline, mode off, control auto,
        tank low/fault, or (mode daily && t == recycle)
     String? lockReason(TankId t) -> the one-line reason, or null if unlocked.
   Lock reason priority: Emergency stop, Device offline, Choose Daily or Garden first,
   Auto is ON, Tank low, Tank sensor fault, Garden only.

2) lib/services/device_service.dart (abstract):
   Stream<DeviceState> get stream;
   Future<bool> setMode(OperatingMode m);
   Future<bool> setControl(ControlMode c);
   Future<bool> setManualTank(TankId? t);     // null = stop pump
   Future<bool> setEstop(bool on);
   Each Future completes true when the device CONFIRMS (state reflects it), false on
   3-second timeout.

3) lib/services/mock_device_service.dart: a simulator that behaves like the real
   device rules:
   - Daily + Auto: Ground first; Rain if Ground < 10% (recovers at 20%).
   - Daily + Manual: chosen tank (never Recycle).
   - Garden + Auto: runs when soil <= 35 until >= 55; Recycle first, then Ground, then Rain.
   - Garden + Manual: chosen tank runs now.
   - Estop latches and stops everything. Only one pump at a time.
   - A running pump lowers its tank by 1% every 2 seconds. Soil rises while watering
     and falls slowly otherwise.
   - Commands confirm after a random 300 to 900 ms delay.
   - Debug scenarios (callable from a hidden debug sheet opened by long-pressing the
     app title): Normal, Ground low, Rain sensor fault, Recycle uncalibrated, Soil sensor
     error, Device offline, Emergency stop, Command timeout (never confirms).

4) lib/providers/device_provider.dart (ChangeNotifier):
   exposes DeviceState, per-command "sending" flags, and methods wrapping the service.
   On failure it sets a one-shot message for a snackbar.

ACCEPTANCE
- A temporary debug text page prints the live state and lets me trigger every scenario.
- The lock reasons match the truth table exactly. Add unit tests for isTankLocked and
  lockReason for all mode/control/estop/tank combinations.
```

---

### Prompt 4: App shell and floating navigation

```text
TASK: Build the app shell. Follow the project rules. Plan first, wait for approval.

- 3 tabs: Home, Control, Device. State is kept per tab (IndexedStack).
- Use the FloatingNav widget at the bottom, floating 16px above the safe area, with
  content scrolling underneath it (add bottom padding so nothing is hidden).
- Tab switch: content cross-fades with an 8px upward slide (250ms); the active circle
  slides (350ms).
- A global AlertBanner area below the status bar showing the device alert only when it
  is a warning or fault (LOW, FAULT, timeout, estop, offline). It must not push content
  jumpily: animate height.
- A global "device offline" state: when state.online is false, dim tab content to 60%
  and show an "Offline - last seen X min ago" strip at the top.
- Splash: show the logo (a simple drop made with CustomPainter) for 600ms, then go to
  onboarding if first launch (shared_preferences) else the shell.

ACCEPTANCE
- Switching tabs never rebuilds heavy widgets and never loses scroll position.
- The nav does not cover bottom content on a 360x640 screen.
```

---

### Prompt 6: Home screen ("Your Water Overview")

```text
TASK: Build the Home screen. Follow the project rules. Plan first, wait for approval.

Inspiration: a smart-home overview screen (greeting row, room chips, hero device card,
scene shortcuts, device list). Adapt it to water. Do not copy its content.

LAYOUT (top to bottom, 20px side padding, scrollable)

1) HEADER ROW
   - Left: round avatar with the user's initial (name from shared_preferences, default "there").
   - Centre: a lime pill: "Hi, {name}" and a second line like "1 pump running" or
     "All pumps idle" (live from state).
   - Right: a round bell button with a small badge when there are active alerts
     (opens the alerts sheet, built later); a round device-status button showing
     Wi-Fi/online state (green dot online, grey offline).

2) TITLE: "Your Water\nOverview" in display style.

3) FILTER CHIPS: All | Daily | Garden (pill chips; selected = primaryTint bg + primary
   text). Changing the chip animates the cards below (300ms size + fade):
   - All: tanks + soil + list
   - Daily: Ground and Rain only (hide Recycle and soil)
   - Garden: Recycle and soil only

4) HERO TANK CARD (white, radius 28)
   - Card title "Water tanks" and a small StatusChip for the system ("Auto - Daily",
     "Manual - Garden", "Off", "Emergency stop").
   - Three WaterTank widgets side by side (compact), each with its name, % and a
     StatusChip below.
   - Under the tanks: a PipeFlow from each tank into a small manifold. The ACTIVE
     source's pipe animates; others are dim. Label under the manifold:
     "Supplying: Ground" or "No pump running".
   - Tapping a tank opens Tank Detail with a Hero transition on the WaterTank.
   - Tank in FAULT/LOW/UNCALIBRATED shows that state, never 0%.

5) QUICK ACTIONS (horizontal scroll of QuickActionTile)
   Section title "Quick actions". Tiles:
   - "Daily Auto": subtitle "Ground first". Sets mode=Daily, control=Auto.
   - "Garden Auto": subtitle "Soil decides". Sets mode=Garden, control=Auto.
   - "Water garden": subtitle "Recycle, now". Sets mode=Garden, control=Manual, tank=Recycle.
   - "Stop all": subtitle "Pumps off". Sets mode=Off.
   The tile matching the current state is shown active (periwinkle). While a command
   is in flight the tile shows a small spinner. Locked/failed commands show a snackbar.
   (Emergency stop latched: all tiles disabled with the reason.)

6) SOIL CARD (white, radius 28)
   - Title "Soil moisture", a StatusChip (DRY / OK / WET / UNKNOWN).
   - TickGauge, with dry 35 and wet 55 markers.
   - Caption line from the device state, e.g. "Garden waiting for dry soil" /
     "Watering - 02:14" / "Soil sensor error".
   - Soil UNKNOWN shows a grey gauge and "Check soil sensor", never 0%.

7) PUMPS LIST ("Manage pumps")
   Three rows (surfaceMuted, radius 20): tank icon in tank colour, tank name,
   "{level}% - {status}", and a PumpSwitch on the right.
   - Switch is locked per DeviceState.lockReason (Auto ON, Garden only, Tank low,
     Emergency stop...). Locked rows show the reason as small text.
   - Tapping a row (not the switch) opens Tank Detail.

8) (Stretch) "Today's usage" list rows with chevrons, run minutes per tank.

BEHAVIOUR
- Staggered entrance: sections fade in and slide up 16px, 60ms stagger, once.
- Pull-to-refresh requests a state republish (mock: no-op with a short spinner).
- All values come from DeviceProvider via Selector so only changed widgets rebuild.

STATES TO HANDLE
- Offline (dimmed, controls locked), estop (red banner), a tank fault, a tank low,
  a tank uncalibrated, soil error, command sending, command timeout.

ACCEPTANCE
- On 360x640 nothing overflows; at text scale 1.3 nothing clips.
- Auto ON means every pump switch in the list is locked with "Auto is ON".
- Using the debug scenarios, each of the states above looks correct.
```

---

### Prompt 7: Tank Detail screen (the "Living Room" screen)

```text
TASK: Build the Tank Detail screen, opened by tapping a tank or a pump row.
Follow the project rules. Plan first, wait for approval.

Inspiration: a "room" screen with a hero image on top and a 2-column grid of device
cards below. Adapt: hero = big animated tank; grid = this tank's controls and facts.

INPUT: TankId (ground / rain / recycle). Colour, name and rules come from the tank.

LAYOUT
1) TOP BAR: round back button, title "{Tank} tank", round "..." menu (Calibrate).

2) HERO CARD (radius 28, large)
   - Large WaterTank (Hero-linked from Home) with the big % number (48/w800)
     counting smoothly.
   - StatusChip (RUNNING / IDLE / LOW / FAULT / NOT CALIBRATED).
   - A caption: "Supplying the house" (running, daily), "Watering the garden"
     (running, garden), "Standing by", "Below 10% - protected".
   - When running: bubbles + faster waves + a live run timer mm:ss from runSec.

3) "CONTROLS" 2x2 GRID (cards radius 24, white, like the device cards in the reference)
   a) PUMP card: pump icon, "Pump", ON/OFF text, PumpSwitch. Locked per
      DeviceState.lockReason with a visible reason line.
   b) LEVEL SENSOR card: ultrasonic icon, "Level sensor", distance in cm (small),
      health text OK / FAULT / UNCALIBRATED.
   c) PRIORITY card:
        Ground  -> "Daily: 1st choice - Garden: backup"
        Rain    -> "Daily: 2nd choice - Garden: backup"
        Recycle -> "Garden only - never used for daily supply"
   d) LIMITS card: "Low cutoff 10%", "Recovers at 20%", "Max run 10 min".

4) MODE STRIP below the grid: the current mode and control as read-only chips with a
   "Change in Control" link that switches to the Control tab.

5) BOTTOM BUTTON (ink pill): "Calibrate this tank" which opens the calibration wizard.

RULES SPECIFIC TO THIS SCREEN
- Recycle: if mode is Daily, the pump switch is locked with "Garden only".
- Auto ON: pump switch locked with "Auto is ON. Switch to Manual in Control."
  Show this reason as a small inline note under the switch, not just a tooltip.
- Mode Off: locked with "Choose Daily or Garden first".
- Tank LOW/FAULT: locked with the specific reason and the tank status chip explains why.
- Turning ON while another pump is running shows a short note
  "Switching Ground to Rain..." until confirmed. The other tank's switch turns off
  only when the device confirms.
- If sending: switch shows the ring; on timeout it reverts with a shake (3 px, 200ms)
  and the snackbar "Device did not respond".

ACCEPTANCE
- Hero transition from Home is smooth (450ms) with no flicker.
- The three tanks each show their own colour and their own priority text.
- Every lock reason from the truth table appears correctly using debug scenarios.
```

---

### Prompt 8: Control centre

```text
TASK: Build the Control tab. Follow the project rules. Plan first, wait for approval.

Inspiration: a device control screen with a big dial, a slide-to-turn-off pill, and a
settings card with toggles. Adapt to Auto/Manual control of the pumps.

LAYOUT
1) TITLE "Control Center" (display style), subtitle with the live system summary.

2) CARD "Operating mode"
   SegmentedPill: Off | Daily | Garden. Selecting sends setMode. Shows a sending
   state; the thumb moves only once the device confirms (until then, the thumb
   shows a small spinner on the target option).
   One-line explanation under it:
     Off: "All pumps are off."
     Daily: "Supplies the house from Ground or Rain. Recycle is never used."
     Garden: "Waters the garden. Recycle is the first choice."

3) CARD "Control" (the master Auto/Manual switch)
   - Large two-state SegmentedPill: Auto | Manual with icons (wand / hand).
   - Explanation card that changes with mode + control:
       Daily + Auto:   "Ground first. Rain takes over when Ground drops below 10%."
       Daily + Manual: "You choose Ground or Rain. Recycle is not available for daily use."
       Garden + Auto:  "Waters when the soil is dry (35% or below), stops at 55%.
                        Recycle first, then Ground, then Rain."
       Garden + Manual:"You choose any tank. It runs now, up to the 10-minute limit."
       Off:            "Choose Daily or Garden to continue."

4) CARD "Manual pumps"
   - Three PumpSwitch rows (Ground, Rain, Recycle), each with tank colour, level % and
     status.
   - When control = Auto, the whole card shows a LOCKED banner at the top:
     lock icon + "Auto is ON. Manual switches are locked." and every switch is locked.
     The card's content is at 55% opacity but stays readable.
   - When control = Manual, only one switch can be ON. Turning one on hands over from
     the running one (device confirms, UI follows).
   - Recycle row is locked with "Garden only" when mode is Daily.
   - A "Stop pump" ink-pill button below, enabled only when a pump is running.

5) EMERGENCY STOP (bottom, always visible above the nav)
   - SlideToConfirm in Signal Red: "Slide to emergency stop".
   - After confirmation (setEstop true): the whole tab shows a red latched banner
     "Emergency stop active. All pumps are off." and the control becomes
     "Slide to release" (success colour). Releasing leaves the system in Off mode.
   - E-stop latch is shown on every tab via the global banner.

BEHAVIOUR
- Changing Auto to Manual or the reverse sends the command, shows sending state, and
  animates the lock banner in/out (300ms).
- Haptics: selection click for toggles, medium impact for mode change, heavy for E-stop.
- All commands go through DeviceProvider and obey the 3-second confirm-or-revert rule.

ACCEPTANCE
- Auto ON locks every manual switch, with a clear reason, on this tab AND on Home AND on
  Tank Detail.
- E-stop cannot be triggered by accident (needs a slide to 90%).
- Each of the 5 mode/control combinations shows the right explanation text.
```

---

### Prompt 5: Onboarding (first launch)

```text
TASK: Build the 3-slide onboarding. Follow the project rules. Plan first.

Inspiration: a full-bleed onboarding screen with a "Skip" pill (top right), a large
two-line headline, a pager indicator at bottom-left and a dark pill with back/next
arrows at bottom-right.

SLIDES (illustrations drawn with CustomPainter, no stock photos)
1) "Smarter water\nstarts here" - three tanks with gently animated waves.
2) "Auto when you\nwant it, manual\nwhen you need it" - a big toggle that slides between Auto and Manual.
3) "Never run dry" - a tank draining slowly and a "Low 10%" tag appearing, then a
   pump icon switching on for another tank.

DETAILS
- Top-right "Skip" pill in lime with ink text.
- Headline: display style; second line in inkSoft colour (like the reference).
- Pager: small dots, the active one stretches into a primary dash (animated 250ms).
- Bottom-right: ink pill with a back arrow (disabled on slide 1) and a primary-colour
  circle with a forward arrow (becomes "Get started" pill with a tick on slide 3).
- Swipe between slides with a parallax effect: illustration moves slower than text.
- Slide 3 ends by asking for the user's first name (optional text field, "Skip" allowed),
  saves it, sets the "onboarded" flag, and goes to the shell.

ACCEPTANCE
- Works on 360x640. Skip goes straight to the shell. Onboarding shows only once.
```

---

### Prompt 9: Calibration wizard

```text
TASK: Build the calibration wizard. Follow the project rules. Plan first.

Open from Tank Detail ("Calibrate this tank"), the Device screen, and the
"Calibrate" caption on an uncalibrated tank. Add a soil wizard variant.

TANK WIZARD (3 steps, a step indicator on top: 1 Empty, 2 Full, 3 Check)
STEP 1 - EMPTY
   - Large live distance readout "23.8 cm" (updates ~1/sec, tabular figures) with a
     small animated sensor-beam illustration.
   - Instruction: "Empty the tank (or measure with a ruler)."
   - Ink pill button "Capture EMPTY". On tap: haptic, the value freezes with a tick
     animation and is shown as "0% = 24.1 cm".
   - A "Type it in instead" text button opens a number input.
STEP 2 - FULL
   - Same layout: "Fill to the full line." "Capture FULL" and shows "100% = 6.2 cm".
   - Validate: full distance must be at least 3 cm and smaller than empty by at least
     5 cm. Otherwise show a friendly error and do not continue.
STEP 3 - CHECK
   - Big WaterTank showing the percentage computed from the captured values and the
     live distance, so the user can compare it with the real level.
   - Text: "Does this match the real level? Within about 3% is good."
   - Buttons: "Save" (primary) and "Redo".
   - Saving sends the calibration to the device and waits for confirmation. Success
     shows a check animation, then returns.
SOIL WIZARD (2 steps): "Hold the sensor in dry air" - capture DRY; "Place it in water up
   to the line" - capture WET. Same pattern, show the live raw value.

CONNECTION TO THE DATA LAYER
- Add to DeviceService: Stream<double?> liveDistance(TankId) (mock returns slowly
  varying values), Future<bool> setCalibration(TankId, empty, full),
  Future<bool> captureSoil(dry|wet).

ACCEPTANCE
- The wizard cannot be completed with invalid values.
- Exiting midway asks "Discard calibration?".
```

---

### Prompt 10: Device and settings (the "Profile" layout)

```text
TASK: Build the Device tab. Follow the project rules. Plan first.

Inspiration: a profile screen with a gradient header card, a name with small badges,
a one-line description, buttons, and a list of rows with copy/edit icons.

LAYOUT
1) TOP BAR: title "Device".

2) HEADER CARD (radius 28, gradient Sky Wash #DCE8FF to white)
   - Round icon (a chip/droplet), device name "Smart Water - ESP32".
   - Small badges: "Online" (success) or "Offline" (grey), and "Wi-Fi -61 dBm".
   - Description line: "Monitoring 3 tanks and 1 soil sensor."
   - Buttons: primary pill "Calibrate tanks" (opens a tank picker), and a round
     refresh/reconnect icon button.

3) LIST OF ROWS (surfaceMuted pills, icon on the left, label small, value bold,
   action icon on the right)
   - Device ID: value, copy icon (copies, shows a snackbar "Copied")
   - Broker: host, edit icon (disabled in the mock)
   - Topic prefix: "swm", copy icon
   - Firmware: "1.0.0"
   - Last seen: relative time
   - Low-level cutoff: "10% (recovers at 20%)" read-only
   - Max run time: "10 minutes" read-only
   - Soil thresholds: "Dry 35% - Wet 55%" read-only
   - Calibration status: three small dots (Ground/Rain/Recycle) green or grey
   - About / version

4) Hidden debug: long-press the title to open the mock-scenario sheet (mock only).

ACCEPTANCE
- Looks like the same family as Home. Nothing is editable that the device does not
  support yet.
```

---

### Prompt 11: Alerts sheet and global states

```text
TASK: Build alerts and the shared state screens. Follow the project rules. Plan first.

1) ALERTS SHEET (bottom sheet from the bell icon, draggable, radius 28 top)
   - List of recent alerts from the session (device alert text changes), newest
     first, each with severity icon, message, relative time. Examples:
     "Ground tank low (8%)", "Rain sensor fault", "Irrigation timeout",
     "Emergency stop", "Device offline".
   - Empty state: a small drop illustration + "All clear".
   - "Clear" text button.

2) OFFLINE STATE
   - Content dims to 60%, a strip says "Device offline. Last seen X min ago".
   - All switches, quick actions and sliders are locked with the reason
     "Device offline".

3) LOADING (before the first state arrives)
   - Skeleton cards with a shimmer (no spinners): hero tank card, soil card, list rows.

4) COMMAND FEEDBACK
   - "Sending" on the control itself (ring/spinner), never a blocking dialog.
   - Timeout: revert + shake + snackbar "Device did not respond. Try again."
   - Rejected by the device (e.g. Recycle in Daily): snackbar with the device's reason.

5) COPY STYLE: short, calm, human ("Ground tank is low. Rain is supplying.").
   Never show raw codes.

ACCEPTANCE
- Every debug scenario produces a sensible alert entry and a correct on-screen state.
```

---

### Prompt 12: Real MQTT integration

```text
TASK: Replace the mock service with real MQTT, keeping the mock selectable.
Follow the project rules. Plan first, wait for approval.

- Add mqtt_client. Create lib/services/mqtt_device_service.dart implementing
  DeviceService.
- Connect over TLS (port 8883) to the broker saved in shared_preferences (host, user,
  password). Provide a simple first-run "Connection" dialog to enter them.
- Subscribe: swm/state (retained JSON) and swm/status (online/offline).
- Publish commands:
    swm/cmd/mode      0|1|2
    swm/cmd/control   0|1
    swm/cmd/tank      1|2|3 (0 to stop)
    swm/cmd/estop     1|0
    swm/cmd/cal       {"tank":1,"set":"empty"|"full"} or {"tank":1,"empty":24.5,"full":6.0}
    swm/cmd/soilcal   {"set":"dry"|"wet"}
- A command future completes true when a subsequent swm/state reflects the change,
  false after 3 seconds.
- Mark state.online=false when swm/status = offline or no state for 15 seconds.
  Keep lastSeen.
- Auto-reconnect with backoff (1s, 2s, 4s, max 15s). Show the connection state in the
  device-status button.
- A build-time flag (or settings switch in the debug sheet) chooses Mock or MQTT.
- Never log credentials.

ACCEPTANCE
- With MQTT Explorer I can publish a sample swm/state and the app updates instantly.
- Killing the broker connection dims the app and recovers automatically.
```

---

### Prompt 13: Polish and QA

```text
TASK: Final polish and verification. Follow the project rules.

1) Run flutter analyze and flutter test. Fix everything.
2) Walk through every screen at 360x640 and 412x915, text scale 1.0 and 1.3. Fix
   overflow, clipping and tap targets under 48px.
3) Check animation performance: confirm 60fps with 3 tanks animating on Home.
   Use RepaintBoundary and Selector where needed. Report any jank.
4) Verify the product rules with the mock scenarios and report a table of results:
   - Auto ON locks all manual switches on Home, Tank Detail and Control
   - Recycle locked in Daily with "Garden only"
   - Only one pump ON at a time
   - Tank below 10% locks that pump with a reason
   - Sensor fault shows FAULT, never 0%
   - E-stop latched on every tab, slide needed to release
   - Offline dims and locks
   - Command timeout reverts with a shake and snackbar
5) Accessibility: semantic labels for tanks ("Ground tank, 78 percent, idle"),
   switches ("Ground pump, off, locked because Auto is on"), colour never the only
   status signal (icons or text accompany every colour).
6) Respect "reduce motion": no waves, pulses or flows.
7) Output a short list of remaining known issues.
```

---

## 6. Animation specification

Motion should explain state, not decorate. If an animation does not tell the user something, remove it.

| Element | Behaviour | Duration / curve | Meaning |
|---|---|---|---|
| Water waves | Two sine layers drifting at different speeds | 6 s and 9 s loops, linear | The tank is alive |
| Wave energy | Amplitude 3 px idle, 6 px running, 2 px when low | n/a | Running pumps make water move |
| Level change | Water height tweens to the new level | 900 ms easeOutCubic | Smooth refill/drain |
| Percentage | Count up/down | 600 ms easeOutCubic | Eye follows the change |
| Bubbles | 3 to 5 rise and fade while a pump runs | 1.5 to 2.5 s loops | Water is moving |
| Running dot | Scale 1 to 1.8 + fading ring | 1.2 s loop | Live indicator (lime) |
| Pipe flow | Dashed line offset moves toward the manifold | 1.2 s linear loop | Which source is feeding |
| Pump switch | Thumb springs, sending ring spins | 150 ms spring | Command in flight, then confirmed |
| Locked tap | Lock icon nudges, reason shown | 200 ms | Why it will not respond |
| Command timeout | Control shakes 3 px, reverts | 200 ms | Device did not answer |
| Segmented pill | Thumb slides | 250 ms easeOutBack | Choice changed |
| Filter chips | Cards resize and fade | 300 ms | List changed |
| Tank to detail | Hero on the tank | 450 ms | Same object, deeper view |
| Soil gauge | Marker sweeps, ticks fill with 8 ms stagger | 800 ms easeOutQuart | Reading arrived |
| Nav active circle | Slides between tabs | 350 ms easeOutCubic | Where you are |
| Slide-to-stop | Track fills red as you drag; spring-back if under 90% | physics | Deliberate action |
| Screen entrance | Fade + 16 px rise, 60 ms stagger (max 6 items), once | 300 ms | Orientation, not delay |
| Alert banner | Slides down | 300 ms easeOutCubic | New information |

Haptics: selection click (toggles, chips), medium impact (mode change), heavy impact (emergency stop confirmed).

Performance rules: one shared controller for wave phase per screen, `RepaintBoundary` around painters, no `setState` on whole screens for animation ticks, stop all looping animation when the app is in the background or when "reduce motion" is on.

---

## 7. Final QA checklist

**Behaviour**
- [ ] Auto ON locks every manual switch, with a visible reason, on all three screens
- [ ] Mode Off locks manual switches ("Choose Daily or Garden first")
- [ ] Recycle locked in Daily ("Garden only"), unlocked in Garden + Manual
- [ ] Only one pump ON at a time, with a hand-over message
- [ ] Tank under 10% shows LOW and locks its pump
- [ ] Sensor fault shows FAULT, never 0%
- [ ] Uncalibrated tank shows "Calibrate" and opens the wizard
- [ ] Emergency stop latched, visible on every tab, release needs a slide
- [ ] Offline dims the app, locks controls, shows last seen
- [ ] Every command shows sending, then confirmed or reverted

**Visual**
- [ ] Palette matches section 2.1 and lime is used only for "live"
- [ ] Each tank keeps its colour everywhere
- [ ] No default Material look, no overflow at 360x640, text scale 1.3 is fine
- [ ] Waves, flow and counters run smoothly (60 fps)

**Code**
- [ ] `flutter analyze` clean, tests pass
- [ ] No credentials in the repository
- [ ] The mock and MQTT services are interchangeable

---

## Stretch ideas (only after everything above works)

- Today's usage list (run minutes per tank) and a simple history chart.
- Dark theme using the same tokens (Ink canvas, Surface `#171A21`).
- Push notification for low tank or emergency stop.
