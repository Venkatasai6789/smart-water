import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_water/models/device_state.dart';
import 'package:smart_water/models/event.dart';
import 'package:smart_water/providers/device_provider.dart';
import 'package:smart_water/services/connection_manager.dart';
import 'package:smart_water/services/esp32_device_service.dart';
import '../tools/fake_esp32_server.dart';

class _FakeWsTransport implements Esp32WsTransport {
  final StreamController<dynamic> _incoming = StreamController<dynamic>.broadcast();
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];
  bool closed = false;

  @override
  Stream<dynamic> get messages => _incoming.stream;

  @override
  void send(String payload) {
    final decoded = jsonDecode(payload);
    if (decoded is Map<String, dynamic>) {
      sent.add(decoded);
    }
  }

  void pushJson(Map<String, dynamic> data) {
    if (!_incoming.isClosed) {
      _incoming.add(jsonEncode(data));
    }
  }

  @override
  Future<void> close() async {
    closed = true;
    await _incoming.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Defensive JSON parsing (Contract 2.4 / 2.6 / 2.7)', () {
    test('parses complete Contract 2.4 state payload accurately', () {
      final json = <String, dynamic>{
        't': 'state',
        'seq': 1042,
        'g': 78,
        'r': 100,
        'c': 37,
        'gs': 'OK',
        'rs': 'FULL',
        'cs': 'OK',
        'gd': 4.4,
        'rd': 2.0,
        'cd': 12.6,
        'full': [false, true, false],
        'soil': 52,
        'soilRaw': 2410,
        'soilSt': 'OK',
        'dm': 1,
        'gm': 2,
        'dt': 0,
        'ds': 1,
        'gp': true,
        'estop': false,
        'alert': 'DAILY SUPPLY ACTIVE',
        'alertCode': 'DAILY_ACTIVE',
        'dRun': 124,
        'gRun': 15,
        'use': {'g': 780, 'r': 240, 'c': 1080},
        'up': 8040,
        'clients': 2,
        'timeSynced': true,
        'lastEvt': 17,
        'cfg': {
          'low': 10,
          'rec': 20,
          'full': 90,
          'fullClear': 85,
          'maxRun': 600,
          'soilDry': 35,
          'soilWet': 55,
          'emptyCm': [20, 21, 22],
          'fullCm': [2, 2.5, 3],
          'calibrated': [true, true, false],
          'soilCalibrated': true,
        },
        'fw': '2.0.0',
        'id': 'ESP32_SWM_01',
      };

      final s = DeviceState.fromJson(json);

      expect(s.seq, 1042);
      expect(s.ground, 78);
      expect(s.rain, 100);
      expect(s.recycle, 37);
      expect(s.groundStatus, TankStatus.ok);
      expect(s.rainStatus, TankStatus.full);
      expect(s.recycleStatus, TankStatus.fault);
      expect(s.groundDistance, closeTo(4.4, 0.001));
      expect(s.rainDistance, closeTo(2.0, 0.001));
      expect(s.recycleDistance, closeTo(12.6, 0.001));
      expect(s.full, [false, true, false]);
      expect(s.soil, 52);
      expect(s.soilRaw, 2410);
      expect(s.soilStatus, 'OK');
      expect(s.dailyMode, ChannelMode.auto);
      expect(s.gardenMode, ChannelMode.manual);
      expect(s.dailyManualTank, isNull);
      expect(s.dailySource, TankId.ground);
      expect(s.gardenPumpOn, true);
      expect(s.estop, false);
      expect(s.alert, 'DAILY SUPPLY ACTIVE');
      expect(s.alertCode, 'DAILY_ACTIVE');
      expect(s.dailyRunSec, 124);
      expect(s.gardenRunSec, 15);
      expect(s.use, [780, 240, 1080]);
      expect(s.uptimeSec, 8040);
      expect(s.clients, 2);
      expect(s.timeSynced, true);
      expect(s.lastEvt, 17);
      expect(s.cfg.emptyCm, [20.0, 21.0, 22.0]);
      expect(s.cfg.fullCm, [2.0, 2.5, 3.0]);
      expect(s.cfg.calibrated, [true, true, false]);
      expect(s.cfg.soilCalibrated, true);
      expect(s.fw, '2.0.0');
      expect(s.id, 'ESP32_SWM_01');
      expect(s.online, true);
    });

    test('maps -1 sensor readings to null level/distance with FAULT status', () {
      final s = DeviceState.fromJson(<String, dynamic>{
        'g': -1,
        'r': -1,
        'c': -1,
        'gd': -1,
        'rd': -1,
        'cd': -1,
        'gs': 'OK',
        'soil': -1,
        'soilRaw': -1,
        'soilSt': 'OK',
      });

      expect(s.ground, isNull);
      expect(s.rain, isNull);
      expect(s.recycle, isNull);
      expect(s.groundDistance, isNull);
      expect(s.rainDistance, isNull);
      expect(s.recycleDistance, isNull);
      expect(s.groundStatus, TankStatus.fault);
      expect(s.rainStatus, TankStatus.fault);
      expect(s.recycleStatus, TankStatus.fault);
      expect(s.soil, isNull);
      expect(s.soilRaw, isNull);
      expect(s.soilStatus, 'FAULT');
      expect(s.soilStatusEnum, SoilStatus.fault);
    });

    test('handles null, missing, and malformed JSON fields with safe defaults', () {
      final s = DeviceState.fromJson(<String, dynamic>{
        'seq': 'bad',
        'g': null,
        'r': 'not_a_num',
        'full': 'invalid',
        'use': null,
        'cfg': 'wrong_type',
        'dm': 99,
        'gm': null,
        'dt': 'bad',
        'ds': null,
        'gp': 'yes',
        'estop': null,
        'timeSynced': 'nope',
      });

      expect(s.seq, 0);
      expect(s.ground, isNull);
      expect(s.rain, isNull);
      expect(s.groundStatus, TankStatus.fault);
      expect(s.full, [false, false, false]);
      expect(s.use, [0, 0, 0]);
      expect(s.dailyMode, ChannelMode.off);
      expect(s.gardenMode, ChannelMode.off);
      expect(s.dailyManualTank, isNull);
      expect(s.dailySource, isNull);
      expect(s.gardenPumpOn, false);
      expect(s.estop, false);
      expect(s.timeSynced, false);
      expect(s.cfg.low, 10);
      expect(s.cfg.emptyCm, [20.0, 20.0, 20.0]);
    });

    test('parses Event, Usage, and Info defensively', () {
      final evt = parseDeviceEvent(<String, dynamic>{
        'id': 18,
        'ts': 1764000000,
        'code': 'TANK_FULL',
        'tank': 1,
        'v': 91,
      });
      expect(evt.id, 18);
      expect(evt.code, 'TANK_FULL');
      expect(evt.tank, 1);
      expect(evt.tankId, TankId.rain);
      expect(evt.v, 91);

      final emptyEvt = parseDeviceEvent(<String, dynamic>{});
      expect(emptyEvt.id, 0);
      expect(emptyEvt.code, 'UNKNOWN');

      final usage = Usage.fromJson(<String, dynamic>{
        'today': {'g': 100, 'r': 'bad', 'c': 300},
        'timeSynced': true,
      });
      expect(usage.groundSec, 100);
      expect(usage.rainSec, 0);
      expect(usage.recycleSec, 300);
      expect(usage.timeSynced, true);

      final info = Info.fromJson(<String, dynamic>{
        'id': 'ESP32_1',
        'fw': '2.0.1',
      });
      expect(info.id, 'ESP32_1');
      expect(info.fw, '2.0.1');
      expect(info.ip, Esp32DeviceService.defaultIp);
    });
  });

  group('isPumpOn & Contract 2.9 lockReason matrix', () {
    test('estop has highest priority across all tanks and stops pumps', () {
      const s = DeviceState(
        online: false,
        estop: true,
        dailyMode: ChannelMode.off,
        gardenMode: ChannelMode.off,
        dailySource: TankId.ground,
        gardenPumpOn: true,
      );

      for (final tank in TankId.values) {
        expect(s.isTankLocked(tank), true);
        expect(s.lockReason(tank), 'Emergency stop');
        expect(s.isPumpOn(tank), false);
      }
    });

    test('offline beats channel/sensor lock reasons when estop is false', () {
      const s = DeviceState(
        online: false,
        connectionStatus: ConnectionStatus.disconnected,
        estop: false,
        dailyMode: ChannelMode.off,
        gardenMode: ChannelMode.off,
        groundStatus: TankStatus.fault,
        recycleStatus: TankStatus.low,
        dailySource: TankId.rain,
        gardenPumpOn: true,
      );

      for (final tank in TankId.values) {
        expect(s.isTankLocked(tank), true);
        expect(s.lockReason(tank), 'Device offline');
        expect(s.isPumpOn(tank), false);
      }
    });

    test('Ground and Rain follow Daily mode -> fault -> low -> unlocked', () {
      // Daily OFF beats fault/low
      const offState = DeviceState(
        online: true,
        dailyMode: ChannelMode.off,
        groundStatus: TankStatus.fault,
        rainStatus: TankStatus.low,
      );
      expect(offState.lockReason(TankId.ground), 'Set Daily to Manual first');
      expect(offState.lockReason(TankId.rain), 'Set Daily to Manual first');

      // Daily AUTO beats fault/low
      const autoState = DeviceState(
        online: true,
        dailyMode: ChannelMode.auto,
        dailySource: TankId.ground,
        groundStatus: TankStatus.ok,
        rainStatus: TankStatus.low,
      );
      expect(autoState.lockReason(TankId.ground), 'Auto is ON');
      expect(autoState.lockReason(TankId.rain), 'Auto is ON');
      expect(autoState.isPumpOn(TankId.ground), true);
      expect(autoState.isPumpOn(TankId.rain), false);

      // Daily MANUAL checks fault then low
      const manualFaultLow = DeviceState(
        online: true,
        dailyMode: ChannelMode.manual,
        groundStatus: TankStatus.fault,
        rainStatus: TankStatus.low,
      );
      expect(manualFaultLow.lockReason(TankId.ground), 'Tank sensor fault');
      expect(manualFaultLow.lockReason(TankId.rain), 'Tank low');

      // Daily MANUAL unlocked when OK/FULL
      const manualOk = DeviceState(
        online: true,
        dailyMode: ChannelMode.manual,
        dailySource: TankId.rain,
        groundStatus: TankStatus.ok,
        rainStatus: TankStatus.full,
      );
      expect(manualOk.isTankLocked(TankId.ground), false);
      expect(manualOk.lockReason(TankId.ground), isNull);
      expect(manualOk.isTankLocked(TankId.rain), false);
      expect(manualOk.lockReason(TankId.rain), isNull);
      expect(manualOk.isPumpOn(TankId.rain), true);
      expect(manualOk.isPumpOn(TankId.ground), false);
    });

    test('Recycle follows Garden mode -> fault -> low -> unlocked', () {
      const offState = DeviceState(
        online: true,
        gardenMode: ChannelMode.off,
        recycleStatus: TankStatus.low,
      );
      expect(offState.lockReason(TankId.recycle), 'Set Garden to Manual first');

      const autoState = DeviceState(
        online: true,
        gardenMode: ChannelMode.auto,
        gardenPumpOn: true,
        recycleStatus: TankStatus.ok,
      );
      expect(autoState.lockReason(TankId.recycle), 'Auto is ON');
      expect(autoState.isPumpOn(TankId.recycle), true);

      const faultState = DeviceState(
        online: true,
        gardenMode: ChannelMode.manual,
        recycleStatus: TankStatus.fault,
      );
      expect(faultState.lockReason(TankId.recycle), 'Tank sensor fault');

      const lowState = DeviceState(
        online: true,
        gardenMode: ChannelMode.manual,
        recycleStatus: TankStatus.low,
      );
      expect(lowState.lockReason(TankId.recycle), 'Tank low');

      const okState = DeviceState(
        online: true,
        gardenMode: ChannelMode.manual,
        gardenPumpOn: true,
        recycleStatus: TankStatus.ok,
      );
      expect(okState.isTankLocked(TankId.recycle), false);
      expect(okState.lockReason(TankId.recycle), isNull);
      expect(okState.isPumpOn(TankId.recycle), true);
    });
  });

  group('ConnectionManager timing & Wi-Fi force usage (Contract 2.8)', () {
    test('stale at 5 s, disconnected at 15 s, and forceWifiUsage toggles', () {
      fakeAsync((async) {
        final wifiEvents = <bool>[];
        var syncCalls = 0;
        var watchdogDisconnects = 0;
        var now = DateTime(2026, 1, 1, 12, 0, 0);

        final cm = ConnectionManager(
          connectWebSocket: () async => true,
          pollHttpState: () async => false,
          onConnectedSync: () async {
            syncCalls++;
          },
          sendHeartbeat: () async {},
          onWatchdogDisconnect: () {
            watchdogDisconnects++;
          },
          forceWifiUsage: (enable) async {
            wifiEvents.add(enable);
          },
          clock: () => now,
        );

        final statuses = <ConnectionStatus>[];
        final sub = cm.stream.listen(statuses.add);

        cm.start();
        async.flushMicrotasks();
        expect(cm.status, ConnectionStatus.connected);
        expect(syncCalls, 1);
        expect(wifiEvents, [true]);

        // Advance 4 s -> still connected
        for (var i = 0; i < 4; i++) {
          now = now.add(const Duration(seconds: 1));
          async.elapse(const Duration(seconds: 1));
        }
        expect(cm.status, ConnectionStatus.connected);

        // Advance to 5 s -> stale
        now = now.add(const Duration(seconds: 1));
        async.elapse(const Duration(seconds: 1));
        expect(cm.status, ConnectionStatus.stale);

        // Receiving a state message returns immediately to connected
        cm.recordStateReceived();
        expect(cm.status, ConnectionStatus.connected);

        // Now go quiet for 15 s -> stale at 5 s, disconnected at 15 s
        for (var i = 0; i < 5; i++) {
          now = now.add(const Duration(seconds: 1));
          async.elapse(const Duration(seconds: 1));
        }
        expect(cm.status, ConnectionStatus.stale);

        for (var i = 0; i < 10; i++) {
          now = now.add(const Duration(seconds: 1));
          async.elapse(const Duration(seconds: 1));
        }
        expect(cm.status, ConnectionStatus.disconnected);
        expect(watchdogDisconnects, 1);
        expect(wifiEvents, [true, false]);

        sub.cancel();
        cm.dispose();
      });
    });

    test('uses 2, 4, 8, 10 s reconnect backoff when both WS and HTTP fail', () {
      fakeAsync((async) {
        var wsAttempts = 0;
        var httpAttempts = 0;
        final now = DateTime(2026, 1, 1, 12, 0, 0);

        final cm = ConnectionManager(
          connectWebSocket: () async {
            wsAttempts++;
            return false;
          },
          pollHttpState: () async {
            httpAttempts++;
            return false;
          },
          onConnectedSync: () async {},
          sendHeartbeat: () async {},
          forceWifiUsage: (_) async {},
          clock: () => now,
        );

        cm.start();
        async.flushMicrotasks();
        expect(wsAttempts, 1);
        expect(httpAttempts, 1);
        expect(cm.status, ConnectionStatus.disconnected);

        // 1st backoff: 2 s
        async.elapse(const Duration(seconds: 1));
        expect(wsAttempts, 1);
        async.elapse(const Duration(seconds: 1));
        expect(wsAttempts, 2);

        // 2nd backoff: 4 s
        async.elapse(const Duration(seconds: 3));
        expect(wsAttempts, 2);
        async.elapse(const Duration(seconds: 1));
        expect(wsAttempts, 3);

        // 3rd backoff: 8 s
        async.elapse(const Duration(seconds: 7));
        expect(wsAttempts, 3);
        async.elapse(const Duration(seconds: 1));
        expect(wsAttempts, 4);

        // 4th backoff: capped at 10 s
        async.elapse(const Duration(seconds: 9));
        expect(wsAttempts, 4);
        async.elapse(const Duration(seconds: 1));
        expect(wsAttempts, 5);

        cm.dispose();
      });
    });
  });

  group('Esp32DeviceService & DeviceProvider ack timeout / revert / sync', () {
    test('3 s ack timeout returns TIMEOUT, reverts pending UI, does not mutate state', () {
      fakeAsync((async) {
        final ws = _FakeWsTransport();
        final mockHttp = MockClient((req) async {
          if (req.url.path == '/api/info') {
            return http.Response(
              jsonEncode({'id': 'ESP32_SWM_01', 'fw': '2.0.0', 'ip': '192.168.4.1'}),
              200,
            );
          }
          if (req.url.path == '/api/usage') {
            return http.Response(
              jsonEncode({'today': {'g': 10, 'r': 20, 'c': 30}, 'timeSynced': true}),
              200,
            );
          }
          if (req.url.path == '/api/events') {
            return http.Response(jsonEncode({'events': []}), 200);
          }
          if (req.url.path == '/api/time') {
            return http.Response(jsonEncode({'ok': true}), 200);
          }
          return http.Response('{}', 404);
        });

        final service = Esp32DeviceService(
          host: '192.168.4.1',
          httpClient: mockHttp,
          wsConnector: (_) async => ws,
          forceWifiUsage: (_) async {},
        );
        final provider = DeviceProvider(service: service);

        async.flushMicrotasks();

        // Push initial state (`dm: 1` auto)
        ws.pushJson(<String, dynamic>{
          't': 'state',
          'seq': 1,
          'g': 75,
          'r': 60,
          'c': 40,
          'gs': 'OK',
          'rs': 'OK',
          'cs': 'OK',
          'dm': 1,
          'gm': 0,
          'dt': 0,
          'ds': 1,
          'gp': false,
          'estop': false,
        });
        async.flushMicrotasks();

        expect(provider.isLoaded, true);
        expect(provider.state.dailyMode, ChannelMode.auto);

        // Send command; server never acks
        bool? commandResult;
        final future = provider.setDailyMode(ChannelMode.manual).then((ok) {
          commandResult = ok;
        });

        async.flushMicrotasks();
        // While waiting for ack, state MUST NOT be mutated optimistically
        expect(provider.isSendingDailyMode, true);
        expect(provider.state.dailyMode, ChannelMode.auto);

        // Before 3 s, still waiting
        async.elapse(const Duration(seconds: 2));
        expect(commandResult, isNull);

        // At 3 s, command times out -> returns false, reverts pending flag, sets snackbar
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(commandResult, false);
        expect(provider.isSendingDailyMode, false);
        expect(provider.lastErrorCode, 'TIMEOUT');
        expect(provider.state.dailyMode, ChannelMode.auto);
        expect(provider.consumeSnackbarMessage(), contains('3 s'));

        // Verify heartbeat is sent after 5 s
        async.elapse(const Duration(seconds: 5));
        expect(ws.sent.any((m) => m['cmd'] == 'hb'), true);

        unawaited(future);
        provider.dispose();
      });
    });

    test('connect sync calls postTime, fetchInfo, fetchUsage, fetchEvents(lastSeenId) and supports HTTP fallback', () async {
      final calledPaths = <String>[];
      final mockHttp = MockClient((req) async {
        calledPaths.add('${req.method} ${req.url.path}${req.url.hasQuery ? '?${req.url.query}' : ''}');
        if (req.url.path == '/api/state') {
          return http.Response(
            jsonEncode({
              't': 'state',
              'seq': 7,
              'g': 80,
              'r': 55,
              'c': 35,
              'gs': 'OK',
              'rs': 'OK',
              'cs': 'OK',
              'dm': 2,
              'gm': 0,
              'dt': 1,
              'ds': 1,
              'gp': false,
              'estop': false,
            }),
            200,
          );
        }
        if (req.url.path == '/api/time') {
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        if (req.url.path == '/api/info') {
          return http.Response(
            jsonEncode({'id': 'ESP32_FALLBACK', 'fw': '2.0.0', 'ssid': 'SmartWater_ESP32', 'ip': '192.168.4.1'}),
            200,
          );
        }
        if (req.url.path == '/api/usage') {
          return http.Response(
            jsonEncode({'today': {'g': 11, 'r': 22, 'c': 33}, 'timeSynced': true}),
            200,
          );
        }
        if (req.url.path == '/api/events') {
          return http.Response(
            jsonEncode({
              'events': [
                {'id': 5, 'ts': 1764000000, 'code': 'TANK_FULL', 'tank': 0, 'v': 92},
              ]
            }),
            200,
          );
        }
        if (req.url.path == '/api/cmd') {
          return http.Response(
            jsonEncode({'t': 'ack', 'id': 1, 'ok': true, 'err': ''}),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      SharedPreferences.setMockInitialValues(<String, Object>{
        Esp32DeviceService.prefsLastSeenEventIdKey: 4,
      });

      final service = Esp32DeviceService(
        host: '192.168.4.1',
        httpClient: mockHttp,
        wsConnector: (_) async => throw Exception('WS unavailable'),
        forceWifiUsage: (_) async {},
        httpPollInterval: const Duration(milliseconds: 50),
      );

      final receivedEvents = <DeviceEvent>[];
      final sub = service.events.listen(receivedEvents.add);

      // Wait briefly for init + HTTP fallback poll + connect sync
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(service.currentConnection, ConnectionStatus.connected);
      expect(service.currentState.ground, 80);
      expect(service.latestInfo?.id, 'ESP32_FALLBACK');
      expect(service.latestUsage?.recycleSec, 33);
      expect(receivedEvents.length, 1);
      expect(receivedEvents.first.id, 5);
      expect(service.lastSeenEventId, 5);
      expect(calledPaths, contains('POST /api/time'));
      expect(calledPaths, contains('GET /api/info'));
      expect(calledPaths, contains('GET /api/usage'));
      expect(calledPaths, contains('GET /api/events?since=4'));

      final cmdRes = await service.setDailyMode(ChannelMode.off);
      expect(cmdRes.ok, true);
      expect(calledPaths, contains('POST /api/cmd'));

      await sub.cancel();
      service.dispose();
    });
  });

  group('End-to-end against FakeEsp32Server', () {
    test('live WS state, Logic v2 commands, TANK_FULL via /admin/set?g=95, usage/time/cal, dropAck', () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = prevOverrides);

      final server = FakeEsp32Server();
      await server.start(port: 0);
      addTearDown(server.stop);

      final host = '127.0.0.1:${server.port}';
      final service = Esp32DeviceService(
        host: host,
        forceWifiUsage: (_) async {},
        ackTimeout: const Duration(milliseconds: 250),
      );
      final provider = DeviceProvider(service: service);
      addTearDown(provider.dispose);

      // Wait for initial WS state push + on-connect metadata sync
      for (var i = 0; i < 40 && !provider.isLoaded; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(provider.isLoaded, true);
      expect(provider.isConnected, true);
      expect(provider.state.ground, 78);

      // Wait for onConnectedSync to finish postTime / fetchInfo / fetchUsage
      for (var i = 0; i < 40 && !server.timeSynced; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(server.timeSynced, true);
      for (var i = 0; i < 40 && (provider.deviceInfo == null || provider.usage == null); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(provider.deviceInfo?.id, 'ESP32_SWM_01');
      expect(provider.usage?.groundSec, greaterThanOrEqualTo(780));

      // Daily Manual + select Rain + reject Recycle
      expect(await provider.setDailyMode(ChannelMode.manual), true);
      expect(await provider.setDailyTank(TankId.rain), true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(provider.state.dailyMode, ChannelMode.manual);
      expect(provider.state.dailyManualTank, TankId.rain);
      expect(provider.state.dailySource, TankId.rain);

      expect(await provider.setDailyTank(TankId.recycle), false);
      expect(provider.lastErrorCode, 'RECYCLE_GARDEN_ONLY');

      // Garden Manual + Pump ON
      expect(await provider.setGardenMode(ChannelMode.manual), true);
      expect(await provider.setGardenPump(true), true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(provider.state.gardenPumpOn, true);

      // Calibration rejected while channels are active (BUSY_CAL)
      final busyCal = await service.calibrate(tank: 0, empty: 20.0, full: 2.0);
      expect(busyCal.ok, false);
      expect(busyCal.errorCode, 'BUSY_CAL');

      // Turn both channels OFF -> calibration succeeds
      expect(await provider.setDailyMode(ChannelMode.off), true);
      expect(await provider.setGardenMode(ChannelMode.off), true);
      for (var i = 0; i < 20 && (provider.state.dailyMode != ChannelMode.off || provider.state.gardenMode != ChannelMode.off); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      expect(provider.state.dailyMode, ChannelMode.off);
      expect(provider.state.gardenMode, ChannelMode.off);
      final okCal = await service.calibrate(tank: 0, empty: 22.0, full: 3.0);
      expect(okCal.ok, true);

      // Listen for TANK_FULL event triggered by /admin/set?g=95
      final events = <DeviceEvent>[];
      final evtSub = provider.events.listen(events.add);

      final adminClient = http.Client();
      addTearDown(adminClient.close);
      final resp = await adminClient.get(
        Uri.parse('http://$host/admin/set?g=95'),
      );
      expect(resp.statusCode, 200);

      for (var i = 0; i < 20 && provider.state.ground != 95; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      expect(provider.state.ground, 95);
      expect(provider.state.full[0], true);
      expect(events.any((e) => e.code == 'TANK_FULL' && e.tank == 0), true);

      // Simulate dropped ack -> command times out and state does not mutate
      await adminClient.get(Uri.parse('http://$host/admin/set?dropAck=1'));
      expect(await provider.setDailyMode(ChannelMode.auto), false);
      expect(provider.lastErrorCode, 'TIMEOUT');
      expect(provider.state.dailyMode, ChannelMode.off);

      await evtSub.cancel();
    });
  });
}
