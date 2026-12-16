import 'dart:convert';
import 'dart:io';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_water/models/device_state.dart';
import 'package:smart_water/providers/device_provider.dart';
import 'package:smart_water/screens/notification_diagnostics_screen.dart';
import 'package:smart_water/services/background_service.dart';
import 'package:smart_water/services/esp32_device_service.dart';
import 'package:smart_water/services/notification_service.dart';
import 'package:smart_water/state/event_store.dart';
import '../tools/fake_esp32_server.dart';

class _PostedNotification {
  final int id;
  final String title;
  final String body;
  final String channelId;
  final Importance importance;
  final Priority priority;
  final NotificationVisibility visibility;
  final String? payload;

  const _PostedNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.channelId,
    required this.importance,
    required this.priority,
    required this.visibility,
    this.payload,
  });
}

class _SpyPluginAdapter implements NotificationPluginAdapter {
  bool initialized = false;
  bool permissionGranted = true;
  bool throwOnShow = false;
  final List<_PostedNotification> posted = [];

  @override
  Future<void> initialize({
    required void Function(int? tank) onSelectTank,
  }) async {
    initialized = true;
  }

  @override
  Future<bool?> requestPermission() async => permissionGranted;

  @override
  Future<bool?> areNotificationsEnabled() async => permissionGranted;

  @override
  Future<int?> getChannelImportance(String channelId) async =>
      channelId == NotificationChannels.tankAlertsId ? 5 : 4;

  @override
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    required String channelId,
    required String channelName,
    String? channelDescription,
    Importance importance = Importance.defaultImportance,
    Priority priority = Priority.defaultPriority,
    NotificationVisibility visibility = NotificationVisibility.public,
    String? payload,
  }) async {
    if (throwOnShow) {
      throw Exception('Simulated Android shade failure');
    }
    posted.add(_PostedNotification(
      id: id,
      title: title,
      body: body,
      channelId: channelId,
      importance: importance,
      priority: priority,
      visibility: visibility,
      payload: payload,
    ));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NotificationService Rewrite Unit Tests', () {
    late SharedPreferences prefs;
    late EventStore store;
    late _SpyPluginAdapter spy;
    late NotificationService service;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      store = EventStore(prefs: prefs);
      spy = _SpyPluginAdapter();
      service = NotificationService(
        eventStore: store,
        pluginAdapter: spy,
        prefs: prefs,
      );
      await service.init(prefs);
    });

    tearDown(() {
      service.dispose();
    });

    test('uses channel tank_alerts_v2 with Importance.max, Priority.high, Public visibility', () async {
      const evt = DeviceEvent(
        boot: 1,
        id: 1,
        ts: 1764000000,
        code: 'TANK_FULL',
        tank: 0,
        v: 92,
      );

      final added = await service.handleDeviceEvent(evt);
      expect(added, true);
      expect(spy.initialized, true);
      expect(spy.posted.length, 1);

      final n = spy.posted.first;
      expect(n.channelId, NotificationChannels.tankAlertsId);
      expect(n.channelId, 'tank_alerts_v2');
      expect(n.importance, Importance.max);
      expect(n.priority, Priority.high);
      expect(n.visibility, NotificationVisibility.public);
      expect(n.title, 'Ground tank is full');
      expect(n.body, 'Level 92%. Stop filling to avoid overflow.');
    });

    test('dedupes by boot:id so post-reboot event with reset id=1 still posts notification', () async {
      const boot1Evt = DeviceEvent(
        boot: 17,
        id: 1,
        ts: 1764000000,
        code: 'TANK_FULL',
        tank: 0,
        v: 91,
      );
      const boot18Evt = DeviceEvent(
        boot: 18,
        id: 1, // Same id after reboot, different boot!
        ts: 1764000100,
        code: 'TANK_LOW',
        tank: 1,
        v: 9,
      );

      expect(await service.handleDeviceEvent(boot1Evt), true);
      expect(await service.handleDeviceEvent(boot1Evt), false); // Duplicate dropped
      expect(await service.handleDeviceEvent(boot18Evt), true); // Different boot allowed!

      expect(spy.posted.length, 2);
      expect(spy.posted[0].title, 'Ground tank is full');
      expect(spy.posted[1].title, 'Rain tank is low');
    });

    test('renders exact Contract v1.1 notification matrix texts and skips CAL_DONE', () async {
      final events = [
        const DeviceEvent(boot: 1, id: 1, ts: 100, code: 'TANK_FULL', tank: 1, v: 93),
        const DeviceEvent(boot: 1, id: 2, ts: 101, code: 'TANK_LOW', tank: 2, v: 8),
        const DeviceEvent(boot: 1, id: 3, ts: 102, code: 'DAILY_SWITCH', tank: 0, to: 1, v: 9, r: 'LOW'),
        const DeviceEvent(boot: 1, id: 4, ts: 103, code: 'DAILY_SWITCH', tank: 0, to: 1, r: 'FAULT'),
        const DeviceEvent(boot: 1, id: 5, ts: 104, code: 'DAILY_SWITCH', tank: 0, to: 0, r: 'RECOVERED'),
        const DeviceEvent(boot: 1, id: 6, ts: 105, code: 'DAILY_NO_SOURCE', tank: -1, to: -1),
        const DeviceEvent(boot: 1, id: 7, ts: 106, code: 'DAILY_MANUAL_STOPPED', tank: 0),
        const DeviceEvent(boot: 1, id: 8, ts: 107, code: 'RECYCLE_LOW_WAIT', tank: 2),
        const DeviceEvent(boot: 1, id: 9, ts: 108, code: 'SENSOR_FAULT', tank: 3),
        const DeviceEvent(boot: 1, id: 10, ts: 109, code: 'CAL_DONE', tank: 0),
      ];

      for (final evt in events) {
        await service.handleDeviceEvent(evt);
      }

      // CAL_DONE logged to store, NEVER notified in OS shade
      expect(store.events.length, 10);
      expect(spy.posted.length, 9);

      expect(spy.posted[0].title, 'Rain tank is full');
      expect(spy.posted[0].body, 'Level 93%. Stop filling to avoid overflow.');

      expect(spy.posted[1].title, 'Recycle tank is low');
      expect(spy.posted[1].body, 'Level 8%. Refill soon.');

      expect(spy.posted[2].title, 'Daily supply switched to Rain');
      expect(spy.posted[2].body, 'Ground tank is low (9%). Rain is now supplying.');

      expect(spy.posted[3].title, 'Daily supply switched to Rain');
      expect(spy.posted[3].body, 'Ground sensor fault. Rain is now supplying.');

      expect(spy.posted[4].title, 'Daily supply back on Ground');
      expect(spy.posted[4].body, 'Ground recovered above 20%.');

      expect(spy.posted[5].title, 'No water for daily supply');
      expect(spy.posted[5].body, 'Ground and Rain tanks are both low.');

      expect(spy.posted[6].title, 'Ground pump stopped');
      expect(spy.posted[6].body, 'Selected tank is low. Choose another tank.');

      expect(spy.posted[7].title, 'Garden is waiting');
      expect(spy.posted[7].body, 'Recycle tank is low.');

      expect(spy.posted[8].title, 'Sensor fault (Soil)');
      expect(spy.posted[8].body, 'Check sensor wiring.');
    });

    test('TANK_FULL cannot be disabled while optional notifications can be disabled', () async {
      final canDisableFull = await service.setNotificationEnabled('TANK_FULL', false);
      expect(canDisableFull, false);
      expect(service.isNotificationEnabled('TANK_FULL'), true);

      final canDisableLow = await service.setNotificationEnabled('TANK_LOW', false);
      expect(canDisableLow, true);
      expect(service.isNotificationEnabled('TANK_LOW'), false);

      await service.handleDeviceEvent(const DeviceEvent(
        boot: 1,
        id: 20,
        ts: 100,
        code: 'TANK_LOW',
        tank: 0,
        v: 5,
      ));
      // Logged in store, NOT posted to notification shade
      expect(store.events.length, 1);
      expect(spy.posted.isEmpty, true);
    });

    test('collapses > 3 missed events on reconnect into one summary notification while storing all', () async {
      final batch = [
        const DeviceEvent(boot: 2, id: 1, ts: 200, code: 'TANK_FULL', tank: 0, v: 92),
        const DeviceEvent(boot: 2, id: 2, ts: 201, code: 'TANK_LOW', tank: 1, v: 9),
        const DeviceEvent(boot: 2, id: 3, ts: 202, code: 'DAILY_SWITCH', tank: 0, to: 1, v: 9, r: 'LOW'),
        const DeviceEvent(boot: 2, id: 4, ts: 203, code: 'ESTOP', tank: -1),
      ];

      final added = await service.processFetchedEvents(batch);
      expect(added, 4);
      expect(store.events.length, 4);
      // Collapsed into ONE summary notification!
      expect(spy.posted.length, 1);
      expect(spy.posted.first.id, NotificationService.summaryNotificationId);
      expect(spy.posted.first.title, 'While you were away: 4 new alerts');
    });

    test('single-owner isolate arbitration prevents UI duplicate notifications when Foreground Service owns', () async {
      service.isForegroundServiceOwning = true;

      const evt = DeviceEvent(boot: 5, id: 10, ts: 500, code: 'TANK_FULL', tank: 0, v: 95);
      // From UI isolate -> added to store, NOT posted by UI isolate
      await service.handleDeviceEvent(evt, fromBackgroundIsolate: false);
      expect(store.events.length, 1);
      expect(spy.posted.length, 0);

      // Suppose a separate background event arrives in the foreground isolate
      const bgEvt = DeviceEvent(boot: 5, id: 11, ts: 505, code: 'TANK_LOW', tank: 1, v: 8);
      await service.handleDeviceEvent(bgEvt, fromBackgroundIsolate: true);
      expect(store.events.length, 2);
      expect(spy.posted.length, 1);
      expect(spy.posted.first.title, 'Rain tank is low');
    });

    test('captures show errors cleanly into diagnostic telemetry without crashing', () async {
      spy.throwOnShow = true;
      final res = await service.sendLocalTestNotification();
      expect(res.ok, false);
      expect(res.error, contains('Simulated Android shade failure'));
      expect(service.lastNotificationError, contains('Simulated Android shade failure'));
    });

    test('fallback 3s watchdog triggers on full[] & lowf[] transitions, re-arms, and respects UNCAL', () {
      fakeAsync((async) {
        final fakeSpy = _SpyPluginAdapter();
        final fakeService = NotificationService(
          eventStore: store,
          pluginAdapter: fakeSpy,
          prefs: prefs,
          clock: () => DateTime(2026).add(async.elapsed),
        );
        fakeService.init(prefs);
        async.flushMicrotasks();

        // UNCAL tank at low level never fires fallback
        fakeService.onStateUpdate(const DeviceState(
          groundStatus: TankStatus.uncal,
          ground: null,
          lowf: [false, false, false],
        ));
        async.elapse(const Duration(seconds: 4));
        expect(fakeSpy.posted.isEmpty, true);

        // Ground full flips false -> true with no firmware event within 3s
        fakeService.onStateUpdate(const DeviceState(
          ground: 92,
          groundStatus: TankStatus.full,
          full: [true, false, false],
        ));
        async.elapse(const Duration(seconds: 2));
        expect(fakeSpy.posted.isEmpty, true); // Wait full 3s
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(fakeSpy.posted.length, 1);
        expect(fakeSpy.posted.first.title, 'Ground tank is full');

        // Rain low flips false -> true with no firmware event
        fakeService.onStateUpdate(const DeviceState(
          ground: 92,
          groundStatus: TankStatus.full,
          full: [true, false, false],
          rain: 8,
          rainStatus: TankStatus.low,
          lowf: [false, true, false],
        ));
        async.elapse(const Duration(seconds: 3));
        async.flushMicrotasks();
        expect(fakeSpy.posted.length, 2);
        expect(fakeSpy.posted[1].title, 'Rain tank is low');

        fakeService.dispose();
      });
    });

    test('BackgroundService live notification text formats connected & searching correctly', () {
      const state = DeviceState(
        ground: 41,
        rain: 48,
        recycle: 42,
      );
      expect(
        BackgroundService.formatLiveNotificationText(state, ConnectionStatus.connected),
        'Ground 41% - Rain 48% - Recycle 42% - Connected',
      );
      expect(
        BackgroundService.formatLiveNotificationText(state, ConnectionStatus.disconnected),
        'Searching for SmartWater_ESP32',
      );
      const uncalState = DeviceState(
        ground: null,
        groundStatus: TankStatus.uncal,
        rain: 60,
        recycle: null,
        recycleStatus: TankStatus.fault,
      );
      expect(
        BackgroundService.formatLiveNotificationText(uncalState, ConnectionStatus.connected),
        'Ground UNCAL - Rain 60% - Recycle -- - Connected',
      );
    });
  });

  group('FakeEsp32Server End-to-End Notification Integration Tests', () {
    late FakeEsp32Server server;
    late SharedPreferences prefs;
    late EventStore store;
    late _SpyPluginAdapter spy;
    late NotificationService notifService;
    late BackgroundService bgService;
    late Esp32DeviceService deviceService;
    late DeviceProvider provider;
    HttpOverrides? previousHttpOverrides;

    setUp(() async {
      previousHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;

      server = FakeEsp32Server();
      await server.start(port: 0, address: InternetAddress.loopbackIPv4);

      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      store = EventStore(prefs: prefs);
      spy = _SpyPluginAdapter();
      notifService = NotificationService(
        eventStore: store,
        pluginAdapter: spy,
        prefs: prefs,
      );
      await notifService.init(prefs);
      bgService = BackgroundService(isAndroidOverride: () => false);

      deviceService = Esp32DeviceService(
        host: '127.0.0.1:${server.port}',
        forceWifiUsage: (_) async {},
        prefs: prefs,
      );

      provider = DeviceProvider(
        service: deviceService,
        notificationService: notifService,
        backgroundService: bgService,
      );

      // Wait for initial WS connection
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (provider.connectionStatus != ConnectionStatus.connected &&
          DateTime.now().isBefore(deadline)) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
      expect(provider.connectionStatus, ConnectionStatus.connected);
    });

    tearDown(() async {
      provider.dispose();
      notifService.dispose();
      bgService.dispose();
      await server.stop();
      HttpOverrides.global = previousHttpOverrides;
    });

    test('forcing 91%, 9% + DAILY_SWITCH, notifytest, and /admin/reboot post notifications reliably', () async {
      // 1. Force Ground to 91% via /admin/set?g=91 -> posts ONE TANK_FULL notification
      await http.get(Uri.parse('http://127.0.0.1:${server.port}/admin/set?g=91'));
      await Future.delayed(const Duration(milliseconds: 500));

      expect(
        spy.posted.where((n) => n.title == 'Ground tank is full').length,
        1,
      );

      // 2. Force Ground to 9% while Daily Auto is ON -> posts TANK_LOW & DAILY_SWITCH to Rain
      await http.get(Uri.parse('http://127.0.0.1:${server.port}/admin/set?g=9'));
      await Future.delayed(const Duration(milliseconds: 500));

      expect(spy.posted.any((n) => n.title == 'Ground tank is low'), true);
      expect(
        spy.posted.any((n) => n.title == 'Daily supply switched to Rain'),
        true,
      );

      // 3. Board notifytest command over WS
      final testAck = await provider.sendNotifyTest(code: 'ESTOP', tank: -1);
      expect(testAck.ok, true);
      await Future.delayed(const Duration(milliseconds: 300));
      expect(spy.posted.any((n) => n.title == 'Emergency stop active'), true);

      // 4. Trigger server reboot (increments boot, resets event IDs back to 1) & inject event id 1
      await http.get(Uri.parse('http://127.0.0.1:${server.port}/admin/reboot'));
      await http.get(Uri.parse('http://127.0.0.1:${server.port}/admin/inject?code=GARDEN_TIMEOUT&tank=2'));
      await Future.delayed(const Duration(milliseconds: 500));

      expect(spy.posted.any((n) => n.title == 'Garden run timeout'), true);
      // Verify latest stored event has incremented boot!
      final latestBootEvt = store.events.firstWhere((e) => e.code == 'GARDEN_TIMEOUT');
      expect(latestBootEvt.boot, 18);
      expect(latestBootEvt.id, 1); // Reset to 1 after reboot, still delivered!

      // Verify state payload integrity with boot
      final resp = await http.get(Uri.parse('http://127.0.0.1:${server.port}/api/state'));
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      expect(decoded['boot'], 18);
    });

    test('calibration against FakeEsp32Server enforces BUSY_CAL, UNSTABLE, and CAL_DONE log-only', () async {
      // Initially server has dm=1, gm=1 -> pumps active -> BUSY_CAL
      final busyRes = await provider.tare({TankId.ground});
      expect(busyRes.ok, false);
      expect(busyRes.err, 'BUSY_CAL');

      // Turn channels OFF -> simulate UNSTABLE noise
      await provider.setDailyMode(ChannelMode.off);
      await provider.setGardenMode(ChannelMode.off);
      server.simulateUnstable = true;

      final unstableRes = await provider.tare({TankId.ground});
      expect(unstableRes.ok, false);
      expect(unstableRes.err, 'UNSTABLE');

      // Clear noise -> tare succeeds and logs CAL_DONE without raising an OS notification
      server.simulateUnstable = false;
      final okRes = await provider.tare({TankId.ground});
      expect(okRes.ok, true);
      expect(okRes.res.length, 1);
      expect(okRes.res.first.tank, 0);
      expect(okRes.res.first.levelNow, 0.0);

      await Future.delayed(const Duration(milliseconds: 300));
      expect(store.events.any((e) => e.code == 'CAL_DONE'), true);
      // Verify CAL_DONE itself never raised an OS notification!
      expect(
        spy.posted.any((n) => n.title.toLowerCase().contains('calibration')),
        false,
      );
    });
  });

  group('NotificationDiagnosticsScreen Widget Test', () {
    testWidgets('displays permission, channel, local test button, and board test controls', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = EventStore(prefs: prefs);
      final spy = _SpyPluginAdapter();
      final notif = NotificationService(
        eventStore: store,
        pluginAdapter: spy,
        prefs: prefs,
      );
      await notif.init(prefs);
      final bg = BackgroundService(isAndroidOverride: () => false);
      final provider = DeviceProvider(
        notificationService: notif,
        backgroundService: bg,
      );

      tester.view.physicalSize = const Size(412, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ChangeNotifierProvider<DeviceProvider>.value(
          value: provider,
          child: MaterialApp(
            home: NotificationDiagnosticsScreen(
              notificationService: notif,
              backgroundService: bg,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Notification Diagnostics'), findsOneWidget);
      expect(find.text('Granted'), findsOneWidget);
      expect(find.text('MAX (5) - Urgent Pop-up'), findsOneWidget);
      expect(find.text('Send test notification'), findsOneWidget);
      expect(find.text('Trigger Board Test Event'), findsOneWidget);

      await tester.ensureVisible(find.text('Send test notification'));
      await tester.tap(find.text('Send test notification'));
      await tester.pumpAndSettle();

      expect(spy.posted.length, 1);
      expect(spy.posted.first.title, 'Smart Water Test Alert');

      provider.dispose();
      notif.dispose();
      bg.dispose();
    });
  });
}
