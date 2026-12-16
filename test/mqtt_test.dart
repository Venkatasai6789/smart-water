import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_water/models/device_state.dart';
import 'package:smart_water/providers/device_provider.dart';
import 'package:smart_water/services/mock_device_service.dart';

void main() {
  group('MQTT Protocol & Payload Tests', () {
    test('DeviceState accurately parses firmware MQTT state payload', () {
      final jsonPayload = jsonDecode('''
      {
        "tanks": {
          "ground": {"pct": 82, "cm": 7.2, "status": "OK"},
          "rain": {"pct": 95, "cm": 4.1, "status": "OK"},
          "recycle": {"pct": 40, "cm": 15.3, "status": "OK"}
        },
        "soil": {"pct": 45, "status": "OK"},
        "mode": "DAILY",
        "control": "AUTO",
        "active_source": "GROUND",
        "pump_on": true,
        "estop": false,
        "alert": "DAILY SUPPLY ACTIVE",
        "rssi": -65,
        "run_sec": 45,
        "uptime_sec": 3600
      }
      ''') as Map<String, dynamic>;

      final state = DeviceState.fromJson(jsonPayload);
      expect(state.ground, 82);
      expect(state.rain, 95);
      expect(state.recycle, 40);
      expect(state.soil, 45);
      expect(state.mode, OperatingMode.daily);
      expect(state.control, ControlMode.auto);
      expect(state.activeSource, TankId.ground);
      expect(state.pumpOn, true);
      expect(state.estop, false);
      expect(state.alert, 'DAILY SUPPLY ACTIVE');
    });

    test('DeviceState handles null sensor faults from MQTT JSON', () {
      final jsonPayload = jsonDecode('''
      {
        "tanks": {
          "ground": {"pct": null, "cm": null, "status": "FAULT"},
          "rain": {"pct": 100, "cm": 3.0, "status": "OK"},
          "recycle": {"pct": null, "cm": null, "status": "UNCALIBRATED"}
        },
        "soil": {"pct": null, "status": "UNKNOWN"},
        "mode": "OFF",
        "control": "MANUAL",
        "active_source": "NONE",
        "pump_on": false,
        "estop": true,
        "alert": "EMERGENCY STOP ACTIVE",
        "rssi": -72,
        "run_sec": 0,
        "uptime_sec": 120
      }
      ''') as Map<String, dynamic>;

      final state = DeviceState.fromJson(jsonPayload);
      expect(state.ground, isNull);
      expect(state.groundHealth, TankHealth.fault);
      expect(state.recycleHealth, TankHealth.uncalibrated);
      expect(state.soil, isNull);
      expect(state.soilStatus, 'UNKNOWN');
      expect(state.estop, true);
    });

    test('DeviceProvider can hot-switch between services', () {
      final mock1 = MockDeviceService();
      final provider = DeviceProvider(service: mock1);
      expect(provider.isMock, isTrue);

      final mock2 = MockDeviceService();
      provider.switchService(mock2);
      expect(provider.isMock, isTrue);

      provider.dispose();
    });
  });
}
