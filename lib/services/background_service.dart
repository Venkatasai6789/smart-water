import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/device_state.dart';
import '../state/event_store.dart';
import 'notification_service.dart';

/// Top-level entrypoint required by `flutter_foreground_task` to spawn the Android
/// foreground service isolate.
@pragma('vm:entry-point')
void smartWaterForegroundCallback() {
  FlutterForegroundTask.setTaskHandler(SmartWaterTaskHandler());
}

/// Foreground task handler running on Android while connected to SmartWater_ESP32.
///
/// Under the Single-Owner Rule: when running on Android, this isolate is the
/// exclusive caller of Android notification shade posts (`showNotification`) and
/// performs 5-second background HTTP polling (`/api/state` + `/api/events`) so
/// alerts continue firing reliably with the screen off or app minimized.
class SmartWaterTaskHandler extends TaskHandler {
  static const String _defaultHost = '192.168.4.1';
  static const String _prefsDeviceIpKey = 'device_ip';
  static const String _prefsUseMockKey = 'use_mock_device';

  final http.Client _http = http.Client();
  SharedPreferences? _prefs;
  bool _initialized = false;
  bool _pollInFlight = false;
  DateTime? _lastUiStateAt;
  String _lastBannerText = '';

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    await _ensureInitialized();
    FlutterForegroundTask.sendDataToMain({
      'type': 'fg_started',
      'ts': timestamp.millisecondsSinceEpoch,
    });
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    _prefs ??= await SharedPreferences.getInstance();
    await EventStore.instance.init(_prefs);
    NotificationService.instance.isForegroundServiceOwning = true;
    await NotificationService.instance.init(_prefs);
    _initialized = true;
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    unawaited(_tick(timestamp));
  }

  Future<void> _tick(DateTime timestamp) async {
    await _ensureInitialized();

    FlutterForegroundTask.sendDataToMain({
      'type': 'fg_tick',
      'ts': timestamp.millisecondsSinceEpoch,
    });

    final useMock = _prefs?.getBool(_prefsUseMockKey) ?? false;
    if (useMock) return;

    // If UI isolate pushed fresh state within last 4 seconds, avoid redundant HTTP traffic
    if (_lastUiStateAt != null &&
        timestamp.difference(_lastUiStateAt!).inSeconds < 4) {
      return;
    }

    if (_pollInFlight) return;
    _pollInFlight = true;

    try {
      await _prefs?.reload();
      await EventStore.instance.reload();

      final host = (_prefs?.getString(_prefsDeviceIpKey) ?? _defaultHost).trim();
      final effectiveHost = host.isEmpty ? _defaultHost : host;

      final stateResp = await _http
          .get(Uri.parse('http://$effectiveHost/api/state'))
          .timeout(const Duration(seconds: 2));

      if (stateResp.statusCode >= 200 && stateResp.statusCode < 300) {
        final decoded = jsonDecode(stateResp.body);
        if (decoded is Map) {
          final map = Map<String, dynamic>.from(decoded);
          final state = DeviceState.fromJson(map);
          NotificationService.instance.onStateUpdate(
            state,
            fromBackgroundIsolate: true,
          );

          final summary = BackgroundService.formatLiveNotificationText(
            state,
            ConnectionStatus.connected,
          );
          if (summary != _lastBannerText) {
            _lastBannerText = summary;
            await FlutterForegroundTask.updateService(
              notificationTitle: BackgroundService.foregroundNotificationTitle,
              notificationText: summary,
            );
          }

          // Fetch any missed events using boot:id watermark
          final lastBoot = EventStore.instance.lastBoot;
          final lastId = EventStore.instance.lastSeenId;
          final evtUri = lastBoot > 0
              ? Uri.parse('http://$effectiveHost/api/events?since=$lastId&boot=$lastBoot')
              : Uri.parse('http://$effectiveHost/api/events?since=$lastId');

          final evtResp = await _http.get(evtUri).timeout(const Duration(seconds: 2));
          if (evtResp.statusCode >= 200 && evtResp.statusCode < 300) {
            final evtJson = jsonDecode(evtResp.body);
            if (evtJson is Map && evtJson['events'] is List) {
              final fetched = <DeviceEvent>[];
              for (final item in evtJson['events'] as List) {
                if (item is Map) {
                  fetched.add(DeviceEvent.fromJson(Map<String, dynamic>.from(item)));
                }
              }
              if (fetched.isNotEmpty) {
                final added = await NotificationService.instance.processFetchedEvents(
                  fetched,
                  fromBackgroundIsolate: true,
                );
                await EventStore.instance.flush();
                if (added > 0) {
                  FlutterForegroundTask.sendDataToMain({'type': 'fg_sync'});
                }
              }
            }
          }
        }
      } else {
        await _setSearchingText();
      }
    } catch (_) {
      await _setSearchingText();
    } finally {
      _pollInFlight = false;
    }
  }

  Future<void> _setSearchingText() async {
    const text = BackgroundService.searchingNotificationText;
    if (_lastBannerText != text) {
      _lastBannerText = text;
      try {
        await FlutterForegroundTask.updateService(
          notificationTitle: BackgroundService.foregroundNotificationTitle,
          notificationText: text,
        );
      } catch (_) {}
    }
  }

  @override
  void onReceiveData(Object data) {
    if (data is! Map) return;
    final map = Map<String, dynamic>.from(data);
    final type = map['type']?.toString();

    if (type == 'update_live') {
      _lastUiStateAt = DateTime.now();
      final text = map['text']?.toString();
      if (text != null && text.isNotEmpty && text != _lastBannerText) {
        _lastBannerText = text;
        unawaited(FlutterForegroundTask.updateService(
          notificationTitle: BackgroundService.foregroundNotificationTitle,
          notificationText: text,
        ));
      }
    } else if (type == 'dispatch_event') {
      final raw = map['event'];
      if (raw is Map) {
        final evt = DeviceEvent.fromJson(Map<String, dynamic>.from(raw));
        unawaited(_handleForwardedEvent(evt));
      }
    } else if (type == 'dispatch_batch') {
      final rawList = map['events'];
      if (rawList is List) {
        final batch = rawList
            .whereType<Map>()
            .map((e) => DeviceEvent.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        if (batch.isNotEmpty) {
          unawaited(_handleForwardedBatch(batch));
        }
      }
    }
  }

  Future<void> _handleForwardedEvent(DeviceEvent evt) async {
    await _ensureInitialized();
    await EventStore.instance.reload();
    await NotificationService.instance.handleDeviceEvent(
      evt,
      fromBackgroundIsolate: true,
    );
    await EventStore.instance.flush();
    FlutterForegroundTask.sendDataToMain({'type': 'fg_sync'});
  }

  Future<void> _handleForwardedBatch(List<DeviceEvent> batch) async {
    await _ensureInitialized();
    await EventStore.instance.reload();
    await NotificationService.instance.processFetchedEvents(
      batch,
      fromBackgroundIsolate: true,
    );
    await EventStore.instance.flush();
    FlutterForegroundTask.sendDataToMain({'type': 'fg_sync'});
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _http.close();
    FlutterForegroundTask.sendDataToMain({
      'type': 'fg_stopped',
      'ts': timestamp.millisecondsSinceEpoch,
      'isTimeout': isTimeout,
    });
  }
}

/// Adapter abstracting [FlutterForegroundTask] calls for platform safety and unit testing.
abstract class ForegroundTaskAdapter {
  void initCommunicationPort();

  void init({
    required AndroidNotificationOptions androidNotificationOptions,
    required IOSNotificationOptions iosNotificationOptions,
    required ForegroundTaskOptions foregroundTaskOptions,
  });

  void addTaskDataCallback(void Function(Object data) callback);
  void removeTaskDataCallback(void Function(Object data) callback);
  void sendDataToTask(Object data);

  Future<bool> get isRunningService;
  Future<bool> get isIgnoringBatteryOptimizations;
  Future<bool> requestIgnoreBatteryOptimization();

  Future<bool> startService({
    required int serviceId,
    required String notificationTitle,
    required String notificationText,
    Function? callback,
  });

  Future<bool> updateService({
    String? notificationTitle,
    String? notificationText,
  });

  Future<bool> stopService();
}

/// Production adapter backed by `flutter_foreground_task`.
class RealForegroundTaskAdapter implements ForegroundTaskAdapter {
  @override
  void initCommunicationPort() {
    FlutterForegroundTask.initCommunicationPort();
  }

  @override
  void init({
    required AndroidNotificationOptions androidNotificationOptions,
    required IOSNotificationOptions iosNotificationOptions,
    required ForegroundTaskOptions foregroundTaskOptions,
  }) {
    FlutterForegroundTask.init(
      androidNotificationOptions: androidNotificationOptions,
      iosNotificationOptions: iosNotificationOptions,
      foregroundTaskOptions: foregroundTaskOptions,
    );
  }

  @override
  void addTaskDataCallback(void Function(Object data) callback) {
    FlutterForegroundTask.addTaskDataCallback(callback);
  }

  @override
  void removeTaskDataCallback(void Function(Object data) callback) {
    FlutterForegroundTask.removeTaskDataCallback(callback);
  }

  @override
  void sendDataToTask(Object data) {
    FlutterForegroundTask.sendDataToTask(data);
  }

  @override
  Future<bool> get isRunningService => FlutterForegroundTask.isRunningService;

  @override
  Future<bool> get isIgnoringBatteryOptimizations =>
      FlutterForegroundTask.isIgnoringBatteryOptimizations;

  @override
  Future<bool> requestIgnoreBatteryOptimization() =>
      FlutterForegroundTask.requestIgnoreBatteryOptimization();

  @override
  Future<bool> startService({
    required int serviceId,
    required String notificationTitle,
    required String notificationText,
    Function? callback,
  }) async {
    final result = await FlutterForegroundTask.startService(
      serviceId: serviceId,
      notificationTitle: notificationTitle,
      notificationText: notificationText,
      callback: callback,
    );
    return result is ServiceRequestSuccess;
  }

  @override
  Future<bool> updateService({
    String? notificationTitle,
    String? notificationText,
  }) async {
    final result = await FlutterForegroundTask.updateService(
      notificationTitle: notificationTitle,
      notificationText: notificationText,
    );
    return result is ServiceRequestSuccess;
  }

  @override
  Future<bool> stopService() async {
    final result = await FlutterForegroundTask.stopService();
    return result is ServiceRequestSuccess;
  }
}

/// Manages the Android 14 (`dataSync`) foreground service keeping ESP32 WebSocket/HTTP
/// monitoring alive with the screen off and displaying live water tank percentages.
class BackgroundService extends ChangeNotifier {
  static const String foregroundChannelId = 'smart_water_connection_v2';
  static const String foregroundChannelName = 'Smart Water Connection';
  static const String foregroundChannelDesc =
      'Persistent low-priority status showing live SmartWater_ESP32 water levels';
  static const int foregroundServiceId = 256;
  static const String prefsBatteryOptPromptedKey = 'smart_water_battery_opt_prompted';

  static const String foregroundNotificationTitle = 'Smart Water Monitor';
  static const String foregroundNotificationText =
      'Monitoring tanks on SmartWater_ESP32 Wi-Fi';
  static const String searchingNotificationText = 'Searching for SmartWater_ESP32';
  static const String staleNotificationText =
      'Connection stale • Reconnecting to SmartWater_ESP32';

  static const String iosBackgroundNote =
      'iOS notice: Background alert delivery is not guaranteed when the app is suspended or the screen is off. Missed alerts appear when you reopen the app and reconnect.';

  static BackgroundService? _instance;
  static BackgroundService get instance => _instance ??= BackgroundService();

  @visibleForTesting
  static void resetInstance([BackgroundService? custom]) {
    _instance?.dispose();
    _instance = custom;
  }

  final ForegroundTaskAdapter _adapter;
  final bool Function()? _isAndroidOverride;

  bool _initialized = false;
  bool _isRunning = false;
  String _lastPostedLiveText = '';

  BackgroundService({
    ForegroundTaskAdapter? adapter,
    this._isAndroidOverride,
  }) : _adapter = adapter ?? RealForegroundTaskAdapter();

  bool get isAndroidSupported {
    if (_isAndroidOverride != null) return _isAndroidOverride();
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  bool get isInitialized => _initialized;
  bool get isRunning => _isRunning;

  /// Formats persistent foreground notification summary text per Contract v1.1:
  /// e.g. `"Ground 41% - Rain 48% - Recycle 42% - Connected"` or `"Searching for SmartWater_ESP32"`.
  static String formatLiveNotificationText(
    DeviceState state,
    ConnectionStatus status,
  ) {
    if (status == ConnectionStatus.disconnected) {
      return searchingNotificationText;
    }

    String fmtTank(TankId id, int? pct) {
      if (state.tankStatus(id) == TankStatus.uncal) return 'UNCAL';
      if (pct == null || state.tankStatus(id) == TankStatus.fault) return '--';
      return '$pct%';
    }

    final g = fmtTank(TankId.ground, state.ground);
    final r = fmtTank(TankId.rain, state.rain);
    final c = fmtTank(TankId.recycle, state.recycle);
    final suffix = status == ConnectionStatus.stale ? 'Reconnecting' : 'Connected';
    return 'Ground $g - Rain $r - Recycle $c - $suffix';
  }

  void _onTaskData(Object data) {
    if (data is! Map) return;
    final type = data['type']?.toString();
    if (type == 'fg_sync') {
      unawaited(EventStore.instance.reload());
    } else if (type == 'fg_stopped') {
      _isRunning = false;
      NotificationService.instance.isForegroundServiceOwning = false;
      notifyListeners();
    }
  }

  Future<void> init() async {
    if (_initialized) return;
    if (!isAndroidSupported) {
      _initialized = true;
      return;
    }

    try {
      _adapter.initCommunicationPort();
      _adapter.addTaskDataCallback(_onTaskData);
      _adapter.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: foregroundChannelId,
          channelName: foregroundChannelName,
          channelDescription: foregroundChannelDesc,
          channelImportance: NotificationChannelImportance.LOW,
          priority: NotificationPriority.LOW,
          onlyAlertOnce: true,
          playSound: false,
          enableVibration: false,
          showWhen: false,
          showBadge: false,
        ),
        iosNotificationOptions: const IOSNotificationOptions(
          showNotification: false,
          playSound: false,
        ),
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.repeat(5000),
          autoRunOnBoot: false,
          autoRunOnMyPackageReplaced: false,
          allowWakeLock: true,
          allowWifiLock: true,
          allowAutoRestart: false,
          stopWithTask: true,
        ),
      );
      _initialized = true;
    } catch (e) {
      debugPrint('BackgroundService init error: $e');
    }
  }

  Future<bool> start({
    String title = foregroundNotificationTitle,
    String text = foregroundNotificationText,
  }) async {
    if (!isAndroidSupported) {
      NotificationService.instance.isForegroundServiceOwning = false;
      return false;
    }

    if (!_initialized) {
      await init();
    }

    try {
      final alreadyRunning = await _adapter.isRunningService;
      if (alreadyRunning) {
        await _adapter.updateService(
          notificationTitle: title,
          notificationText: text,
        );
        _isRunning = true;
        NotificationService.instance.isForegroundServiceOwning = true;
        notifyListeners();
        return true;
      }

      final ok = await _adapter.startService(
        serviceId: foregroundServiceId,
        notificationTitle: title,
        notificationText: text,
        callback: smartWaterForegroundCallback,
      );
      _isRunning = ok;
      NotificationService.instance.isForegroundServiceOwning = ok;
      notifyListeners();
      return ok;
    } catch (e) {
      debugPrint('BackgroundService start error: $e');
      _isRunning = false;
      NotificationService.instance.isForegroundServiceOwning = false;
      return false;
    }
  }

  Future<bool> stop() async {
    NotificationService.instance.isForegroundServiceOwning = false;
    if (!isAndroidSupported) {
      _isRunning = false;
      return true;
    }

    try {
      final running = await _adapter.isRunningService;
      if (!running) {
        if (_isRunning) {
          _isRunning = false;
          notifyListeners();
        }
        return true;
      }

      final ok = await _adapter.stopService();
      if (ok) {
        _isRunning = false;
        notifyListeners();
      }
      return ok;
    } catch (e) {
      debugPrint('BackgroundService stop error: $e');
      return false;
    }
  }

  /// Updates the persistent foreground notification live summary (throttled when unchanged).
  void updateLiveState(DeviceState state, ConnectionStatus status) {
    if (!isAndroidSupported || !_isRunning) return;
    final text = formatLiveNotificationText(state, status);
    if (text == _lastPostedLiveText) return;
    _lastPostedLiveText = text;
    try {
      _adapter.sendDataToTask({'type': 'update_live', 'text': text});
      unawaited(_adapter.updateService(
        notificationTitle: foregroundNotificationTitle,
        notificationText: text,
      ));
    } catch (e) {
      debugPrint('BackgroundService updateLiveState error: $e');
    }
  }

  /// Forwards a live WebSocket event from UI isolate to foreground service owner isolate.
  void forwardEventToTask(DeviceEvent event) {
    if (!isAndroidSupported || !_isRunning) return;
    try {
      _adapter.sendDataToTask({
        'type': 'dispatch_event',
        'event': event.toJson(),
      });
    } catch (_) {}
  }

  /// Forwards a reconnected missed-event batch from UI isolate to foreground service owner.
  void forwardBatchToTask(List<DeviceEvent> events) {
    if (!isAndroidSupported || !_isRunning || events.isEmpty) return;
    try {
      _adapter.sendDataToTask({
        'type': 'dispatch_batch',
        'events': events.map((e) => e.toJson()).toList(),
      });
    } catch (_) {}
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    if (!isAndroidSupported) return true;
    try {
      return await _adapter.isIgnoringBatteryOptimizations;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestIgnoreBatteryOptimization() async {
    if (!isAndroidSupported) return true;
    try {
      return await _adapter.requestIgnoreBatteryOptimization();
    } catch (_) {
      return false;
    }
  }

  /// Offers battery optimization exemption on Android once after first connection.
  Future<void> maybeOfferBatteryOptimizationExemption(BuildContext context) async {
    if (!isAndroidSupported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final prompted = prefs.getBool(prefsBatteryOptPromptedKey) ?? false;
      if (prompted) return;

      final ignoring = await isIgnoringBatteryOptimizations();
      if (ignoring) {
        await prefs.setBool(prefsBatteryOptPromptedKey, true);
        return;
      }

      if (!context.mounted) return;
      final agreed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Row(
            children: [
              Icon(Icons.battery_saver_rounded, color: Colors.orange),
              SizedBox(width: 8),
              Flexible(child: Text('Keep Alerts Reliable')),
            ],
          ),
          content: const Text(
            'Android battery optimization can stop Smart Water from monitoring your tanks when the screen is off.\n\nAllowing unrestricted battery usage ensures overflow and low-water alerts arrive on time.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Not Now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Allow Background Run'),
            ),
          ],
        ),
      );

      await prefs.setBool(prefsBatteryOptPromptedKey, true);
      if (agreed == true) {
        await requestIgnoreBatteryOptimization();
      }
    } catch (_) {}
  }

  /// Reacts to [ConnectionStatus] changes: keeps foreground service running while searching/connected.
  Future<void> onConnectionStatusChanged(
    ConnectionStatus status, {
    DeviceState? latestState,
  }) async {
    if (!isAndroidSupported) return;
    switch (status) {
      case ConnectionStatus.connected:
        final text = latestState != null
            ? formatLiveNotificationText(latestState, status)
            : foregroundNotificationText;
        await start(title: foregroundNotificationTitle, text: text);
        break;
      case ConnectionStatus.stale:
        if (_isRunning) {
          final text = latestState != null
              ? formatLiveNotificationText(latestState, status)
              : staleNotificationText;
          try {
            await _adapter.updateService(
              notificationTitle: foregroundNotificationTitle,
              notificationText: text,
            );
          } catch (e) {
            debugPrint('BackgroundService update error: $e');
          }
        }
        break;
      case ConnectionStatus.disconnected:
        await stop();
        break;
      case ConnectionStatus.connecting:
        break;
    }
  }

  Future<bool> onUserDisconnect() => stop();
  Future<bool> onAppExit() => stop();

  @override
  void dispose() {
    if (isAndroidSupported) {
      try {
        _adapter.removeTaskDataCallback(_onTaskData);
      } catch (_) {}
    }
    super.dispose();
  }
}
