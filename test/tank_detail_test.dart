import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:smart_water/providers/device_provider.dart';
import 'package:smart_water/screens/control_screen.dart';
import 'package:smart_water/screens/tank_detail_screen.dart';
import 'package:smart_water/services/device_service.dart';
import 'package:smart_water/services/mock_device_service.dart';
import 'package:smart_water/widgets/pump_switch.dart';
import 'package:smart_water/widgets/status_chip.dart';
import 'package:smart_water/widgets/tank_detail/tank_detail_data.dart';

class _SpyDeviceService extends MockDeviceService {
  final _customStateController = StreamController<DeviceState>.broadcast();
  final DeviceState _customState;
  final List<TankId?> dailyTankCalls = [];
  final List<bool> gardenPumpCalls = [];

  _SpyDeviceService(this._customState) : super(autoStart: false);

  @override
  DeviceState get currentState => _customState;

  @override
  ConnectionStatus get currentConnection => _customState.connectionStatus;

  @override
  Stream<DeviceState> get state => _customStateController.stream;

  @override
  Stream<DeviceState> get stream => _customStateController.stream;

  @override
  Future<CmdResult> setDailyTank(TankId? tank) async {
    dailyTankCalls.add(tank);
    return const CmdResult.success();
  }

  @override
  Future<CmdResult> setGardenPump(bool on) async {
    gardenPumpCalls.add(on);
    return const CmdResult.success();
  }

  @override
  void dispose() {
    _customStateController.close();
    super.dispose();
  }
}

class _SpyDeviceProvider extends DeviceProvider {
  final _SpyDeviceService spyService;

  _SpyDeviceProvider._(this.spyService) : super(service: spyService);

  factory _SpyDeviceProvider(DeviceState initial) =>
      _SpyDeviceProvider._(_SpyDeviceService(initial));

  @override
  Future<bool> setDailyTank(TankId? tank) async {
    final res = await spyService.setDailyTank(tank);
    return res.ok;
  }

  @override
  Future<bool> setGardenPump(bool on) async {
    final res = await spyService.setGardenPump(on);
    return res.ok;
  }
}

Widget _wrapScreen({
  required DeviceProvider provider,
  required Widget child,
  Size size = const Size(412, 915),
  double textScale = 1.0,
}) {
  return ChangeNotifierProvider<DeviceProvider>.value(
    value: provider,
    child: MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
      ),
      child: MaterialApp(home: child),
    ),
  );
}

void main() {
  group('TankDetailData defensive JSON parsing', () {
    test('parses Contract 2.4 JSON payload and handles faults/malformed types', () {
      final good = TankDetailData.fromJson({
        'g': '78',
        'gs': 'OK',
        'gd': '22.4',
        'dm': 2,
        'ds': 1,
        'dRun': 95,
        'cfg': {'low': 12, 'rec': 25, 'full': 92, 'maxRun': 900},
      }, TankId.ground);

      expect(good.level, 78);
      expect(good.percentText, '78%');
      expect(good.distanceCm, 22.4);
      expect(good.distanceText, '22.4 cm distance');
      expect(good.isRunning, isTrue);
      expect(good.chipLabel, 'RUNNING');
      expect(good.sensorChipLabel, 'OK');
      expect(good.protectionLimitsCutoffText, 'Cutoff 12% - Recovers 25%');
      expect(good.protectionLimitsMaxRunText, 'Max run 15 min');
      expect(good.modeStripText, 'Mode: Daily - Manual');
      expect(good.runSec, 95);

      final fault = TankDetailData.fromJson({
        'r': -1,
        'rs': 'FAULT',
        'rd': -1,
        'dm': 'invalid',
        'cfg': 'not_a_map',
      }, TankId.rain);

      expect(fault.level, isNull);
      expect(fault.percentText, '--');
      expect(fault.status, 'FAULT');
      expect(fault.distanceCm, isNull);
      expect(fault.distanceText, 'No echo');
      expect(fault.caption, 'No sensor reading');
      expect(fault.modeStripText, 'Mode: Daily - Off');
      expect(fault.protectionLimitsCutoffText, 'Cutoff 10% - Recovers 20%');
      expect(fault.protectionLimitsMaxRunText, 'Max run 10 min');
    });
  });

  group('TankDetailScreen all three tanks', () {
    testWidgets('Ground tank shows priority, mode, distance, and limits',
        (tester) async {
      final provider = _SpyDeviceProvider(const DeviceState(
        ground: 78,
        groundStatus: TankStatus.ok,
        groundDistance: 22.4,
        dailyMode: ChannelMode.auto,
        dailySource: null,
        cfg: DeviceConfig(low: 10, rec: 20, full: 90, maxRun: 600),
        online: true,
        connectionStatus: ConnectionStatus.connected,
      ));

      await tester.pumpWidget(_wrapScreen(
        provider: provider,
        child: const TankDetailScreen(tankId: TankId.ground),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Ground Tank'), findsOneWidget);
      expect(find.text('Daily priority 1'), findsOneWidget);
      expect(find.text('Mode: Daily - Auto'), findsOneWidget);
      expect(find.text('22.4 cm distance'), findsOneWidget);
      expect(find.text('Cutoff 10% - Recovers 20%'), findsOneWidget);
      expect(find.text('Max run 10 min'), findsOneWidget);
      expect(find.text('Level normal'), findsOneWidget);
      expect(find.text('OK'), findsNWidgets(2));
      expect(find.text('Auto is ON'), findsOneWidget);
    });

    testWidgets('Rain tank shows backup rule, FULL state, and mode',
        (tester) async {
      final provider = _SpyDeviceProvider(const DeviceState(
        rain: 100,
        rainStatus: TankStatus.full,
        rainDistance: 2.0,
        full: [false, true, false],
        dailyMode: ChannelMode.manual,
        dailySource: null,
        online: true,
        connectionStatus: ConnectionStatus.connected,
      ));

      await tester.pumpWidget(_wrapScreen(
        provider: provider,
        child: const TankDetailScreen(tankId: TankId.rain),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Rain Tank'), findsOneWidget);
      expect(find.text('Daily backup'), findsOneWidget);
      expect(find.text('Mode: Daily - Manual'), findsOneWidget);
      expect(find.text('2.0 cm distance'), findsOneWidget);
      expect(find.text('FULL'), findsNWidgets(2));
      expect(find.text('Tank full. Stop filling.'), findsOneWidget);
    });

    testWidgets('Recycle tank shows Garden only rule, gm mode, and gp switch',
        (tester) async {
      final provider = _SpyDeviceProvider(const DeviceState(
        recycle: 42,
        recycleStatus: TankStatus.ok,
        recycleDistance: 11.5,
        dailyMode: ChannelMode.auto,
        gardenMode: ChannelMode.manual,
        gardenPumpOn: true,
        gardenRunSec: 65,
        online: true,
        connectionStatus: ConnectionStatus.connected,
      ));

      await tester.pumpWidget(_wrapScreen(
        provider: provider,
        child: const TankDetailScreen(tankId: TankId.recycle),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Recycle Tank'), findsOneWidget);
      expect(find.text('Garden only. Never used for daily'), findsOneWidget);
      expect(find.text('Mode: Garden - Manual'), findsOneWidget);
      expect(find.text('11.5 cm distance'), findsOneWidget);
      expect(find.text('RUNNING'), findsOneWidget);
      expect(find.text('Active runtime: 01:05'), findsOneWidget);
      expect(find.text('ON'), findsOneWidget);

      await tester.ensureVisible(find.byType(PumpSwitch));
      await tester.tap(find.byType(PumpSwitch));
      await tester.pump();
      expect(provider.spyService.gardenPumpCalls, [false]);
    });
  });

  group('TankDetailScreen all chip states & commands', () {
    testWidgets('LOW state shows LOW chip, dry-run caption, and lockReason',
        (tester) async {
      final provider = _SpyDeviceProvider(const DeviceState(
        ground: 7,
        groundStatus: TankStatus.low,
        groundDistance: 18.7,
        dailyMode: ChannelMode.manual,
        dailySource: null,
        cfg: DeviceConfig(low: 10, rec: 20, full: 90, maxRun: 600),
        online: true,
        connectionStatus: ConnectionStatus.connected,
      ));

      await tester.pumpWidget(_wrapScreen(
        provider: provider,
        child: const TankDetailScreen(tankId: TankId.ground),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('LOW'), findsNWidgets(2));
      expect(
        find.text('Below 10% - Protected against dry-run'),
        findsOneWidget,
      );
      expect(find.text('Tank low'), findsOneWidget);
      expect(find.text('18.7 cm distance'), findsOneWidget);
    });

    testWidgets('FAULT state shows -- percent, FAULT chip, No echo, and caption',
        (tester) async {
      final provider = _SpyDeviceProvider(const DeviceState(
        ground: null,
        groundStatus: TankStatus.fault,
        groundDistance: null,
        dailyMode: ChannelMode.manual,
        dailySource: null,
        online: true,
        connectionStatus: ConnectionStatus.connected,
      ));

      await tester.pumpWidget(_wrapScreen(
        provider: provider,
        child: const TankDetailScreen(tankId: TankId.ground),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('--'), findsOneWidget);
      expect(find.text('FAULT'), findsNWidgets(2)); // Hero + Level Sensor StatusChips
      expect(find.text('No sensor reading'), findsOneWidget);
      expect(find.text('No echo'), findsOneWidget);
      expect(find.text('Tank sensor fault'), findsOneWidget);
    });

    testWidgets('OK state sends setDailyTank when Manual and unlocked',
        (tester) async {
      final provider = _SpyDeviceProvider(const DeviceState(
        ground: 64,
        groundStatus: TankStatus.ok,
        groundDistance: 8.2,
        dailyMode: ChannelMode.manual,
        dailySource: null,
        online: true,
        connectionStatus: ConnectionStatus.connected,
      ));

      await tester.pumpWidget(_wrapScreen(
        provider: provider,
        child: const TankDetailScreen(tankId: TankId.ground),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(StatusChip), findsNWidgets(2));
      expect(find.text('OK'), findsNWidgets(2));
      expect(find.text('Level normal'), findsOneWidget);

      await tester.ensureVisible(find.byType(PumpSwitch));
      await tester.tap(find.byType(PumpSwitch));
      await tester.pump();
      expect(provider.spyService.dailyTankCalls, [TankId.ground]);
    });
  });

  group('TankDetailScreen stale, offline & Change in Control', () {
    testWidgets('Stale state greys out values and shows Last updated banner',
        (tester) async {
      final seen = DateTime.now().subtract(const Duration(seconds: 7));
      final hh = seen.hour.toString().padLeft(2, '0');
      final mm = seen.minute.toString().padLeft(2, '0');
      final ss = seen.second.toString().padLeft(2, '0');
      final provider = _SpyDeviceProvider(DeviceState(
        ground: 55,
        groundStatus: TankStatus.ok,
        groundDistance: 10.0,
        dailyMode: ChannelMode.manual,
        online: true,
        connectionStatus: ConnectionStatus.stale,
        lastSeen: seen,
      ));

      await tester.pumpWidget(_wrapScreen(
        provider: provider,
        child: const TankDetailScreen(tankId: TankId.ground),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Last updated $hh:$mm:$ss'), findsOneWidget);
      final opacities = tester.widgetList<Opacity>(find.byType(Opacity));
      expect(opacities.any((o) => o.opacity == 0.50), isTrue);
    });

    testWidgets('Offline state locks pump with Device offline reason',
        (tester) async {
      final seen = DateTime(2026, 11, 25, 8, 5, 3);
      final provider = _SpyDeviceProvider(DeviceState(
        ground: 55,
        groundStatus: TankStatus.ok,
        groundDistance: 10.0,
        dailyMode: ChannelMode.manual,
        online: false,
        connectionStatus: ConnectionStatus.disconnected,
        lastSeen: seen,
      ));

      await tester.pumpWidget(_wrapScreen(
        provider: provider,
        child: const TankDetailScreen(tankId: TankId.ground),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Device offline'), findsOneWidget);
      expect(find.text('Device offline • Last updated 08:05:03'), findsOneWidget);

      await tester.ensureVisible(find.byType(PumpSwitch));
      await tester.tap(find.byType(PumpSwitch));
      await tester.pump();
      expect(provider.spyService.dailyTankCalls, isEmpty);
    });

    testWidgets('Change in Control invokes callback or opens ControlScreen',
        (tester) async {
      bool callbackCalled = false;
      final provider = _SpyDeviceProvider(const DeviceState(
        ground: 78,
        groundStatus: TankStatus.ok,
        online: true,
        connectionStatus: ConnectionStatus.connected,
      ));

      await tester.pumpWidget(_wrapScreen(
        provider: provider,
        child: TankDetailScreen(
          tankId: TankId.ground,
          onOpenControl: () => callbackCalled = true,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.ensureVisible(find.text('Change in Control'));
      await tester.tap(find.text('Change in Control'));
      await tester.pump();
      expect(callbackCalled, isTrue);

      await tester.pumpWidget(_wrapScreen(
        provider: provider,
        child: const TankDetailScreen(tankId: TankId.ground),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.ensureVisible(find.text('Change in Control'));
      await tester.tap(find.text('Change in Control'));
      await tester.pumpAndSettle();
      expect(find.byType(ControlScreen), findsOneWidget);
    });
  });

  group('TankDetailScreen overflow verification at text scale 1.0 and 1.3', () {
    final viewports = [
      const Size(360, 640),
      const Size(412, 915),
    ];
    final scales = [1.0, 1.3];

    for (final tank in TankId.values) {
      for (final size in viewports) {
        for (final scale in scales) {
          testWidgets(
              '${tank.displayName} Tank zero overflow at ${size.width}x${size.height} (scale $scale)',
              (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final provider = _SpyDeviceProvider(const DeviceState(
              ground: 78,
              rain: 100,
              recycle: 37,
              groundStatus: TankStatus.ok,
              rainStatus: TankStatus.full,
              recycleStatus: TankStatus.ok,
              groundDistance: 4.4,
              rainDistance: 2.0,
              recycleDistance: 12.6,
              dailyMode: ChannelMode.off,
              gardenMode: ChannelMode.off,
              estop: false,
              online: true,
              connectionStatus: ConnectionStatus.connected,
            ));

            await tester.pumpWidget(_wrapScreen(
              provider: provider,
              size: size,
              textScale: scale,
              child: TankDetailScreen(tankId: tank),
            ));
            await tester.pump(const Duration(milliseconds: 300));

            expect(find.text('${tank.displayName} Tank'), findsOneWidget);
            expect(find.text('Sensor Baseline & Tare'), findsOneWidget);
            expect(find.text('Zero Tank (Tare)'), findsOneWidget);
            expect(find.text('Priority Rule'), findsOneWidget);
            expect(find.text('Protection Limits'), findsOneWidget);
            expect(tester.takeException(), isNull);
          });
        }
      }
    }

    testWidgets('3-dot overflow menu reveals Zero and Calibrate actions', (tester) async {
      final provider = _SpyDeviceProvider(const DeviceState(
        ground: 50,
        groundStatus: TankStatus.ok,
        groundDistance: 12.0,
        online: true,
        connectionStatus: ConnectionStatus.connected,
      ));

      await tester.pumpWidget(_wrapScreen(
        provider: provider,
        child: const TankDetailScreen(tankId: TankId.ground),
      ));
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byIcon(Icons.more_horiz_rounded));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Zero this tank (Tare)'), findsOneWidget);
      expect(find.text('Calibrate tank...'), findsOneWidget);
    });
  });
}
