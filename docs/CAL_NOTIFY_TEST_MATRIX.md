# Calibration & Notification Verification Matrix (`CAL_NOTIFY_TEST_MATRIX.md`)

**Date:** 2026-11-26  
**Contract Version:** v1.1 (`docs/CONTRACT.md`)

---

## 1. Automated Verification Summary (Observed Post-Final-Edit)

| Suite / Check | Command Run | Result | Scope & Notes |
|---|---|---|---|
| Static checks | PowerShell `Select-String` across `firmware/swm_firmware/src`, `firmware/test`, `lib` | **PASS** | 0 occurrences of `DEFAULT_EMPTY_CM`, `DEFAULT_FULL_CM`, or `blynk`; `EventStore` and `BackgroundService` always pair `lastSeenId` with `boot`. |
| Firmware Unity (`native`) | `pio test -e native -f test_cal_v1_1 -f test_logic_v2` | **27 / 27 PASSED** | `test_cal_v1_1` (8/8, 3.84s) + `test_logic_v2` (19/19, 3.86s). *(Legacy custom suite `firmware/test/test_control` was not executed.)* |
| Firmware build (`esp32dev`) | `pio run -e esp32dev -t upload --upload-port COM6` | **SUCCESS** | RAM 15.7% (51,528 B), Flash 53.9% (1,059,523 B); hash verified on ESP32-D0WD-V3 `COM6`. |
| Flutter static analysis | `flutter analyze` | **0 issues** | Clean across `lib/` and `test/`. |
| Flutter unit, integration & widget suite | `flutter test` (and `--reporter expanded`) | **105 / 105 PASSED** | Includes `test/calibration_screen_test.dart` (8 widget tests), `test/notification_rewrite_test.dart` (9 unit + 2 `FakeEsp32Server` integration + 1 widget test), `test/tank_detail_test.dart`, `test/device_state_test.dart`, `test/esp32_data_layer_test.dart`, `test/mqtt_test.dart`, `test/qa_verification_test.dart`, `test/widget_test.dart`. |
| `tools/serial_probe.py` syntax | `python -m py_compile tools/serial_probe.py` | **PASS** | Live Python invocation requires `pip install pyserial`. |
| Real ESP32 hardware CLI (`COM6`) | PowerShell `SerialPort` pass (`docs/SERIAL_VERIFY_LOG.md`) | **PASS (bench)** | Verified live HC-SR04 pings (`12.66 / 11.35 / 12.38 cm`), `UNCAL`, no false tank `SENSOR_FAULT`, `dist`, `tare`, `height`, `sim level` + `TANK_FULL`/`TANK_LOW`, `notify test`, `cal reset all`. |

---

## 2. Section 7 Acceptance Matrix Coverage (`T1` – `T30`)

Legend: **FW / Sim / App Auto** = verified by automated firmware/Flutter/FakeServer/COM6 tests; **Android Shade / Physical Water** = requires physical Android device + ESP32 SoftAP + filled containers (`IMPLEMENTATION_PLAN_CALIBRATION_NOTIFICATIONS.md` §6–7).

| ID | Scenario | Automated / COM6 Verification | Hardware / Android Shade Status |
|---|---|---|---|
| **T1** | Fresh board `UNCAL`, no `20/2` fake levels, banner visible | **PASS** (`test_boot_uncalibrated_never_falls_back_to_20_2`, `test_cal_v1_1`, `tank_detail_test`, `calibration_screen_test`, `COM6` `lv:[-1,-1,-1]`) | Bench confirmed on `COM6`; Android banner/UI covered in widget tests |
| **T2** | Tare single tank leaves others unchanged | **PASS** (`test_cal_tare_setHeight_and_validation_errors`, `COM6` `tare 2` and `tare 0`) | Bench confirmed on `COM6` |
| **T3** | Selective pair tare (`0,2` -> mask `5`) | **PASS** (`COM6` `tare 0,2` kept Rain untouched; `calibration_screen_test` multi-select) | Bench confirmed on `COM6` |
| **T4** | Tare all (`mask=7`) | **PASS** (`test_cal_v1_1`, `cal.cpp` mask `7`, `notification_rewrite_test` fake server) | Pending full physical empty-tank pass via `tare all` |
| **T5** | Moving water rejects with `UNSTABLE` | **PASS** (`test_cal_median_and_spread80_math`, `test_cal_tare_setHeight_and_validation_errors`, observed `UNSTABLE` on `COM6` retry, `calibration_screen_test` error mapping) | Observed live on `COM6` |
| **T6** | Pump/channel active rejects with `BUSY_CAL` + Turn Off prompt | **PASS** (`test_busy_cal_rejected_while_pump_running`, `notification_rewrite_test` `FakeEsp32Server`, `calibration_screen_test` warning + Turn Off) | App + firmware logic verified |
| **T7** | Missing echo rejects `NO_ECHO`, other tanks unaffected | **PASS** (`test_cal_tare_setHeight_and_validation_errors`) | Pending physical sensor-unplug bench check |
| **T8** | Calibration persists across reboot, `boot` increments | **PASS** (`cal.cpp` `"swm_cal"` NVS persistence + `COM6` boot telemetry; `test_events_boot_counter_and_reboot_recovery_copy`) | Confirmed NVS persistence on `COM6` across reboots (`boot` 2 -> 4) |
| **T9** | Physical ruler check at 3 water levels (<=0.5 cm green / <=1 cm amber) | **PASS (UI math)** (`calibration_screen_test` green/amber/red ruler verdict tests) | **PENDING** physical container fill + ruler check |
| **T10** | Level >= 90% emits `TANK_FULL` once & notifies once | **PASS** (`test_zero_snap_display_vs_raw_float_for_events`, `notification_rewrite_test` 91% + fake server, `COM6` `sim level 2 99` emitted `TANK_FULL v=92`) | **PENDING** Android shade visual verification |
| **T11** | Wobble `89%` <-> `91%` does not re-fire until < 85% | **PASS** (`test_sensor_full_latch_and_storage_and_timekeeper`, `test_zero_snap_display_vs_raw_float_for_events`) | Logic verified in host Unity tests |
| **T12** | Level <= 10% emits `TANK_LOW` once + LOW chip | **PASS** (`test_l3_to_l5_daily_auto_hysteresis`, `notification_rewrite_test`, `COM6` `sim level 2 off` emitted `TANK_LOW v=7`, `tank_detail_test`) | **PENDING** Android shade visual verification |
| **T13** | Boundary `10.0%` treated as `LOW` | **PASS** (`test_contract_thresholds_match_spec`, `test_l3_to_l5_daily_auto_hysteresis`) | Verified in firmware Unity tests |
| **T14** | Daily AUTO Ground <=10%, Rain >=20% -> `DAILY_SWITCH` `r=LOW` | **PASS** (`test_daily_switch_auto_only_and_manual_no_event`, `notification_rewrite_test` `FakeEsp32Server`) | **PENDING** Android shade visual verification |
| **T15** | Ground recovers >= 20% -> `DAILY_SWITCH` `r=RECOVERED` | **PASS** (`test_l3_to_l5_daily_auto_hysteresis`, `test_daily_switch_auto_only_and_manual_no_event`, `notification_rewrite_test` matrix formatting) | **PENDING** Android shade visual verification |
| **T16** | Ground & Rain both low -> `DAILY_NO_SOURCE` | **PASS** (`test_l3_to_l5_daily_auto_hysteresis`, `notification_rewrite_test` matrix formatting) | **PENDING** Android shade visual verification |
| **T17** | Daily MANUAL Ground low -> `DAILY_MANUAL_STOPPED`, no switch | **PASS** (`test_l10_daily_manual_low_stops_no_swap`, `notification_rewrite_test` matrix formatting) | **PENDING** Android shade visual verification |
| **T18** | User manual tap Rain -> no `DAILY_SWITCH` alert | **PASS** (`test_daily_switch_auto_only_and_manual_no_event`) | Verified in firmware Unity tests |
| **T19** | Garden AUTO with Recycle low -> `RECYCLE_LOW_WAIT`, Daily unaffected | **PASS** (`test_l11_garden_auto_recycle_low_daily_unaffected`, `notification_rewrite_test` matrix formatting) | **PENDING** Android shade visual verification |
| **T20** | Soil unplugged/rail -> debounced `SENSOR_FAULT` after 10 s | **PASS** (`test_l20_soil_fault_debounce_daily_unaffected`, `COM6` `boot=4 up=11 SENSOR_FAULT tank=3`, plus UNCAL echo regression test proving valid tanks 0..2 do not fault) | Triggered on `COM6`; Android shade pending |
| **T21** | Board reboot resets `id=1`, `boot` increments, notification still fires | **PASS** (`test_events_boot_counter_and_reboot_recovery_copy`, `notification_rewrite_test` `boot:id` dedupe + `/admin/reboot` integration test) | **PENDING** Android phone + live board reboot check |
| **T22** | Offline reconnect replay with >3 missed alerts collapses into 1 summary | **PASS** (`notification_rewrite_test` >3 missed events summary collapse & `EventStore` retention) | **PENDING** real Android Wi-Fi disconnect/reconnect test |
| **T23** | App backgrounded / screen locked heads-up notification | Manual Android device test required | **PENDING** real Android APK install on phone (`tank_alerts_v2` `Importance.max` / `NotificationVisibility.public` configured) |
| **T24** | App swiped away while foreground service runs | Manual Android device test required | **PENDING** real Android APK install (`dataSync` service declared in `AndroidManifest.xml`) |
| **T25** | Notification permission denied diagnostics & banner | **PASS** (`notification_rewrite_test` widget test on `NotificationDiagnosticsScreen`) | Diagnostics UI verified; Android OS deny prompt pending device test |
| **T26** | Shade persistent notification live text updates | **PASS (unit)** (`BackgroundService` live text formatting test in `notification_rewrite_test`) | **PENDING** real Android shade runtime test |
| **T27** | `notify test` from COM6 / WS appears in event ring & notifies | **PASS** (`COM6` `notify test TANK_FULL 1`, `TANK_LOW 0`, `DAILY_SWITCH 0` in `events`; `notification_rewrite_test` `sendNotifyTest`) | `COM6` event creation confirmed; phone shade display pending APK + Wi-Fi connection |
| **T28** | Serial `dist` vs app `gd/rd/cd` agree within 0.3 cm | Requires simultaneous PC serial + Android SoftAP `192.168.4.1` connection | **PENDING** live SoftAP cross-check |
| **T29** | `sim level` while channels OFF fires event, never starts pump, expires in 60s | **PASS** (`test_uncal_tank_with_valid_echo_no_sensor_fault_and_sim_expiry` 60s expiry, `COM6` `sim level 2 99` emitted `TANK_FULL` with `dm=0, gm=0, ds=0, gp=false`) | Bench & host verified |
| **T30** | `sim level` refused while Daily/Garden channel active | **PASS** (`serial_cli.cpp` rejects `dm != CH_OFF || gm != CH_OFF || active`) | Code-verified; serial refusal when active pending channel-on bench test |
