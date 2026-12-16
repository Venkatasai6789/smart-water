import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:smart_water/providers/device_provider.dart';
import 'package:smart_water/screens/calibration/calibration_screen.dart';
import 'package:smart_water/screens/control/control_command_bridge.dart';
import 'package:smart_water/screens/hardware/hardware_manager.dart';
import 'package:smart_water/screens/hardware/hardware_models.dart';
import 'package:smart_water/services/device_service.dart';
import 'package:smart_water/services/esp32_device_service.dart';

class _MockDeviceServiceSpy extends Fake implements DeviceService {
  DeviceState stateValue = const DeviceState();
  ConnectionStatus connectionValue = ConnectionStatus.connected;

  CalResult tareResponse = const CalResult(ok: true, res: [
    CalTankResult(tank: 0, emptyCm: 18.5, fullCm: 3.5, spreadCm: 0.15, samples: 21, levelNow: 0.0),
  ]);

  Set<TankId>? lastTaredTanks;

  @override
  DeviceState get currentState => stateValue;

  @override
  ConnectionStatus get currentConnection => connectionValue;

  @override
  Stream<DeviceState> get state => Stream.value(stateValue);

  @override
  Stream<ConnectionStatus> get connection => Stream.value(connectionValue);

  @override
  Stream<DeviceEvent> get events => const Stream.empty();

  @override
  Future<CalResult> tare(Set<TankId> tanks) async {
    lastTaredTanks = tanks;
    return tareResponse;
  }

  @override
  Future<CalResult> captureFull(Set<TankId> tanks) async {
    return const CalResult(ok: true);
  }

  @override
  Future<CalResult> setHeight(TankId tank, double heightCm) async {
    return const CalResult(ok: true);
  }

  @override
  Future<CalResult> setCalibration(TankId tank, double emptyCm, double fullCm) async {
    return const CalResult(ok: true);
  }

  @override
  Future<CalResult> resetCalibration(Set<TankId> tanks) async {
    return const CalResult(ok: true);
  }

  @override
  Future<CalResult> captureSoil(bool isDry) async {
    return const CalResult(ok: true);
  }

  @override
  Future<Calibration> fetchCalibration() async => const Calibration();

  @override
  void dispose() {}
}

Widget _buildTestWidget({required DeviceProvider provider, TankId? initialTank}) {
  return ChangeNotifierProvider<DeviceProvider>.value(
    value: provider,
    child: MaterialApp(
      home: CalibrationScreen(initialTank: initialTank),
    ),
  );
}

void main() {
  group('CalibrationScreen UI & Interaction Tests', () {
    testWidgets('renders all tank chips, live telemetry cards, and zero button', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final spy = _MockDeviceServiceSpy();
      spy.stateValue = const DeviceState(
        seq: 1,
        boot: 1,
        groundDistance: 18.5,
        rainDistance: 22.0,
        recycleDistance: null,
        groundStatus: TankStatus.ok,
        rainStatus: TankStatus.uncal,
        recycleStatus: TankStatus.fault,
        cal: Calibration(
          emptyCm: [18.5, 0.0, 0.0],
          fullCm: [3.5, 0.0, 0.0],
          heightCm: [15.0, 0.0, 0.0],
          ok: [true, false, false],
          spreadCm: [0.12, 0.0, 0.0],
          resPct: [2.0, 0.0, 0.0],
        ),
      );

      final provider = DeviceProvider(service: spy);

      await tester.pumpWidget(_buildTestWidget(provider: provider));
      await tester.pumpAndSettle();

      expect(find.text('Sensor Calibration'), findsOneWidget);
      expect(find.text('All Tanks'), findsOneWidget);
      expect(find.text('Ground Tank'), findsOneWidget);
      expect(find.text('Rain Tank'), findsOneWidget);
      expect(find.text('Recycle Tank'), findsOneWidget);
      expect(find.text('Zero All Tanks (Tare)'), findsOneWidget);
    });

    testWidgets('multi-selection chips toggle properly and update selection', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final spy = _MockDeviceServiceSpy();
      final provider = DeviceProvider(service: spy);

      await tester.pumpWidget(_buildTestWidget(provider: provider));
      await tester.pumpAndSettle();

      // Tap Rain tank to toggle it off
      await tester.tap(find.text('Rain'));
      await tester.pumpAndSettle();

      expect(find.text('Zero Selected (2) Tank(s)'), findsOneWidget);

      // Tap All Tanks to toggle all on
      await tester.tap(find.text('All Tanks'));
      await tester.pumpAndSettle();

      expect(find.text('Zero All Tanks (Tare)'), findsOneWidget);
    });

    testWidgets('tare confirmation dialog opens and executes tare on confirm', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final spy = _MockDeviceServiceSpy();
      final provider = DeviceProvider(service: spy);

      await tester.pumpWidget(_buildTestWidget(
        provider: provider,
        initialTank: TankId.ground,
      ));
      await tester.pumpAndSettle();

      // Tap Zero Selected (1) Tank(s)
      final zeroBtn = find.text('Zero Selected (1) Tank(s)');
      await tester.ensureVisible(zeroBtn);
      await tester.tap(zeroBtn);
      await tester.pumpAndSettle();

      // Confirmation dialog should be visible
      expect(find.text('Confirm Tank Tare (Ground)'), findsOneWidget);
      expect(find.text('Zero Selected Tanks'), findsOneWidget);

      // Confirm
      await tester.tap(find.text('Zero Selected Tanks'));
      await tester.pumpAndSettle();

      expect(spy.lastTaredTanks, contains(TankId.ground));
      expect(find.text('Calibration Result'), findsOneWidget);
    });

    testWidgets('error mapping shows clear explanation for UNSTABLE error', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final spy = _MockDeviceServiceSpy();
      spy.tareResponse = const CalResult(ok: false, err: 'UNSTABLE');
      final provider = DeviceProvider(service: spy);

      await tester.pumpWidget(_buildTestWidget(
        provider: provider,
        initialTank: TankId.ground,
      ));
      await tester.pumpAndSettle();

      final zeroBtn = find.text('Zero Selected (1) Tank(s)');
      await tester.ensureVisible(zeroBtn);
      await tester.tap(zeroBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Zero Selected Tanks'));
      await tester.pumpAndSettle();

      expect(find.text('Water surface is moving. Wait a few seconds and retry.'), findsOneWidget);
    });

    testWidgets('ruler verification calculates green verdict for <= 0.5 cm difference', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final spy = _MockDeviceServiceSpy();
      spy.stateValue = const DeviceState(
        lv: [50.0, null, null],
        cal: Calibration(
          heightCm: [20.0, 0.0, 0.0],
          ok: [true, false, false],
        ),
      );
      final provider = DeviceProvider(service: spy);

      await tester.pumpWidget(_buildTestWidget(provider: provider));
      await tester.pumpAndSettle();

      // Expected height is 50% * 20.0 = 10.0 cm. Enter ruler = 10.2 cm (diff = 0.2 cm <= 0.5 cm)
      final rulerInput = find.widgetWithText(TextField, 'Ruler (cm)');
      await tester.ensureVisible(rulerInput);
      await tester.enterText(rulerInput, '10.2');
      await tester.pumpAndSettle();

      final verifyBtn = find.text('Verify Against Ruler');
      await tester.ensureVisible(verifyBtn);
      await tester.tap(verifyBtn);
      await tester.pumpAndSettle();

      expect(
        find.text('Verdict: Accurate (±0.2 cm - Green) (1.0% error)'),
        findsOneWidget,
      );
      expect(find.text('Recent Verification Log'), findsOneWidget);
    });

    testWidgets('ruler verification calculates amber and red verdicts accurately', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final spy = _MockDeviceServiceSpy();
      spy.stateValue = const DeviceState(
        lv: [50.0, null, null],
        cal: Calibration(
          heightCm: [20.0, 0.0, 0.0],
          ok: [true, false, false],
        ),
      );
      final provider = DeviceProvider(service: spy);

      await tester.pumpWidget(_buildTestWidget(provider: provider));
      await tester.pumpAndSettle();

      // 0.8 cm difference -> Amber
      final rulerInput = find.widgetWithText(TextField, 'Ruler (cm)');
      await tester.ensureVisible(rulerInput);
      await tester.enterText(rulerInput, '10.8');
      await tester.pumpAndSettle();

      final verifyBtn = find.text('Verify Against Ruler');
      await tester.ensureVisible(verifyBtn);
      await tester.tap(verifyBtn);
      await tester.pumpAndSettle();

      expect(
        find.text('Verdict: Acceptable (±0.8 cm - Amber) (4.0% error)'),
        findsOneWidget,
      );

      // 2.5 cm difference -> Red
      await tester.enterText(rulerInput, '12.5');
      await tester.pumpAndSettle();
      await tester.tap(verifyBtn);
      await tester.pumpAndSettle();

      expect(
        find.text('Verdict: Inaccurate (> 1.0 cm - Red) (12.5% error)'),
        findsOneWidget,
      );
    });

    testWidgets('shows warning banner with Turn Off button when pumps are running', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final spy = _MockDeviceServiceSpy();
      spy.stateValue = const DeviceState(
        dailyMode: ChannelMode.auto,
        dailySource: TankId.ground,
      );
      final provider = DeviceProvider(service: spy);

      await tester.pumpWidget(_buildTestWidget(provider: provider));
      await tester.pumpAndSettle();

      expect(
        find.text('Pumps are active. Water surface must be calm before taring.'),
        findsOneWidget,
      );
      expect(find.text('Turn Off'), findsOneWidget);
    });

    testWidgets('disabled state when device is offline', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final spy = _MockDeviceServiceSpy();
      spy.connectionValue = ConnectionStatus.disconnected;
      final provider = DeviceProvider(service: spy);

      await tester.pumpWidget(_buildTestWidget(provider: provider));
      await tester.pumpAndSettle();

      expect(find.text('Device offline. Calibration controls disabled.'), findsOneWidget);
    });
  });

  group('HTTP POST Content-Length wire contract (no chunked BAD_JSON)', () {
    test('HardwareManager, Esp32DeviceService, and ControlTransport set Content-Length on POST', () async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);

      final captured = <Map<String, dynamic>>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async => server.close(force: true));

      final sub = server.listen((req) async {
        final te = req.headers.value(HttpHeaders.transferEncodingHeader);
        final cl = req.headers.contentLength;
        final rawBody = await utf8.decoder.bind(req).join();
        captured.add({
          'path': req.uri.path,
          'transferEncoding': te,
          'contentLength': cl,
          'body': rawBody.isEmpty ? null : jsonDecode(rawBody),
        });
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write('{"ok":true,"id":1}');
        await req.response.close();
      });
      addTearDown(sub.cancel);

      final host = '127.0.0.1:${server.port}';
      final manager = HardwareManager.forTesting(
        deviceIp: host,
        initialState: const HardwareStateData(
          online: true,
          connectionState: 'connected',
          dm: 0,
          gm: 0,
        ),
      );
      addTearDown(manager.dispose);

      expect(await manager.setTankLimits(tank: 0, empty: 12.6, full: 4.6), isNull);
      expect(await manager.captureTank(tank: 1, point: 'empty'), isNull);
      expect(await manager.captureSoil(point: 'soilDry'), isNull);

      final service = Esp32DeviceService(host: host, autoStart: false);
      addTearDown(service.dispose);
      final tareRes = await service.tare({TankId.ground});
      expect(tareRes.ok, isTrue);

      final ctrl = HttpContractControlTransport(baseUri: Uri.parse('http://$host'));
      final ack = await ctrl.setDailyMode(0);
      expect(ack.ok, isTrue);

      final postEntries = captured.where((e) => e['path'] == '/api/cal' || e['path'] == '/api/cmd').toList();
      expect(postEntries.length, 5);
      for (final entry in postEntries) {
        expect(entry['transferEncoding'], isNull, reason: 'ESPAsyncWebServer rejects chunked POSTs on ${entry['path']}');
        expect(entry['contentLength'], greaterThan(0), reason: 'Content-Length must be > 0 for ${entry['path']}');
        expect(entry['body'], isA<Map>());
      }
      expect(postEntries[0]['body'], {'op': 'set', 'tank': 0, 'emptyCm': 12.6, 'fullCm': 4.6});
      expect(postEntries[1]['body'], {'op': 'tare', 'mask': 2});
      expect(postEntries[2]['body'], {'op': 'soilDry'});
      expect(postEntries[3]['body'], {'op': 'tare', 'mask': 1});
    });
  });
}
