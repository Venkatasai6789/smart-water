import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/device_state.dart';
import '../state/event_store.dart';

/// Channel IDs per Contract v1.1 (versioned `_v2` to bypass Android immutable channel cache).
abstract class NotificationChannels {
  static const String tankAlertsId = 'tank_alerts_v2';
  static const String tankAlertsName = 'Tank & Supply Alerts';
  static const String tankAlertsDesc =
      'Critical alerts for tank overflow risk, low water cutoff, auto source switches, and sensor faults';

  static const String systemAlertsId = 'system_alerts_v2';
  static const String systemAlertsName = 'System Status Alerts';
  static const String systemAlertsDesc =
      'Controller alerts including emergency stop, garden timeouts, and manual link loss';

  static const String smallIconResource = '@drawable/ic_stat_water';
}

/// Metadata describing each toggleable alert type in preferences.
class NotificationTypeOption {
  final String code;
  final String title;
  final String subtitle;
  final bool canDisable;

  const NotificationTypeOption({
    required this.code,
    required this.title,
    required this.subtitle,
    this.canDisable = true,
  });
}

/// Abstract adapter interface to allow unit/widget testing without platform channels.
abstract class NotificationPluginAdapter {
  Future<void> initialize({
    required void Function(int? tank) onSelectTank,
  });
  Future<bool?> requestPermission();
  Future<bool?> areNotificationsEnabled();
  Future<int?> getChannelImportance(String channelId);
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
  });
}

/// Production implementation backed by `flutter_local_notifications`.
class FlutterLocalNotificationsAdapter implements NotificationPluginAdapter {
  final FlutterLocalNotificationsPlugin _plugin;

  FlutterLocalNotificationsAdapter({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  @override
  Future<void> initialize({
    required void Function(int? tank) onSelectTank,
  }) async {
    const androidInit = AndroidInitializationSettings(
      NotificationChannels.smallIconResource,
    );
    const darwinInit = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const initSettings = InitializationSettings(
      android: androidInit,
      iOS: darwinInit,
    );

    await _plugin.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (response) {
        if (response.payload != null && response.payload!.isNotEmpty) {
          try {
            final data = jsonDecode(response.payload!);
            final tank = (data['tank'] as num?)?.toInt();
            onSelectTank(tank);
          } catch (_) {
            onSelectTank(null);
          }
        } else {
          onSelectTank(null);
        }
      },
    );

    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl != null) {
      await androidImpl.createNotificationChannel(
        const AndroidNotificationChannel(
          NotificationChannels.tankAlertsId,
          NotificationChannels.tankAlertsName,
          description: NotificationChannels.tankAlertsDesc,
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
          showBadge: true,
        ),
      );
      await androidImpl.createNotificationChannel(
        const AndroidNotificationChannel(
          NotificationChannels.systemAlertsId,
          NotificationChannels.systemAlertsName,
          description: NotificationChannels.systemAlertsDesc,
          importance: Importance.high,
          playSound: true,
          enableVibration: true,
          showBadge: true,
        ),
      );
    }
  }

  @override
  Future<bool?> requestPermission() async {
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl != null) {
      return await androidImpl.requestNotificationsPermission();
    }
    final iOSImpl = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (iOSImpl != null) {
      return await iOSImpl.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
    }
    return true;
  }

  @override
  Future<bool?> areNotificationsEnabled() async {
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl != null) {
      return await androidImpl.areNotificationsEnabled();
    }
    return true;
  }

  @override
  Future<int?> getChannelImportance(String channelId) async {
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl != null) {
      final channels = await androidImpl.getNotificationChannels();
      if (channels != null) {
        for (final ch in channels) {
          if (ch.id == channelId) {
            return ch.importance.value;
          }
        }
      }
    }
    return null;
  }

  @override
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    required String channelId,
    required String channelName,
    String? channelDescription,
    Importance importance = Importance.max,
    Priority priority = Priority.high,
    NotificationVisibility visibility = NotificationVisibility.public,
    String? payload,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: importance,
      priority: priority,
      visibility: visibility,
      icon: NotificationChannels.smallIconResource,
      color: const Color(0xFF2B6BFF),
      playSound: true,
      enableVibration: true,
    );
    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    final details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
    );

    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
      payload: payload,
    );
  }
}

/// Service managing Android notifications, `boot:id` deduplication, isolate ownership,
/// reconnect replay collapse (>3 summary), and 3-second full/low fallback watchdogs.
class NotificationService extends ChangeNotifier {
  static const String settingsNotice =
      'Alerts arrive only while this phone is connected to the SmartWater_ESP32 Wi-Fi. Missed alerts appear when you reconnect.';

  static const String prefsPermissionPromptedKey =
      'smart_water_notification_prompted';
  static const String prefsTogglePrefix = 'smart_water_notify_toggle_';

  static const int summaryNotificationId = 999;
  static const int localTestNotificationId = 998;

  static const List<NotificationTypeOption> alertTypeOptions = [
    NotificationTypeOption(
      code: 'TANK_FULL',
      title: 'Tank Full (Overflow Risk)',
      subtitle: 'Required — cannot be turned off',
      canDisable: false,
    ),
    NotificationTypeOption(
      code: 'TANK_LOW',
      title: 'Tank Low (≤10%)',
      subtitle: 'Alert when a tank reaches low cutoff',
    ),
    NotificationTypeOption(
      code: 'DAILY_SWITCH',
      title: 'Daily Source Switched',
      subtitle: 'Alert when Daily Auto switches between Ground and Rain',
    ),
    NotificationTypeOption(
      code: 'DAILY_NO_SOURCE',
      title: 'No Water for Daily Supply',
      subtitle: 'Alert when both Ground and Rain tanks are unusable',
    ),
    NotificationTypeOption(
      code: 'DAILY_MANUAL_STOPPED',
      title: 'Manual Pump Stopped',
      subtitle: 'Alert when Daily Manual pump stops on low/fault tank',
    ),
    NotificationTypeOption(
      code: 'RECYCLE_LOW_WAIT',
      title: 'Garden Waiting on Recycle',
      subtitle: 'Alert when Garden Auto pauses due to low Recycle tank',
    ),
    NotificationTypeOption(
      code: 'SENSOR_FAULT',
      title: 'Sensor Fault',
      subtitle: 'Alert when ultrasonic or soil reading fails for 10 s',
    ),
    NotificationTypeOption(
      code: 'GARDEN_TIMEOUT',
      title: 'Garden Timeout',
      subtitle: 'Alert when 10-minute garden run limit is reached',
    ),
    NotificationTypeOption(
      code: 'ESTOP',
      title: 'Emergency Stop',
      subtitle: 'Alert when emergency stop is latched',
    ),
    NotificationTypeOption(
      code: 'LINK_LOST_MANUAL',
      title: 'Manual Link Lost',
      subtitle: 'Alert when a manual pump turns off after 30 s link loss',
    ),
  ];

  static NotificationService? _instance;
  static NotificationService get instance =>
      _instance ??= NotificationService(eventStore: EventStore.instance);

  @visibleForTesting
  static void resetInstance([NotificationService? custom]) {
    _instance?.dispose();
    _instance = custom;
  }

  final EventStore _eventStore;
  final NotificationPluginAdapter _pluginAdapter;
  final Duration fallbackDelay;
  final Duration fallbackDedupWindow;
  final DateTime Function() _clock;
  SharedPreferences? _prefs;

  void Function(int? tank)? onNotificationTapped;

  /// When true, the Android Foreground Service isolate owns the WebSocket/event poll
  /// and calls `showNotification`; UI isolate calls only display/reload EventStore.
  bool isForegroundServiceOwning = false;

  // Fallback tracking: tank index 0..2
  final List<bool> _lastFullState = [false, false, false];
  final List<bool> _tankFullEventRaised = [false, false, false];
  final List<bool> _tankFullFallbackRaised = [false, false, false];
  final Map<int, Timer> _fullFallbackTimers = {};

  final List<bool> _lastLowState = [false, false, false];
  final List<bool> _tankLowEventRaised = [false, false, false];
  final List<bool> _tankLowFallbackRaised = [false, false, false];
  final Map<int, Timer> _lowFallbackTimers = {};

  /// 60-second dedupe window map for fallback alerts keyed by "$code:$tank".
  final Map<String, DateTime> _lastFallbackAt = {};

  /// Keys ingested via synchronous reconnect batch before async stream delivery.
  final Set<String> _recentBatchKeys = {};

  int _fallbackIdCounter = -1;
  bool _initialized = false;
  Future<void>? _initFuture;

  // Diagnostics state
  DeviceEvent? _lastEventReceived;
  String? _lastNotificationPosted;
  DateTime? _lastNotificationTime;
  String? _lastNotificationError;

  NotificationService({
    required this._eventStore,
    NotificationPluginAdapter? pluginAdapter,
    this._prefs,
    this.onNotificationTapped,
    this.fallbackDelay = const Duration(seconds: 3),
    this.fallbackDedupWindow = const Duration(seconds: 60),
    DateTime Function()? clock,
  })  : _pluginAdapter = pluginAdapter ?? FlutterLocalNotificationsAdapter(),
        _clock = clock ?? DateTime.now;

  EventStore get eventStore => _eventStore;
  bool get isInitialized => _initialized;
  DeviceEvent? get lastEventReceived => _lastEventReceived;
  String? get lastNotificationPosted => _lastNotificationPosted;
  DateTime? get lastNotificationTime => _lastNotificationTime;
  String? get lastNotificationError => _lastNotificationError;

  Future<void> init([SharedPreferences? prefs]) async {
    if (prefs != null) {
      _prefs = prefs;
    }
    if (_initialized) return;
    _initFuture ??= _doInit();
    await _initFuture;
  }

  Future<void> _doInit() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _pluginAdapter.initialize(
        onSelectTank: (tank) {
          onNotificationTapped?.call(tank);
        },
      );
      _initialized = true;
    } catch (e) {
      _lastNotificationError = 'Init error: $e';
      _initFuture = null;
      debugPrint('NotificationService init error: $e');
    }
  }

  Future<bool> areNotificationsEnabled() async {
    await init();
    try {
      return (await _pluginAdapter.areNotificationsEnabled()) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<int?> getTankChannelImportance() async {
    await init();
    try {
      return await _pluginAdapter.getChannelImportance(
        NotificationChannels.tankAlertsId,
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool?> requestSystemPermission() async {
    await init();
    try {
      final granted = await _pluginAdapter.requestPermission();
      notifyListeners();
      return granted;
    } catch (e) {
      _lastNotificationError = 'Permission request error: $e';
      notifyListeners();
      return false;
    }
  }

  /// Request POST_NOTIFICATIONS on Android 13+ on first launch with an explanation dialog.
  Future<bool> checkAndRequestPermission(BuildContext context) async {
    final p = _prefs ?? await SharedPreferences.getInstance();
    _prefs = p;

    final alreadyPrompted = p.getBool(prefsPermissionPromptedKey) ?? false;
    if (alreadyPrompted) {
      return await areNotificationsEnabled();
    }

    if (!context.mounted) return false;

    final bool? userAgreed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(Icons.notifications_active_outlined, color: Colors.blue),
              SizedBox(width: 8),
              Flexible(child: Text('Enable Water Alerts')),
            ],
          ),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Smart Water needs notification permissions to alert you immediately '
                'if a tank is full (overflow risk), water runs low, or a sensor needs attention.',
                style: TextStyle(fontSize: 14),
              ),
              SizedBox(height: 12),
              Text(
                settingsNotice,
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Not Now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Enable Alerts'),
            ),
          ],
        );
      },
    );

    await p.setBool(prefsPermissionPromptedKey, true);

    if (userAgreed == true) {
      final granted = await requestSystemPermission();
      return granted ?? false;
    }
    return false;
  }

  /// Deterministic notification ID per `(code, tank)` so repeating alerts update cleanly
  /// instead of stacking endlessly in the Android shade.
  static int notificationIdFor(String code, int? tank) {
    final normalizedTank = (tank ?? -1) + 2; // 0..6
    const codes = [
      'TANK_FULL',
      'TANK_LOW',
      'DAILY_SWITCH',
      'DAILY_NO_SOURCE',
      'DAILY_MANUAL_STOPPED',
      'RECYCLE_LOW_WAIT',
      'SENSOR_FAULT',
      'GARDEN_TIMEOUT',
      'ESTOP',
      'LINK_LOST_MANUAL',
    ];
    final idx = codes.indexOf(code);
    if (idx >= 0) {
      return 100 + idx * 10 + normalizedTank;
    }
    return 500 + (code.hashCode.abs() % 400);
  }

  /// Notification toggle per event code stored in SharedPreferences.
  /// `TANK_FULL` cannot be turned off. `CAL_DONE` never notifies.
  bool isNotificationEnabled(String code) {
    if (code == 'CAL_DONE') return false;
    if (code == 'TANK_FULL') return true;
    final p = _prefs;
    if (p == null) return true;
    return p.getBool('$prefsTogglePrefix$code') ?? true;
  }

  Future<bool> setNotificationEnabled(String code, bool enabled) async {
    if (code == 'TANK_FULL') {
      return false;
    }
    final p = _prefs ?? await SharedPreferences.getInstance();
    _prefs = p;
    await p.setBool('$prefsTogglePrefix$code', enabled);
    notifyListeners();
    return true;
  }

  Future<void> _reloadPrefsIfMultiIsolate() async {
    if (isForegroundServiceOwning) {
      try {
        final p = _prefs ?? await SharedPreferences.getInstance();
        _prefs = p;
        await p.reload();
      } catch (_) {}
    }
  }

  bool _canThisIsolatePost(bool fromBackgroundIsolate, bool forceNotify) {
    if (forceNotify) return true;
    if (!isForegroundServiceOwning) return true;
    return fromBackgroundIsolate;
  }

  /// Handle a single [DeviceEvent] pushed over WebSocket or synthetic fallback.
  /// Returns `true` if the event was newly added to `EventStore`.
  Future<bool> handleDeviceEvent(
    DeviceEvent event, {
    bool fromBackgroundIsolate = false,
    bool forceNotify = false,
  }) async {
    await init();
    await _reloadPrefsIfMultiIsolate();

    _lastEventReceived = event;

    // Cancel matching fallback watchdogs when real hardware event arrives
    if (event.tank != null && event.tank! >= 0 && event.tank! <= 2) {
      final tankIdx = event.tank!;
      if (event.code == 'TANK_FULL') {
        _fullFallbackTimers[tankIdx]?.cancel();
        _fullFallbackTimers.remove(tankIdx);
        if (_tankFullFallbackRaised[tankIdx] && event.id > 0) {
          _eventStore.markBoardEventSeen(event.boot, event.id);
          _tankFullEventRaised[tankIdx] = true;
          notifyListeners();
          return false;
        }
        _tankFullEventRaised[tankIdx] = true;
      } else if (event.code == 'TANK_LOW') {
        _lowFallbackTimers[tankIdx]?.cancel();
        _lowFallbackTimers.remove(tankIdx);
        if (_tankLowFallbackRaised[tankIdx] && event.id > 0) {
          _eventStore.markBoardEventSeen(event.boot, event.id);
          _tankLowEventRaised[tankIdx] = true;
          notifyListeners();
          return false;
        }
        _tankLowEventRaised[tankIdx] = true;
      }
    }

    // If this event already arrived in an active reconnect batch, don't double-notify
    if (_recentBatchKeys.remove(event.dedupeKey)) {
      notifyListeners();
      return false;
    }

    final added = _eventStore.addEvent(event);
    if (!added) {
      notifyListeners();
      return false;
    }

    if (event.code == 'CAL_DONE' || !isNotificationEnabled(event.code)) {
      notifyListeners();
      return true;
    }

    if (_canThisIsolatePost(fromBackgroundIsolate, forceNotify)) {
      await _postEventNotification(event);
    }

    notifyListeners();
    return true;
  }

  /// Processes missed events on reconnect.
  /// Stores ALL events in [EventStore]. If `> 3` unseen notifiable events exist,
  /// collapses them into a single `"While you were away: ..."` summary notification.
  Future<int> processFetchedEvents(
    List<DeviceEvent> fetchedEvents, {
    bool fromBackgroundIsolate = false,
  }) async {
    if (fetchedEvents.isEmpty) return 0;

    final sorted = List<DeviceEvent>.from(fetchedEvents)
      ..sort((a, b) {
        final byBoot = a.boot.compareTo(b.boot);
        if (byBoot != 0) return byBoot;
        final byId = a.id.compareTo(b.id);
        return byId != 0 ? byId : a.ts.compareTo(b.ts);
      });

    // Reserve keys synchronously before awaiting so concurrent stream deliveries don't duplicate
    for (final evt in sorted) {
      if (evt.id > 0) {
        _recentBatchKeys.add(evt.dedupeKey);
      }
    }

    await init();
    await _reloadPrefsIfMultiIsolate();
    if (isForegroundServiceOwning) {
      await _eventStore.reload();
    }

    final newlyAdded = <DeviceEvent>[];
    final toNotify = <DeviceEvent>[];

    for (final event in sorted) {
      if (_eventStore.addEvent(event)) {
        _lastEventReceived = event;
        newlyAdded.add(event);
        if (event.code != 'CAL_DONE' && isNotificationEnabled(event.code)) {
          toNotify.add(event);
        }
      }
    }

    if (toNotify.isNotEmpty && _canThisIsolatePost(fromBackgroundIsolate, false)) {
      if (toNotify.length > 3) {
        final titles = toNotify.take(2).map((e) => e.title).join(', ');
        final remaining = toNotify.length - 2;
        final summaryBody = '$titles (+$remaining more alerts)';
        await _showRawNotification(
          id: summaryNotificationId,
          title: 'While you were away: ${toNotify.length} new alerts',
          body: summaryBody,
          useTankChannel: true,
          payload: jsonEncode({
            'summary': true,
            'count': toNotify.length,
          }),
        );
      } else {
        for (final evt in toNotify) {
          await _postEventNotification(evt);
        }
      }
    }

    notifyListeners();
    return newlyAdded.length;
  }

  Future<void> _postEventNotification(DeviceEvent event) async {
    final bool useTankChannel = event.code == 'TANK_FULL' ||
        event.code == 'TANK_LOW' ||
        event.code == 'DAILY_SWITCH' ||
        event.code == 'DAILY_NO_SOURCE' ||
        event.code == 'DAILY_MANUAL_STOPPED' ||
        event.code == 'RECYCLE_LOW_WAIT' ||
        event.code == 'SENSOR_FAULT';

    final payload = jsonEncode({
      'boot': event.boot,
      'id': event.id,
      'code': event.code,
      'tank': event.tank,
      'v': event.v,
    });

    await _showRawNotification(
      id: notificationIdFor(event.code, event.tank),
      title: event.title,
      body: event.body,
      useTankChannel: useTankChannel,
      payload: payload,
    );
  }

  Future<bool> _showRawNotification({
    required int id,
    required String title,
    required String body,
    required bool useTankChannel,
    String? payload,
  }) async {
    await init();

    final channelId = useTankChannel
        ? NotificationChannels.tankAlertsId
        : NotificationChannels.systemAlertsId;
    final channelName = useTankChannel
        ? NotificationChannels.tankAlertsName
        : NotificationChannels.systemAlertsName;
    final channelDesc = useTankChannel
        ? NotificationChannels.tankAlertsDesc
        : NotificationChannels.systemAlertsDesc;
    final importance = useTankChannel ? Importance.max : Importance.high;
    const priority = Priority.high;

    try {
      await _pluginAdapter.showNotification(
        id: id,
        title: title,
        body: body,
        channelId: channelId,
        channelName: channelName,
        channelDescription: channelDesc,
        importance: importance,
        priority: priority,
        visibility: NotificationVisibility.public,
        payload: payload,
      );
      _lastNotificationPosted = '$title — $body';
      _lastNotificationTime = _clock();
      _lastNotificationError = null;
      notifyListeners();
      return true;
    } catch (e) {
      _lastNotificationError = e.toString();
      _lastNotificationTime = _clock();
      debugPrint('Notification show error: $e');
      notifyListeners();
      return false;
    }
  }

  /// Sends a local diagnostic test notification straight to the notification shade.
  Future<({bool ok, String? error})> sendLocalTestNotification() async {
    final ok = await _showRawNotification(
      id: localTestNotificationId,
      title: 'Smart Water Test Alert',
      body: 'Notification channel tank_alerts_v2 is active and working.',
      useTankChannel: true,
      payload: jsonEncode({'test': true}),
    );
    return (ok: ok, error: _lastNotificationError);
  }

  /// Injects a synthetic local event through the full EventStore + NotificationService pipeline.
  Future<bool> injectLocalTestEvent(DeviceEvent event) {
    return handleDeviceEvent(event, forceNotify: true);
  }

  /// Evaluates state updates to maintain re-arm latches and 3 s fallback
  /// on BOTH `state.full[]` and `state.lowf[]` transitions (`false -> true`).
  void onStateUpdate(
    DeviceState state, {
    bool fromBackgroundIsolate = false,
  }) {
    final levels = [state.ground, state.rain, state.recycle];
    final statuses = [
      state.groundStatus,
      state.rainStatus,
      state.recycleStatus,
    ];
    _evaluateTransitions(
      explicitFull: state.full,
      explicitLow: state.lowf,
      levels: levels,
      statuses: statuses,
      fromBackgroundIsolate: fromBackgroundIsolate,
    );
  }

  /// Defensive helper for callers passing raw state JSON maps directly.
  void onStateJson(Map<String, dynamic> json) {
    List<bool>? parseBoolArray(dynamic raw) {
      if (raw is List && raw.length >= 3) {
        return raw
            .take(3)
            .map((e) => e == true || e == 1 || e == 'true')
            .toList();
      }
      return null;
    }

    int? parseLvl(dynamic v) {
      if (v is num) {
        final i = v.toInt();
        return i < 0 ? null : i;
      }
      if (v is String) {
        final i = int.tryParse(v.trim());
        return (i == null || i < 0) ? null : i;
      }
      return null;
    }

    TankStatus parseStatus(dynamic v) {
      final s = v?.toString().toUpperCase().trim();
      if (s == 'UNCAL' || s == 'UNCALIBRATED') return TankStatus.uncal;
      if (s == 'FAULT') return TankStatus.fault;
      if (s == 'LOW') return TankStatus.low;
      if (s == 'FULL') return TankStatus.full;
      return TankStatus.ok;
    }

    _evaluateTransitions(
      explicitFull: parseBoolArray(json['full']),
      explicitLow: parseBoolArray(json['lowf']),
      levels: [parseLvl(json['g']), parseLvl(json['r']), parseLvl(json['c'])],
      statuses: [
        parseStatus(json['gs']),
        parseStatus(json['rs']),
        parseStatus(json['cs']),
      ],
      fromBackgroundIsolate: false,
    );
  }

  void _evaluateTransitions({
    required List<bool>? explicitFull,
    required List<bool>? explicitLow,
    required List<int?> levels,
    required List<TankStatus> statuses,
    required bool fromBackgroundIsolate,
  }) {
    for (int i = 0; i < 3; i++) {
      final bool isUncalOrFault =
          statuses[i] == TankStatus.uncal || statuses[i] == TankStatus.fault;
      final rawLevel = levels[i];
      final int? level =
          (!isUncalOrFault && rawLevel != null && rawLevel >= 0) ? rawLevel : null;

      // 1) FULL transition + 3s fallback
      final bool flagFull =
          !isUncalOrFault && explicitFull != null && i < explicitFull.length && explicitFull[i];

      final bool isFullNow;
      if (flagFull) {
        isFullNow = true;
      } else if (_lastFullState[i]) {
        isFullNow = level != null && level >= 85;
      } else {
        isFullNow = level != null && level >= 90;
      }

      if (!isFullNow) {
        _lastFullState[i] = false;
        _tankFullEventRaised[i] = false;
        _tankFullFallbackRaised[i] = false;
        _fullFallbackTimers[i]?.cancel();
        _fullFallbackTimers.remove(i);
      } else if (!_lastFullState[i]) {
        _lastFullState[i] = true;
        if (!_tankFullEventRaised[i]) {
          _fullFallbackTimers[i]?.cancel();
          _fullFallbackTimers[i] = Timer(fallbackDelay, () {
            _fullFallbackTimers.remove(i);
            if (!_tankFullEventRaised[i] && _canRaiseFallback('TANK_FULL', i)) {
              _tankFullEventRaised[i] = true;
              _tankFullFallbackRaised[i] = true;
              _recordFallback('TANK_FULL', i);
              final synthEvent = DeviceEvent(
                id: _nextFallbackId(),
                ts: _clock().millisecondsSinceEpoch ~/ 1000,
                code: 'TANK_FULL',
                tank: i,
                v: level ?? 90,
              );
              handleDeviceEvent(
                synthEvent,
                fromBackgroundIsolate: fromBackgroundIsolate,
              );
            }
          });
        }
      }

      // 2) LOW transition + 3s fallback
      final bool flagLow =
          !isUncalOrFault && explicitLow != null && i < explicitLow.length && explicitLow[i];

      final bool isLowNow;
      if (flagLow) {
        isLowNow = true;
      } else if (_lastLowState[i]) {
        isLowNow = level != null && level < 20;
      } else {
        isLowNow = level != null && level <= 10;
      }

      if (!isLowNow) {
        _lastLowState[i] = false;
        _tankLowEventRaised[i] = false;
        _tankLowFallbackRaised[i] = false;
        _lowFallbackTimers[i]?.cancel();
        _lowFallbackTimers.remove(i);
      } else if (!_lastLowState[i]) {
        _lastLowState[i] = true;
        if (!_tankLowEventRaised[i]) {
          _lowFallbackTimers[i]?.cancel();
          _lowFallbackTimers[i] = Timer(fallbackDelay, () {
            _lowFallbackTimers.remove(i);
            if (!_tankLowEventRaised[i] && _canRaiseFallback('TANK_LOW', i)) {
              _tankLowEventRaised[i] = true;
              _tankLowFallbackRaised[i] = true;
              _recordFallback('TANK_LOW', i);
              final synthEvent = DeviceEvent(
                id: _nextFallbackId(),
                ts: _clock().millisecondsSinceEpoch ~/ 1000,
                code: 'TANK_LOW',
                tank: i,
                v: level ?? 10,
              );
              handleDeviceEvent(
                synthEvent,
                fromBackgroundIsolate: fromBackgroundIsolate,
              );
            }
          });
        }
      }
    }
  }

  bool _canRaiseFallback(String code, int tank) {
    final key = '$code:$tank';
    final prev = _lastFallbackAt[key];
    if (prev == null) return true;
    return _clock().difference(prev) >= fallbackDedupWindow;
  }

  void _recordFallback(String code, int tank) {
    _lastFallbackAt['$code:$tank'] = _clock();
  }

  int _nextFallbackId() => _fallbackIdCounter--;

  @visibleForTesting
  void resetLatchState() {
    for (final timer in _fullFallbackTimers.values) {
      timer.cancel();
    }
    _fullFallbackTimers.clear();
    for (final timer in _lowFallbackTimers.values) {
      timer.cancel();
    }
    _lowFallbackTimers.clear();
    _lastFallbackAt.clear();
    _recentBatchKeys.clear();
    for (int i = 0; i < 3; i++) {
      _lastFullState[i] = false;
      _tankFullEventRaised[i] = false;
      _tankFullFallbackRaised[i] = false;
      _lastLowState[i] = false;
      _tankLowEventRaised[i] = false;
      _tankLowFallbackRaised[i] = false;
    }
  }

  @override
  void dispose() {
    for (final timer in _fullFallbackTimers.values) {
      timer.cancel();
    }
    _fullFallbackTimers.clear();
    for (final timer in _lowFallbackTimers.values) {
      timer.cancel();
    }
    _lowFallbackTimers.clear();
    super.dispose();
  }
}
