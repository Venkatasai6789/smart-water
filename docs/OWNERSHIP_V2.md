# File Ownership (v2: Calibration & Notifications)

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

Cross-agent calls that are agreed in advance:
- F2 calls `registerCalApi`, `calToJson`, `tankReading` (F1).
- F1 calls `eventInject`, `simLevelOverride`, `eventsDump` (F2).
Both are declared in headers by their owner before the other starts, and listed in the contract delta, so neither waits for the other.
