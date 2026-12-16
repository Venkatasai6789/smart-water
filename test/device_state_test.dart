import 'package:flutter_test/flutter_test.dart';
import 'package:smart_water/models/device_state.dart';

void main() {
  group('DeviceState Truth Table & Lock Logic Tests (Logic v2 / Contract 2.9)', () {
    test('1. Emergency Stop Latched: All tanks locked with exact reason', () {
      const state = DeviceState(
        estop: true,
        online: true,
        dailyMode: ChannelMode.manual,
        gardenMode: ChannelMode.manual,
      );

      for (final tank in TankId.values) {
        expect(state.isTankLocked(tank), isTrue);
        expect(state.lockReason(tank), 'Emergency stop');
      }
    });

    test('2. Device Offline: All tanks locked with exact reason', () {
      const state = DeviceState(
        estop: false,
        online: false,
        dailyMode: ChannelMode.manual,
        gardenMode: ChannelMode.manual,
      );

      for (final tank in TankId.values) {
        expect(state.isTankLocked(tank), isTrue);
        expect(state.lockReason(tank), 'Device offline');
      }
    });

    test('3. Channels Off: Daily tanks and Garden tank locked with respective reasons', () {
      const state = DeviceState(
        estop: false,
        online: true,
        dailyMode: ChannelMode.off,
        gardenMode: ChannelMode.off,
      );

      expect(state.isTankLocked(TankId.ground), isTrue);
      expect(state.lockReason(TankId.ground), 'Set Daily to Manual first');

      expect(state.isTankLocked(TankId.rain), isTrue);
      expect(state.lockReason(TankId.rain), 'Set Daily to Manual first');

      expect(state.isTankLocked(TankId.recycle), isTrue);
      expect(state.lockReason(TankId.recycle), 'Set Garden to Manual first');
    });

    test('4. Daily Auto & Garden Auto: Locked with Auto is ON reason', () {
      const state = DeviceState(
        estop: false,
        online: true,
        dailyMode: ChannelMode.auto,
        gardenMode: ChannelMode.auto,
      );

      for (final tank in TankId.values) {
        expect(state.isTankLocked(tank), isTrue);
        expect(state.lockReason(tank), 'Auto is ON');
      }
    });

    test('5. Daily Manual + Garden Off: Ground & Rain unlocked; Recycle locked with Garden off', () {
      const state = DeviceState(
        estop: false,
        online: true,
        dailyMode: ChannelMode.manual,
        gardenMode: ChannelMode.off,
        ground: 80,
        rain: 100,
        recycle: 70,
        groundStatus: TankStatus.ok,
        rainStatus: TankStatus.ok,
        recycleStatus: TankStatus.ok,
      );

      expect(state.isTankLocked(TankId.ground), isFalse);
      expect(state.lockReason(TankId.ground), isNull);

      expect(state.isTankLocked(TankId.rain), isFalse);
      expect(state.lockReason(TankId.rain), isNull);

      expect(state.isTankLocked(TankId.recycle), isTrue);
      expect(state.lockReason(TankId.recycle), 'Set Garden to Manual first');
    });

    test('6. Daily Off + Garden Manual: Ground & Rain locked; Recycle unlocked', () {
      const state = DeviceState(
        estop: false,
        online: true,
        dailyMode: ChannelMode.off,
        gardenMode: ChannelMode.manual,
        ground: 50,
        rain: 60,
        recycle: 70,
        groundStatus: TankStatus.ok,
        rainStatus: TankStatus.ok,
        recycleStatus: TankStatus.ok,
      );

      expect(state.isTankLocked(TankId.ground), isTrue);
      expect(state.lockReason(TankId.ground), 'Set Daily to Manual first');

      expect(state.isTankLocked(TankId.rain), isTrue);
      expect(state.lockReason(TankId.rain), 'Set Daily to Manual first');

      expect(state.isTankLocked(TankId.recycle), isFalse);
      expect(state.lockReason(TankId.recycle), isNull);
    });

    test('7. Daily Manual + Garden Manual: All healthy tanks unlocked', () {
      const state = DeviceState(
        estop: false,
        online: true,
        dailyMode: ChannelMode.manual,
        gardenMode: ChannelMode.manual,
        ground: 50,
        rain: 60,
        recycle: 70,
        groundStatus: TankStatus.ok,
        rainStatus: TankStatus.ok,
        recycleStatus: TankStatus.ok,
      );

      for (final tank in TankId.values) {
        expect(state.isTankLocked(tank), isFalse);
        expect(state.lockReason(tank), isNull);
      }
    });

    test('8. Tank Low (< 10%): Locked with Tank low', () {
      const state = DeviceState(
        estop: false,
        online: true,
        dailyMode: ChannelMode.manual,
        gardenMode: ChannelMode.manual,
        ground: 8,
        rain: 50,
        recycle: 50,
        groundStatus: TankStatus.low,
        rainStatus: TankStatus.ok,
        recycleStatus: TankStatus.ok,
      );

      expect(state.isTankLocked(TankId.ground), isTrue);
      expect(state.lockReason(TankId.ground), 'Tank low');

      expect(state.isTankLocked(TankId.rain), isFalse);
    });

    test('9. Tank Sensor Fault: Locked with Tank sensor fault', () {
      const state = DeviceState(
        estop: false,
        online: true,
        dailyMode: ChannelMode.manual,
        gardenMode: ChannelMode.manual,
        ground: null,
        groundStatus: TankStatus.fault,
        rainStatus: TankStatus.ok,
        recycleStatus: TankStatus.ok,
      );

      expect(state.isTankLocked(TankId.ground), isTrue);
      expect(state.lockReason(TankId.ground), 'Tank sensor fault');
    });

    test('10. Tank Not Calibrated: Uncalibrated tank reports fault and is locked', () {
      const state = DeviceState(
        estop: false,
        online: true,
        dailyMode: ChannelMode.manual,
        gardenMode: ChannelMode.manual,
        recycleStatus: TankStatus.fault,
      );

      expect(state.isTankLocked(TankId.recycle), isTrue);
      expect(state.lockReason(TankId.recycle), 'Tank sensor fault');
    });

    test('11. fromJson parses Contract 2.4 state payload accurately', () {
      final json = {
        't': 'state',
        'seq': 100,
        'g': 78,
        'r': 100,
        'c': 37,
        'gs': 'OK',
        'rs': 'FULL',
        'cs': 'OK',
        'soil': 35,
        'soilRaw': 2400,
        'soilSt': 'DRY',
        'dm': 1,
        'gm': 0,
        'dt': 0,
        'ds': 1,
        'gp': false,
        'estop': false,
        'alert': 'DAILY SUPPLY ACTIVE',
        'alertCode': 'DAILY_ACTIVE',
        'rssi': -61,
        'dRun': 124,
        'gRun': 0,
        'up': 8040,
        'online': true,
      };

      final state = DeviceState.fromJson(json);

      expect(state.ground, 78);
      expect(state.rain, 100);
      expect(state.recycle, 37);
      expect(state.groundStatus, TankStatus.ok);
      expect(state.rainStatus, TankStatus.full);
      expect(state.recycleStatus, TankStatus.ok);
      expect(state.soil, 35);
      expect(state.soilStatus, 'DRY');
      expect(state.dailyMode, ChannelMode.auto);
      expect(state.gardenMode, ChannelMode.off);
      expect(state.dailySource, TankId.ground);
      expect(state.isPumpOn(TankId.ground), isTrue);
      expect(state.isPumpOn(TankId.rain), isFalse);
      expect(state.isPumpOn(TankId.recycle), isFalse);
      expect(state.estop, isFalse);
      expect(state.rssi, -61);
      expect(state.dailyRunSec, 124);
      expect(state.uptimeSec, 8040);
    });
  });
}
