import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/enums.dart';

/// Representation of an event emitted by the ESP32 hardware per Contract 2.5 & v1.1.
class DeviceEvent {
  final int boot; // boot counter
  final int id; // event ID (resets at 1 on every boot)
  final int ts; // Unix epoch seconds
  final int up; // uptime seconds
  final String code; // TANK_FULL, TANK_LOW, DAILY_SWITCH, DAILY_NO_SOURCE, DAILY_MANUAL_STOPPED, RECYCLE_LOW_WAIT, SENSOR_FAULT, GARDEN_TIMEOUT, ESTOP, LINK_LOST_MANUAL, CAL_DONE
  final int? tank; // 0: Ground, 1: Rain, 2: Recycle, 3: Soil, -1: none
  final int? to; // Target tank for DAILY_SWITCH (0..2), or -1
  final int? v; // level % or value
  final String r; // reason: LOW, FAULT, RECOVERED, TEST, etc.
  final bool isRead;

  const DeviceEvent({
    this.boot = 0,
    required this.id,
    required this.ts,
    this.up = 0,
    required this.code,
    this.tank,
    this.to,
    this.v,
    this.r = '',
    this.isRead = false,
  });

  /// Deduplication key per Contract v1.1 (boot:id for hardware events, synthetic:id for app fallbacks).
  String get dedupeKey => id < 0 ? 'synthetic:$id' : '$boot:$id';

  DateTime get timestamp => DateTime.fromMillisecondsSinceEpoch(ts * 1000);

  /// Resolves the matching [TankId] for tank events (0..2), or null for Soil (3) / system events.
  TankId? get tankId => TankId.fromEventTankIndex(tank);
  TankId? get toTankId => TankId.fromEventTankIndex(to);

  String get tankName {
    switch (tank) {
      case 0:
        return 'Ground';
      case 1:
        return 'Rain';
      case 2:
        return 'Recycle';
      case 3:
        return 'Soil';
      default:
        return '';
    }
  }

  String get toTankName {
    switch (to) {
      case 0:
        return 'Ground';
      case 1:
        return 'Rain';
      case 2:
        return 'Recycle';
      default:
        return '';
    }
  }

  String get title {
    switch (code) {
      case 'TANK_FULL':
        final t = tankName;
        return t.isNotEmpty ? '$t tank is full' : 'Tank is full';
      case 'TANK_LOW':
        final t = tankName;
        return t.isNotEmpty ? '$t tank is low' : 'Tank is low';
      case 'DAILY_SWITCH':
        if (r.toUpperCase() == 'RECOVERED') {
          return 'Daily supply back on ${toTankName.isNotEmpty ? toTankName : "Ground"}';
        }
        return 'Daily supply switched to ${toTankName.isNotEmpty ? toTankName : "Rain"}';
      case 'DAILY_NO_SOURCE':
        return 'No water for daily supply';
      case 'DAILY_MANUAL_STOPPED':
        final t = tankName;
        return t.isNotEmpty ? '$t pump stopped' : 'Daily pump stopped';
      case 'RECYCLE_LOW_WAIT':
        return 'Garden is waiting';
      case 'SENSOR_FAULT':
        if (tank == 3) return 'Sensor fault (Soil)';
        final t = tankName;
        return t.isNotEmpty ? 'Sensor fault ($t)' : 'Sensor fault detected';
      case 'GARDEN_TIMEOUT':
        return 'Garden run timeout';
      case 'ESTOP':
        return 'Emergency stop active';
      case 'LINK_LOST_MANUAL':
        return 'Manual channel turned off';
      case 'CAL_DONE':
        return 'Calibration complete';
      default:
        return code.replaceAll('_', ' ');
    }
  }

  String get body {
    switch (code) {
      case 'TANK_FULL':
        return 'Level ${v ?? 90}%. Stop filling to avoid overflow.';
      case 'TANK_LOW':
        return 'Level ${v ?? 0}%. Refill soon.';
      case 'DAILY_SWITCH':
        final reason = r.toUpperCase();
        if (reason == 'LOW') {
          return '${tankName.isNotEmpty ? tankName : "Ground"} tank is low (${v ?? 10}%). ${toTankName.isNotEmpty ? toTankName : "Rain"} is now supplying.';
        } else if (reason == 'FAULT') {
          return '${tankName.isNotEmpty ? tankName : "Ground"} sensor fault. ${toTankName.isNotEmpty ? toTankName : "Rain"} is now supplying.';
        } else if (reason == 'RECOVERED') {
          return '${tankName.isNotEmpty ? tankName : "Ground"} recovered above 20%.';
        }
        return 'Daily supply switched from $tankName to $toTankName.';
      case 'DAILY_NO_SOURCE':
        return 'Ground and Rain tanks are both low.';
      case 'DAILY_MANUAL_STOPPED':
        return 'Selected tank is low. Choose another tank.';
      case 'RECYCLE_LOW_WAIT':
        return 'Recycle tank is low.';
      case 'SENSOR_FAULT':
        return 'Check sensor wiring.';
      case 'GARDEN_TIMEOUT':
        return '10 minute watering limit reached. Cooldown started.';
      case 'ESTOP':
        return 'Emergency stop latched. All pumps stopped.';
      case 'LINK_LOST_MANUAL':
        return 'Heartbeat lost for 30 s. Manual channel switched off.';
      case 'CAL_DONE':
        return 'Calibration stored in NVS.';
      default:
        return v != null ? 'Value: $v' : 'System event received.';
    }
  }

  String get relativeTime {
    final now = DateTime.now();
    final eventTime = timestamp;
    final diff = now.difference(eventTime);

    if (diff.inSeconds < 45) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${eventTime.day}/${eventTime.month}/${eventTime.year}';
  }

  DeviceEvent copyWith({
    int? boot,
    int? id,
    int? ts,
    int? up,
    String? code,
    int? tank,
    int? to,
    int? v,
    String? r,
    bool? isRead,
  }) {
    return DeviceEvent(
      boot: boot ?? this.boot,
      id: id ?? this.id,
      ts: ts ?? this.ts,
      up: up ?? this.up,
      code: code ?? this.code,
      tank: tank ?? this.tank,
      to: to ?? this.to,
      v: v ?? this.v,
      r: r ?? this.r,
      isRead: isRead ?? this.isRead,
    );
  }

  static int? _parseInt(dynamic val) {
    if (val is num) return val.toInt();
    if (val is String) return int.tryParse(val.trim());
    return null;
  }

  static bool _parseBool(dynamic val) {
    if (val is bool) return val;
    if (val is num) return val != 0;
    if (val is String) return val.toLowerCase() == 'true' || val == '1';
    return false;
  }

  factory DeviceEvent.fromJson(Map<String, dynamic> json) {
    return DeviceEvent(
      boot: _parseInt(json['boot']) ?? 0,
      id: _parseInt(json['id']) ?? 0,
      ts: _parseInt(json['ts']) ??
          (DateTime.now().millisecondsSinceEpoch ~/ 1000),
      up: _parseInt(json['up']) ?? 0,
      code: json['code']?.toString() ?? 'UNKNOWN',
      tank: _parseInt(json['tank']),
      to: _parseInt(json['to']),
      v: _parseInt(json['v'] ?? json['value']),
      r: json['r']?.toString() ?? '',
      isRead: _parseBool(json['isRead']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'boot': boot,
      'id': id,
      'ts': ts,
      'up': up,
      'code': code,
      if (tank != null) 'tank': tank,
      if (to != null) 'to': to,
      if (v != null) 'v': v,
      'r': r,
      'isRead': isRead,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeviceEvent &&
          runtimeType == other.runtimeType &&
          dedupeKey == other.dedupeKey;

  @override
  int get hashCode => dedupeKey.hashCode;
}

/// In-memory and persisted store for up to 50 device events and unread badge count.
class EventStore extends ChangeNotifier {
  static const int maxEvents = 50;
  static const String prefsEventsKey = 'smart_water_stored_events';
  static const String prefsLastSeenIdKey = 'smart_water_last_seen_event_id';
  static const String prefsLastBootKey = 'smart_water_last_boot';

  static EventStore? _instance;
  static EventStore get instance => _instance ??= EventStore();

  @visibleForTesting
  static void resetInstance([EventStore? custom]) {
    _instance?.dispose();
    _instance = custom;
  }

  final List<DeviceEvent> _events = [];
  final Set<String> _seenKeys = {};
  int _lastBoot = 0;
  int _lastSeenId = 0;
  SharedPreferences? _prefs;
  Future<void> _pendingSave = Future.value();

  EventStore({SharedPreferences? prefs}) {
    if (prefs != null) {
      _prefs = prefs;
      _loadFromPrefs();
    }
  }

  /// Initialize store and load persisted events, lastBoot and lastSeenId from SharedPreferences.
  Future<void> init([SharedPreferences? prefs]) async {
    _prefs = prefs ?? await SharedPreferences.getInstance();
    _loadFromPrefs();
  }

  /// Reloads SharedPreferences from disk (essential for multi-isolate sync).
  Future<void> reload() async {
    final p = _prefs ?? await SharedPreferences.getInstance();
    _prefs = p;
    try {
      await p.reload();
    } catch (_) {}
    _loadFromPrefs();
  }

  void _loadFromPrefs() {
    final p = _prefs;
    if (p == null) return;

    _lastBoot = p.getInt(prefsLastBootKey) ?? 0;
    _lastSeenId = p.getInt(prefsLastSeenIdKey) ?? 0;
    _seenKeys.clear();
    if (_lastSeenId > 0) {
      _seenKeys.add('$_lastBoot:$_lastSeenId');
    }

    final rawJson = p.getString(prefsEventsKey);
    if (rawJson != null && rawJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is List) {
          _events.clear();
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final evt = DeviceEvent.fromJson(item);
              _events.add(evt);
              _seenKeys.add(evt.dedupeKey);
            } else if (item is Map) {
              final evt = DeviceEvent.fromJson(Map<String, dynamic>.from(item));
              _events.add(evt);
              _seenKeys.add(evt.dedupeKey);
            }
          }
          if (_events.length > maxEvents) {
            _events.removeRange(maxEvents, _events.length);
          }
        }
      } catch (e) {
        debugPrint('Error loading events from preferences: $e');
      }
    }
    notifyListeners();
  }

  /// Waits for any in-flight SharedPreferences persistence to complete.
  Future<void> flush() => _pendingSave;

  void _scheduleSave() {
    _pendingSave = _pendingSave.then((_) => _saveToPrefs());
  }

  Future<void> _saveToPrefs() async {
    final p = _prefs;
    if (p == null) return;

    try {
      final jsonList = _events.map((e) => e.toJson()).toList();
      final encoded = jsonEncode(jsonList);
      await Future.wait([
        p.setInt(prefsLastBootKey, _lastBoot),
        p.setInt(prefsLastSeenIdKey, _lastSeenId),
        p.setString(prefsEventsKey, encoded),
      ]);
    } catch (e) {
      debugPrint('Error saving events to preferences: $e');
    }
  }

  List<DeviceEvent> get events => List.unmodifiable(_events);

  int get unreadCount => _events.where((e) => !e.isRead).length;

  int get lastBoot => _lastBoot;
  int get lastSeenId => _lastSeenId;

  /// Adds a new event to the store.
  /// Deduplicates by event dedupeKey (boot:id): returns true if added, false if duplicate.
  bool addEvent(DeviceEvent event) {
    if (_seenKeys.contains(event.dedupeKey)) {
      return false; // Collapsed duplicate!
    }

    _seenKeys.add(event.dedupeKey);
    if (event.id > 0) {
      if (event.boot > _lastBoot) {
        _lastBoot = event.boot;
        _lastSeenId = event.id;
      } else if (event.boot == _lastBoot && event.id > _lastSeenId) {
        _lastSeenId = event.id;
      }
    }

    _events.insert(0, event);

    // Maintain max 50 events ring buffer
    if (_events.length > maxEvents) {
      final removed = _events.removeLast();
      _seenKeys.add(removed.dedupeKey);
    }

    _scheduleSave();
    notifyListeners();
    return true;
  }

  /// Marks a real board event ID as seen and advances [lastBoot]/[lastSeenId].
  void markBoardEventSeen(int boot, int eventId) {
    if (eventId <= 0) return;
    final key = '$boot:$eventId';
    _seenKeys.add(key);
    if (boot > _lastBoot) {
      _lastBoot = boot;
      _lastSeenId = eventId;
      _scheduleSave();
    } else if (boot == _lastBoot && eventId > _lastSeenId) {
      _lastSeenId = eventId;
      _scheduleSave();
    }
  }

  /// Processes a batch of events (e.g. from fetchEvents(boot, lastSeenId) on reconnect).
  /// Processes events in ascending order of ID and collapses any duplicates.
  int processEvents(List<DeviceEvent> newEvents) {
    if (newEvents.isEmpty) return 0;

    final sorted = List<DeviceEvent>.from(newEvents)
      ..sort((a, b) {
        final byBoot = a.boot.compareTo(b.boot);
        if (byBoot != 0) return byBoot;
        final byId = a.id.compareTo(b.id);
        return byId != 0 ? byId : a.ts.compareTo(b.ts);
      });

    int addedCount = 0;
    for (final event in sorted) {
      if (addEvent(event)) {
        addedCount++;
      }
    }
    return addedCount;
  }

  /// Mark all stored events as read and reset unread count.
  void markAllRead() {
    bool changed = false;
    for (int i = 0; i < _events.length; i++) {
      if (!_events[i].isRead) {
        _events[i] = _events[i].copyWith(isRead: true);
        changed = true;
      }
    }

    if (changed) {
      _scheduleSave();
      notifyListeners();
    }
  }

  /// Mark a single event as read by its dedupeKey or ID.
  void markAsRead(dynamic eventIdentifier) {
    int index = -1;
    if (eventIdentifier is String) {
      index = _events.indexWhere((e) => e.dedupeKey == eventIdentifier);
    } else if (eventIdentifier is int) {
      index = _events.indexWhere((e) => e.id == eventIdentifier);
    }
    if (index != -1 && !_events[index].isRead) {
      _events[index] = _events[index].copyWith(isRead: true);
      _scheduleSave();
      notifyListeners();
    }
  }

  /// Clear all stored events (keeps [lastBoot] & [lastSeenId] so past events are not re-fetched).
  void clear() {
    _events.clear();
    _scheduleSave();
    notifyListeners();
  }
}
