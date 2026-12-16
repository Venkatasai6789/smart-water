# Notification System Diagnosis Report (`NOTIFY_DIAGNOSIS.md`)

**Date:** 2026-11-26  
**Scope:** Android Notification Shade Delivery, Deduplication, Isolate Ownership, Background Service, and Alert Matrix

---

## 1. Executive Summary & Root Cause Analysis

Inspection of the Flutter codebase and Android configuration revealed why notifications failed to appear in the Android notification shade during real operation and after ESP32 reboots.

| Suspected Cause | Verified Status & Evidence in Repository | Remediation |
|---|---|---|
| **a. Orphaned Services (Never Wired to Live Stream)** | **CRITICAL BUG FOUND:** Grep across `lib/` showed zero call sites invoking `NotificationService.instance.init()`, `handleDeviceEvent()`, `onStateUpdate()`, `checkAndRequestPermission()`, or `BackgroundService.instance.start()`. `DeviceProvider._captureDeviceEvent()` (`lib/providers/device_provider.dart:254`) only pushed to an in-memory `_alertsHistory` list (`AlertItem`) and never forwarded events to `NotificationService` or `EventStore`. | Wire `NotificationService` and `BackgroundService` directly in `main.dart` / `DeviceProvider` / `ShellScreen` so every WebSocket/HTTP state & event update flows through `NotificationService` and `EventStore`. |
| **b. Event Deduplication by `id` Alone (Post-Reboot Drop)** | **CONFIRMED:** ESP32 firmware resets `event.id` back to `1` on every boot while incrementing `boot` in NVS. Previously `EventStore` compared `id <= _lastSeenId`, silently dropping all post-reboot events until `id` exceeded the previous boot's max ID. | Updated `EventStore` and `DeviceEvent.dedupeKey` to composite `'$boot:$id'`, persisted `lastBoot` + `lastSeenId` together, and call `prefs.reload()` before cross-isolate reads. |
| **c. Missing / Wrong Small Icon Drawable (`ic_stat_water`)** | **CONFIRMED:** `android/app/src/main/res/drawable/` had `ic_notification.xml` but lacked `ic_stat_water.xml`. On Android, an invalid or non-monochrome small icon causes `flutter_local_notifications` to fail silently or throw `invalid_icon`. | Added monochrome white-on-transparent vector `android/app/src/main/res/drawable/ic_stat_water.xml` and configured `AndroidInitializationSettings('@drawable/ic_stat_water')`. |
| **d. Channel Immutability & Low Importance** | **CONFIRMED:** `NotificationChannels.tankAlertsId = 'tank_alerts'` was created with `Importance.high`. On Android 8+, channel importance/visibility/sound become immutable once registered. | Created new versioned channel `tank_alerts_v2` with `Importance.max`, `Priority.high`, `NotificationVisibility.public`, sound, and vibration enabled. |
| **e. Unawaited `initialize()` Before `show()`** | **CONFIRMED:** `NotificationService.handleDeviceEvent()` did not await `init()` before invoking `_pluginAdapter.showNotification()`. Calling `show()` before initialization causes dropped alerts. | Ensure `await init()` runs inside `handleDeviceEvent()` if `!_initialized`, and await `NotificationService.instance.init()` at app startup before connecting. |
| **f. Multi-Isolate Conflict / Ownership Race** | **CONFIRMED:** `SmartWaterTaskHandler` runs in a background isolate while the UI runs in the main isolate. Without a Single-Owner rule and `SharedPreferences.reload()`, isolates either clash or read stale `lastBoot`/`lastSeenId` caches. | Implemented **Single Owner Rule**: when the Android foreground service is running, it coordinates ownership (`isForegroundServiceOwning`); otherwise UI isolate owns dispatch. Both call `prefs.reload()`. |
| **g. Wi-Fi / App-Killed Constraint Unexplained** | **CONFIRMED:** When phone disconnects from `SmartWater_ESP32` SoftAP or the app is killed, no socket connection exists. | Surfaced clear notice in Alert Settings, Persistent Shade Notification (`Searching for SmartWater_ESP32`), and Diagnostics screen. Reconnect replays missed events via `GET /api/events`. |
| **h. Missing Android 14 Foreground Service Type & Battery Exemption** | **CONFIRMED:** `AndroidManifest.xml` declared `FOREGROUND_SERVICE`, missing `FOREGROUND_SERVICE_DATA_SYNC`, `<service ... android:foregroundServiceType="dataSync"/>`, and `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`. | Added Android 14 permissions and `dataSync` service declaration in `AndroidManifest.xml`, plus battery-optimization exemption prompt/status after first connection. |
| **i. Unhandled `show()` Errors & Missing Diagnostic Visibility** | **CONFIRMED:** Exceptions during `showNotification()` only printed to `debugPrint` with no surfaced diagnostic history. | Wrapped `showNotification()` in `try/catch`, recorded `_lastNotificationStatus` and `_lastError` with timestamp, and built `NotificationDiagnosticsScreen`. |

---

## 2. Notification Matrix Gaps Identified

1. **Missing Contract v1.1 Event Codes in Preferences & Channel Routing:**
   - Added toggles and notification matrix formatting for:
     - `DAILY_SWITCH` (`LOW`, `FAULT`, `RECOVERED`)
     - `DAILY_NO_SOURCE`
     - `DAILY_MANUAL_STOPPED`
     - `RECYCLE_LOW_WAIT`
   - Ensured `CAL_DONE` is logged to `EventStore` **only** and never triggers an OS notification.
2. **Notification ID Stacking vs Deterministic Slot Updates:**
   - Replaced raw `event.id` notification IDs (which stack endlessly) with deterministic IDs derived from `(code, tank)` hash/mapping so repeated alerts of the same type cleanly update the active notification.
3. **Reconnect Replay Storm Suppression:**
   - If `processFetchedEvents()` receives `> 3` new/unseen events after reconnect, all events are stored in `EventStore`, and a single collapsed summary notification `"While you were away: <N> new alerts"` is posted instead of flooding the shade.
4. **3-Second App-Side Fallback Watchdog:**
   - Extended fallback tracking from `full[]`-only to both `state.full[]` and `state.lowf[]` `false -> true` transitions with 3-second grace and 60-second `(tank, code)` deduplication window.
