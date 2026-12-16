# File Ownership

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
