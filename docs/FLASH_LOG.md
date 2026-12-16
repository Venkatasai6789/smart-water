# Flash Log (COM6)

- **Date / Time**: 2026-11-25 13:45:30 IST
- **Target Device**: ESP32-D0WD-V3 (revision v3.1) on COM6
- **MAC Address**: `[hardware address redacted]`
- **Flash Size**: 4MB (min_spiffs partition: app size 1018011 bytes / ~1.9MB partition, 51.8% used; RAM: 51568 / 327680 bytes, 15.7% used)
- **Baud Rate**: 460800
- **Firmware Version**: 2.0.0 (Device ID: `ESP32_SWM_01`)
- **Status**: SUCCESS
- **Result Output**:
  - `bootloader.bin` wrote 23520 bytes at `0x00001000`.
  - `partitions.bin` wrote 3072 bytes at `0x00008000`.
  - `boot_app0.bin` wrote 8192 bytes at `0x0000e000`.
  - `firmware.bin` wrote 1039280 bytes at `0x00010000`.
  - Hard resetting via RTS pin.

### Boot Output Verified
```
[BOOT] SmartWater Firmware v2.0.0 (ESP32_SWM_01)
[BOOT] SoftAP started: SSID=SmartWater_ESP32, IP=192.168.4.1, ch=1, max=4
[BOOT] Free heap: 194164 bytes
```
