# Smart Water

A Flutter companion app and ESP32 firmware for monitoring three water tanks and managing daily supply and garden watering. The app displays tank levels, sensor health, pump state, usage, alerts, and calibration data from the device.

## App Screenshots

Captured from the running Android emulator with seeded mock data. The emulator screenshots show the app interface; they do not represent live readings from a connected ESP32.

<p align="center">
  <img src="docs/screenshots/01-home.png" alt="Home dashboard showing Ground, Rain, and Recycle tank levels" height="560">
  <img src="docs/screenshots/02-control.png" alt="Control center for daily supply and garden watering" height="560">
  <img src="docs/screenshots/03-device.png" alt="ESP32 device status and calibration shortcuts" height="560">
</p>

<p align="center">
  <img src="docs/screenshots/04-calibration.png" alt="Sensor calibration and tank telemetry screen" height="560">
  <img src="docs/screenshots/05-calibration-wizard.png" alt="Guided calibration wizard with tank selection" height="560">
</p>

## What It Does

- Monitors Ground, Rain, and Recycle tank levels plus soil moisture.
- Shows connection state, sensor health, recent events, alerts, and pump usage.
- Provides Daily Supply and Garden Watering controls with Off, Auto, and Manual modes where supported by the device.
- Provides emergency stop, sensor calibration, a guided calibration flow, and hardware diagnostics.
- Runs pump and safety logic on the ESP32 so automatic operation does not depend on the phone remaining connected.

## System Overview

```text
Flutter app  ── local Wi-Fi SoftAP ──  ESP32 firmware
              WebSocket + HTTP/REST
                                         ├─ 3 ultrasonic tank sensors
                                         ├─ soil-moisture sensor
                                         ├─ 3 relay-controlled pumps
                                         └─ 16×2 I²C LCD
```

The ESP32 creates the `SmartWater_ESP32` Wi-Fi network and serves the device API at `192.168.4.1`. The Flutter app uses a WebSocket for live state and commands, with HTTP endpoints for device operations and fallback data requests. The device protocol and control rules are documented in [`docs/CONTRACT.md`](docs/CONTRACT.md).

### Control behavior

- **Daily Supply** controls the Ground and Rain pumps. Auto mode prioritizes Ground and changes to Rain when Ground reaches the low threshold; the firmware applies recovery hysteresis before a tank becomes usable again.
- **Garden Watering** controls the Recycle pump. Auto mode uses the soil-moisture thresholds, run-time limit, and cooldown enforced by the firmware.
- **Calibration** is blocked while a pump channel is active. Calibration values are stored by the ESP32 and restored after restart.
- **Manual operation** is device-confirmed. Firmware safety checks, sensor validity, tank thresholds, and link-loss handling remain in effect.

Refer to the firmware configuration for the board pin map and thresholds: [`firmware/swm_firmware/src/config.h`](firmware/swm_firmware/src/config.h).

## Project Structure

| Path | Purpose |
| --- | --- |
| `lib/` | Flutter screens, models, providers, services, theme, and widgets |
| `firmware/swm_firmware/src/` | ESP32 Arduino firmware, device API, sensors, control, storage, and display |
| `firmware/test/` | PlatformIO firmware logic tests |
| `test/` | Flutter unit and widget tests |
| `docs/CONTRACT.md` | App-to-firmware protocol and control contract |
| `docs/HARDWARE_TEST_CHECKLIST.md` | Physical hardware verification checklist |
| `docs/screenshots/` | Current emulator captures used in this README |

## Run the Flutter App

Install Flutter and an Android emulator or device, then run:

```bash
flutter pub get
flutter run
```

To preview the interface without an ESP32, run with the included mock device service:

```bash
flutter run --dart-define=USE_MOCK=true
```

Mock mode provides sample tank readings and simulated device state. It is intended for UI development and screenshots; pump controls do not operate physical hardware. A debug build without this flag uses the ESP32 service and expects a reachable device. Join the phone to the ESP32 network before connecting.

Build the Android app:

```bash
flutter build apk
```

Build the mock-powered web preview:

```bash
flutter build web --dart-define=USE_MOCK=true
```

## Build the ESP32 Firmware

Install [PlatformIO Core](https://platformio.org/install/cli) and connect an ESP32 Dev Module. From the repository root:

```bash
pio run -e esp32dev
pio run -e esp32dev -t upload
pio device monitor -b 115200
```

Review the pin assignments and network settings in `firmware/swm_firmware/src/config.h` and the API contract before wiring or flashing hardware. Set and protect the SoftAP password on the device; do not commit personal Wi-Fi credentials, broker credentials, or other secrets.

## Development Checks

```bash
flutter analyze
pio run -e esp32dev
```

For the Flutter test suite, run `flutter test`. For firmware host tests, run `pio test -e native` where the host test environment is available.

## Documentation

- [Device protocol and control rules](docs/CONTRACT.md)
- [Hardware test checklist](docs/HARDWARE_TEST_CHECKLIST.md)
- [Calibration and notification test matrix](docs/CAL_NOTIFY_TEST_MATRIX.md)
- [Firmware integration notes](docs/INTEGRATION_REPORT.md)

## License

No license file is currently included. Add a `LICENSE` file before redistributing this project under an open-source license.
