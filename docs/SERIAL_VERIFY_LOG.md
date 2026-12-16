# COM6 Serial Hardware Verification Log (`SERIAL_VERIFY_LOG.md`)

**Date:** 2026-11-26  
**Board:** ESP32-D0WD-V3 (revision v3.1), MAC `[hardware address redacted]`
**Port:** `COM6` — Silicon Labs CP210x USB to UART Bridge (`USB VID:PID=10C4:EA60 SER=0001`), `115200` baud  
**Firmware Build & Upload:** `pio run -e esp32dev -t upload --upload-port COM6` — `SUCCESS` (68.61s including native test gate; RAM 15.7% / 51,528 B, Flash 53.9% / 1,059,523 B, esptool hash verified, hard reset via RTS pin).

---

## 1. Summary of Hardware Findings & Fixes Verified on `COM6`

1. **Physical HC-SR04 Distances vs Legacy Bug Fixed:**
   - Uncalibrated sensors on the bench report real distances around **Ground = 12.64–13.50 cm** (med `12.66 cm`), **Rain = 11.34–11.35 cm** (med `11.35 cm`), **Recycle = 12.38–12.40 cm** (med `12.38 cm`).
   - With Contract v1.1 calibration active, `lv` reports `[-1.0, -1.0, -1.0]` (`UNCAL`) and `status` reports `g:-1.0, r:-1.0, c:-1.0`, eliminating the previous bogus `41% / 48% / 42%` empty readings from the legacy `20 / 2` math.
2. **No Spurious `SENSOR_FAULT` When Tanks Are `UNCAL`:**
   - After fixing `sensors.cpp` so `!isCal` tanks with valid ultrasonic echoes (`rawDistance[t] >= 0`) report `UNCAL` instead of triggering `SENSOR_FAULT` debounce, waiting `12.5s` past `SENSOR_FAULT_DEBOUNCE_MS` (`10000 ms`) produced **zero** `SENSOR_FAULT` events for Ground (0), Rain (1), and Recycle (2).
   - Only `tank=3` (physically disconnected soil probe, `soilRaw=-1`) raised `[1] boot=4 up=11 code=SENSOR_FAULT tank=3`.
   - *(Note on NVS state observed below: `[Soil] dry=3000, wet=1500, ok=YES` printed on `cal show` because an earlier pre-fix run had written `s_cal=true` to the chip's `"swm_cal"` NVS namespace; newly initialized firmware now defaults `s_cal` and tank `ok` to `false` in both `cal.cpp` and `storage.cpp`.)*
3. **Contract v1.1 §2.6 Serial CLI Verification:**
   - `help` lists updated command syntax (`tare <0|1|2|all|0,2>`, `cal reset <tank|all>`, `notify test <code> [tank]`, `sim level <tank> <pct>|off`).
   - `dist` prints 10 raw pings per tank with `min`, `max`, and `median`.
   - Selective `tare 2`, `tare 0`, and comma-mask `tare 0,2` updated only the selected tanks and preserved unselected tanks.
   - `height 2 8.0` set `full=4.38 cm, ok=YES, res=3.8%` on Recycle without altering Ground or Rain.
   - `sim level 2 99` ramped Recycle smoothly through EMA (`34.6 -> 57.2 -> 71.8 -> 87.5 -> 91.5`) while channels stayed OFF (`dm=0, gm=0`) and triggered a live firmware `TANK_FULL` event (`boot=4 up=46 v=92`).
   - `sim level 2 off` cleared the override back to physical distance (`12.38 cm`), dropping through `7.1%` and triggering a live firmware `TANK_LOW` event (`boot=4 up=56 v=7`).
   - `notify test TANK_FULL 1`, `notify test TANK_LOW 0`, `notify test DAILY_SWITCH 0` injected synthetic events tagged `r=TEST` with defaults `v=91`, `v=9`, `to=1`.
   - `cal reset all` returned all three tanks to `UNCAL` (`g=-1.0, r=-1.0, c=-1.0`).
   - `COM6` closed cleanly on exit (`=== SERIAL CLOSED CLEANLY ===`).

---

## 2. Verbatim `COM6` Capture Log (Post-Final-Flash Pass)

*(Minor UART RX buffer noise on boot line transitions is preserved verbatim.)*

```text
=== SERIAL OPENED (COM6 @ 115200) ===
--- INITIAL STREAM / SWM TELEMETRY (12.5s) ---
SWM {"d":[12.64,11.35,12.38],"lv":[-1.0,-1.0,-1.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}
SWM {"d":[12.66,11.35,12.38],"lv":[-1.0,-1.0,-1.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}
SWM {"d":[12.66,11.35,12.38],"lv":[-1.0,-1.0,-1.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}
SWM {"d":[12.66,11.34,12.38],"lv":[-1.0,-1.0,-1.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}
SWM {"d":[12.66,11.35,12.38],"lv":[-1.0,-1.0,-1.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}
SWM {"d":[12.66,11.34,12.38],"lv":[-1.0,-1.0,-1.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: help
--- SWM Serial Commands ---
help                     - Show this help
status                   - Print full snapshot JSON
dist                     - Print current ultrasonic distances in cm
cal show                 - Show calibration parameters
tare <0|1|2|all|0,2>     - Tare tank(s) (sampling 21 pings)
height <tank> <hCm>      - Set tank height
set <tank> <empty> <full> - Manually set calibration
cal reset <tank|all>     - Reset calibration for tank(s)
events                   - Print recent event buffer
notify test <code> [tank] - Inject synthetic event (r:"TEST")
sim level <tank> <pct>|off - Override level for 60s (channels OFF)
---------------------------

>>> CMD: cal reset all
Cal reset mask 7: SUCCESS
SWM {"d":[12.66,11.34,12.38],"lv":[-1.0,-1.0,-1.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: cal show
[Ground] empty=0.00 cm, full=0.00 cm, ok=NO, spread=0.00 cm, res=0.0%
[Rain] empty=0.00 cm, full=0.00 cm, ok=NO, spread=0.00 cm, res=0.0%
[Recycle] empty=0.00 cm, full=0.00 cm, ok=NO, spread=0.00 cm, res=0.0%
[Soil] dry=3000, wet=1500, ok=YES

>>> CMD: dist
  Ground raw[10]: [13.03, 13.50, 12.64, 13.05, 12.64, 13.03, 12.66, 12.66, 12.66, 12.64] min=12.64 max=13.50 med=12.66 (10/10 valid)
  Rain raw[10]: [11.35, 11.35, 11.35, 11.35, 11.35, 11.35, 11.34, 11.34, 11.35, 11.34] min=11.34 max=11.35 med=11.35 (10/10 valid)
  Recycle raw[10]: [12.40, 12.38, 12.40, 12.38, 12.40, 12.40, 12.38, 12.38, 12.38, 12.38] min=12.38 max=12.40 med=12.38 (10/10 valid)
Distances: Ground=12.66 cm, Rain=11.35 cm, Recycle=12.38 cm, SoilRaw=-1
SWM {"d":[12.66,11.35,12.38],"lv":[-1.0,-1.0,-1.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: status
{"boot":4,"g":-1.0,"r":-1.0,"c":-1.0,"dm":0,"gm":0,"ds":0,"gp":false}

>>> CMD: events
Total events in buffer: 1
  [1] boot=4 up=11 code=SENSOR_FAULT tank=3 to=-1 v=-1 r=
SWM {"d":[12.66,11.34,12.38],"lv":[-1.0,-1.0,-1.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: tare 2
Executing tare with mask 4 (sampling 21 pings)...
Tare SUCCESS:
  Tank 2: empty=12.38 cm, spread=0.02 cm, samples=20
SWM {"d":[12.66,11.35,12.38],"lv":[-1.0,-1.0,-1.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: cal show
[Ground] empty=0.00 cm, full=0.00 cm, ok=NO, spread=0.00 cm, res=0.0%
[Rain] empty=0.00 cm, full=0.00 cm, ok=NO, spread=0.00 cm, res=0.0%
[Recycle] empty=12.38 cm, full=0.00 cm, ok=NO, spread=0.02 cm, res=2.4%
[Soil] dry=3000, wet=1500, ok=YES

>>> CMD: height 2 8.0
Set height tank 2 h=8.00 cm: SUCCESS ()
SWM {"d":[12.64,11.35,12.38],"lv":[-1.0,-1.0,-1.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: cal show
[Ground] empty=0.00 cm, full=0.00 cm, ok=NO, spread=0.00 cm, res=0.0%
[Rain] empty=0.00 cm, full=0.00 cm, ok=NO, spread=0.00 cm, res=0.0%
[Recycle] empty=12.38 cm, full=4.38 cm, ok=YES, spread=0.02 cm, res=3.8%
[Soil] dry=3000, wet=1500, ok=YES

>>> CMD: sim level 2 99
Simulated tank 2 level 99.0% for 60s (dist=4.46 cm)
????????????????????????????????????????????????????????????????:[-1.0,-1.0,34.6],"soilRaw":-1,"ds":0,"gp":false,"boot":4}
SWM {"d":[13.03,11.34,4.46],"lv":[-1.0,-1.0,57.2],"soilRaw":-1,"ds":0,"gp":false,"boot":4}
SWM {"d":[12.66,11.34,4.46],"lv":[-1.0,-1.0,71.8],"soilRaw":-1,"ds":0,"gp":false,"boot":4}
SWM {"d":[12.64,11.35,4.46],"lv":[-1.0,-1.0,87.5],"soilRaw":-1,"ds":0,"gp":false,"boot":4}
SWM {"d":[12.66,11.35,4.46],"lv":[-1.0,-1.0,91.5],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: status
{"boot":4,"g":-1.0,"r":-1.0,"c":91.5,"dm":0,"gm":0,"ds":0,"gp":false}

>>> CMD: events
Total events in buffer: 2
  [1] boot=4 up=11 code=SENSOR_FAULT tank=3 to=-1 v=-1 r=
  [2] boot=4 up=46 code=TANK_FULL tank=2 to=-1 v=92 r=
SWM {"d":[13.03,11.34,4.46],"lv":[-1.0,-1.0,94.1],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: sim level 2 off
Cleared simulated level for tank 2
SWM {"d":[12.66,11.34,12.38],"lv":[-1.0,-1.0,39.8],"soilRaw":-1,"ds":0,"gp":false,"boot":4}
SWM {"d":[12.66,11.35,12.38],"lv":[-1.0,-1.0,25.9],"soilRaw":-1,"ds":0,"gp":false,"boot":4}
SWM {"d":[13.05,11.35,12.38],"lv":[-1.0,-1.0,16.8],"soilRaw":-1,"ds":0,"gp":false,"boot":4}
SWM {"d":[12.67,11.34,12.38],"lv":[-1.0,-1.0,7.1],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: status
{"boot":4,"g":-1.0,"r":-1.0,"c":7.1,"dm":0,"gm":0,"ds":0,"gp":false}
SWM {"d":[12.64,11.34,12.40],"lv":[-1.0,-1.0,4.6],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: events
Total events in buffer: 3
  [1] boot=4 up=11 code=SENSOR_FAULT tank=3 to=-1 v=-1 r=
  [2] boot=4 up=46 code=TANK_FULL tank=2 to=-1 v=92 r=
  [3] boot=4 up=56 code=TANK_LOW tank=2 to=-1 v=7 r=

>>> CMD: tare 0
Executing tare with mask 1 (sampling 21 pings)...
Tare SUCCESS:
  Tank 0: empty=12.66 cm, spread=0.41 cm, samples=21
SWM {"d":[12.66,11.35,12.38],"lv":[-1.0,-1.0,3.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: tare 0,2
Executing tare with mask 5 (sampling 21 pings)...

>>> CMD: cal show
Tare SUCCESS:
  Tank 0: empty=12.66 cm, spread=0.02 cm, samples=21
  Tank 2: empty=12.38 cm, spread=0.00 cm, samples=21
[Ground] empty=12.66 cm, full=0.00 cm, ok=NO, spread=0.02 cm, res=2.4%
[Rain] empty=0.00 cm, full=0.00 cm, ok=NO, spread=0.00 cm, res=0.0%
[Recycle] empty=12.38 cm, full=4.38 cm, ok=YES, spread=0.00 cm, res=3.8%
[Soil] dry=3000, wet=1500, ok=YES
SWM {"d":[12.66,11.34,12.38],"lv":[-1.0,-1.0,1.9],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: notify test TANK_FULL 1
Injected event: code=TANK_FULL tank=1 to=-1 v=91 r=TEST

>>> CMD: notify test TANK_LOW 0
Injected event: code=TANK_LOW tank=0 to=-1 v=9 r=TEST

>>> CMD: notify test DAILY_SWITCH 0
Injected event: code=DAILY_SWITCH tank=0 to=1 v=-1 r=TEST
SWM {"d":[12.66,11.35,12.38],"lv":[-1.0,-1.0,1.3],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: events
Total events in buffer: 6
  [1] boot=4 up=11 code=SENSOR_FAULT tank=3 to=-1 v=-1 r=
  [2] boot=4 up=46 code=TANK_FULL tank=2 to=-1 v=92 r=
  [3] boot=4 up=56 code=TANK_LOW tank=2 to=-1 v=7 r=
  [4] boot=4 up=67 code=TANK_FULL tank=1 to=-1 v=91 r=TEST
  [5] boot=4 up=68 code=TANK_LOW tank=0 to=-1 v=9 r=TEST
  [6] boot=4 up=68 code=DAILY_SWITCH tank=0 to=1 v=-1 r=TEST

>>> CMD: cal reset all
Cal reset mask 7: SUCCESS
SWM {"d":[12.73,11.35,12.38],"lv":[-1.0,-1.0,0.8],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

>>> CMD: cal show
[Ground] empty=0.00 cm, full=0.00 cm, ok=NO, spread=0.00 cm, res=0.0%
[Rain] empty=0.00 cm, full=0.00 cm, ok=NO, spread=0.00 cm, res=0.0%
[Recycle] empty=0.00 cm, full=0.00 cm, ok=NO, spread=0.00 cm, res=0.0%
[Soil] dry=3000, wet=1500, ok=YES

>>> CMD: status
{"boot":4,"g":-1.0,"r":-1.0,"c":-1.0,"dm":0,"gm":0,"ds":0,"gp":false}
SWM {"d":[12.64,11.35,12.38],"lv":[-1.0,-1.0,-1.0],"soilRaw":-1,"ds":0,"gp":false,"boot":4}

=== SERIAL CLOSED CLEANLY ===
```

---

## 3. Not Run from PC / Pending Field Execution
- `tools/serial_probe.py`: syntax-checked with `python -m py_compile tools/serial_probe.py` (exit 0); live `pyserial` run from Python requires `pip install pyserial` (not installed in the Python 3.14.5 environment on this host, so COM6 verification used PowerShell `System.IO.Ports.SerialPort` directly).
- Simultaneous `http://192.168.4.1/api/state` vs `COM6` `dist` cross-check and Android shade end-to-end verification require connecting the Android device to `SmartWater_ESP32` Wi-Fi and performing physical water-level ruler calibration per `IMPLEMENTATION_PLAN_CALIBRATION_NOTIFICATIONS.md` §6–7.
