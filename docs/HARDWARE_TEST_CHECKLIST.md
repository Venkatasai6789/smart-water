# Hardware Test Checklist (H1 - H13)

This checklist verifies the physical ESP32 hardware, sensors, relays, LCD, Wi-Fi SoftAP, and the mobile application on a live device.

| Field | Value |
|---|---|
| **Tester** | |
| **Date** | |
| **Firmware Build (`GET /api/info`)** | |
| **App Version** | |
| **Hardware Board / Serial** | |

| ID | Scenario | Preconditions & Procedure | Expected Result | Result | Notes / Observations |
|---|---|---|---|---|---|
| **H1** | Boot, join Wi-Fi, open app | 1. Power on ESP32 board.<br>2. Phone joins `SmartWater_ESP32` Wi-Fi.<br>3. Open Smart Water Flutter app. | Live values appear in app within 1 s. Relays remain OFF at boot (pre-loaded OFF before pinMode OUTPUT; no relay clicks). | | |
| **H2** | Hand in front of each ultrasonic | 1. Place hand at different distances (e.g., 5 cm, 15 cm, 25 cm) in front of Ground, Rain, and Recycle HC-SR04 sensors. | Tank `%` and `cm` (`gd`, `rd`, `cd`) change smoothly in app and on LCD without false `FAULT` states. | | |
| **H3** | Tank at 90% or more | 1. Fill tank (or place target) so level reaches $\ge 90\%$. | App receives `TANK_FULL` event and shows one notification, tank chip displays `FULL`, and LCD shows the full alert. | | |
| **H4** | Stay above 90 then fall below 85 and refill | 1. Hold level $\ge 90\%$ for several seconds.<br>2. Drop level below $85\%$.<br>3. Refill to $\ge 90\%$. | Exactly one notification per fill cycle. No repeat notifications while staying above $90\%$; re-arms only after dropping below $85\%$. | | |
| **H5** | Phone away while tank fills, then reconnect | 1. Disconnect phone from `SmartWater_ESP32` (or background/close app).<br>2. Fill tank past $90\%$ on hardware.<br>3. Reconnect phone Wi-Fi and open app. | App fetches missed events (`/api/events?since=ID`) on reconnect; missed `TANK_FULL` event is delivered and shown. | | |
| **H6** | Dry soil with Garden Auto | 1. Set soil sensor to dry ($\le 35\%$).<br>2. Set Garden mode to `AUTO`.<br>3. Ensure Recycle tank is usable ($\ge 10\%$). | Recycle relay turns ON. Daily channel remains completely unaffected. | | |
| **H7** | Daily Auto plus Garden Auto, dry soil | 1. Set Daily mode to `AUTO` (Ground $\ge 20\%$).<br>2. Set Garden mode to `AUTO` with dry soil ($\le 35\%$) and Recycle usable. | Ground relay and Recycle relay are ON together (energized with 500 ms power stagger). | | |
| **H8** | Phone Wi-Fi off | 1. Run one channel in `AUTO` and one in `MANUAL` (or test each).<br>2. Turn phone Wi-Fi OFF. | `AUTO` channels keep running locally. `MANUAL` channels turn OFF after 30 s without heartbeat (`LINK_LOST_MANUAL`). | | |
| **H9** | Emergency stop | 1. Trigger Emergency Stop while pumps run.<br>2. Drop/reconnect Wi-Fi.<br>3. Release Emergency Stop. | All relays turn OFF immediately; E-stop stays latched across disconnect/reconnect; releasing E-stop leaves both channels OFF. | | |
| **H10** | Calibrate then reboot | 1. Set both channels OFF.<br>2. Calibrate empty/full tank distances and soil dry/wet.<br>3. Power cycle / reboot ESP32. | Calibration values persist in NVS and are restored on boot (`cfg.emptyCm`, `cfg.fullCm`, `cfg.soilDry`, `cfg.soilWet`). | | |
| **H11** | Today's Usage matches real runtime | 1. Run Ground, Rain, or Recycle pump for a measured duration (e.g., 60 s or 120 s).<br>2. Inspect Today's Usage in app and `GET /api/usage`. | `use.g`, `use.r`, `use.c` match actual elapsed pump runtime ($\pm 1$ s). | | |
| **H12** | Android with mobile data on | 1. Keep cellular mobile data ON on Android phone.<br>2. Connect to `SmartWater_ESP32` SoftAP.<br>3. Open app. | App still reaches `192.168.4.1` (HTTP + WebSocket) without traffic being routed exclusively over cellular. | | |
| **H13** | OTA with a pump running | 1. Start any pump (Daily or Garden).<br>2. Attempt OTA firmware upload via `POST /update` with Basic Auth. | OTA request is rejected (HTTP 409) while any pump is running. | | |
