import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'connection_manager.dart';
import 'device_service.dart';
import 'time_sync.dart';

const String _envDeviceHost = String.fromEnvironment('DEVICE_HOST');

/// Thin transport abstraction over WebSocket so unit tests can inject fake sockets.
abstract class Esp32WsTransport {
  Stream<dynamic> get messages;
  void send(String payload);
  Future<void> close();
}

class _IoEsp32WsTransport implements Esp32WsTransport {
  final WebSocket _ws;

  _IoEsp32WsTransport(this._ws);

  @override
  Stream<dynamic> get messages => _ws;

  @override
  void send(String payload) {
    _ws.add(payload);
  }

  @override
  Future<void> close() async {
    try {
      await _ws.close();
    } catch (_) {}
  }
}

typedef Esp32WsConnector = Future<Esp32WsTransport> Function(Uri uri);

Future<Esp32WsTransport> defaultWsConnector(Uri uri) async {
  final ws = await WebSocket.connect(uri.toString())
      .timeout(const Duration(seconds: 3));
  return _IoEsp32WsTransport(ws);
}

class _PendingAck {
  final Completer<CmdResult> completer;
  final Timer timer;

  _PendingAck({required this.completer, required this.timer});
}

/// Real ESP32 SoftAP DeviceService using WebSocket (`ws://<ip>/ws`) + HTTP fallback.
class Esp32DeviceService implements DeviceService {
  static const String defaultIp = '192.168.4.1';
  static const String prefsIpKey = 'device_ip';
  static const String prefsLastSeenEventIdKey = 'smart_water_last_seen_event_id';
  static const String prefsLastBootKey = 'smart_water_last_boot';

  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final Esp32WsConnector _wsConnector;
  final TimeSync _timeSync;
  final DateTime Function() _clock;
  final Duration ackTimeout;

  final _stateController = StreamController<DeviceState>.broadcast();
  final _eventController = StreamController<DeviceEvent>.broadcast();
  final _eventBatchController = StreamController<List<DeviceEvent>>.broadcast(sync: true);
  final _connectionController = StreamController<ConnectionStatus>.broadcast();

  late final ConnectionManager _connectionManager;
  StreamSubscription<ConnectionStatus>? _connSub;

  Esp32WsTransport? _ws;
  StreamSubscription<dynamic>? _wsSub;

  String _host;
  DeviceState _state = const DeviceState();
  ConnectionStatus _connection = ConnectionStatus.disconnected;
  SharedPreferences? _prefs;
  int _lastBoot = 0;
  int _lastSeenEventId = 0;
  int _nextCmdId = 1;
  bool _disposed = false;

  Info? _latestInfo;
  Usage? _latestUsage;

  final Map<int, _PendingAck> _pendingAcks = {};

  Esp32DeviceService({
    String? host,
    http.Client? httpClient,
    Esp32WsConnector? wsConnector,
    WifiForceUsageFn? forceWifiUsage,
    this._prefs,
    DateTime Function()? clock,
    this.ackTimeout = const Duration(seconds: 3),
    Duration staleThreshold = ConnectionManager.defaultStaleThreshold,
    Duration disconnectThreshold = ConnectionManager.defaultDisconnectThreshold,
    Duration heartbeatInterval = ConnectionManager.defaultHeartbeatInterval,
    Duration httpPollInterval = ConnectionManager.defaultHttpPollInterval,
    Duration watchdogInterval = const Duration(seconds: 1),
    List<int> backoffSeconds = ConnectionManager.defaultBackoffSeconds,
    bool autoStart = true,
  })  : _host = _resolveInitialHost(host),
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null,
        _wsConnector = wsConnector ?? defaultWsConnector,
        _clock = clock ?? DateTime.now,
        _timeSync = TimeSync(
          client: httpClient,
          clock: clock ?? DateTime.now,
        ) {
    _connectionManager = ConnectionManager(
      connectWebSocket: _openWebSocket,
      pollHttpState: _pollHttpState,
      onConnectedSync: _onConnectedSync,
      sendHeartbeat: _sendHeartbeat,
      onWatchdogDisconnect: _closeWebSocketOnly,
      forceWifiUsage: forceWifiUsage,
      clock: _clock,
      staleThreshold: staleThreshold,
      disconnectThreshold: disconnectThreshold,
      heartbeatInterval: heartbeatInterval,
      httpPollInterval: httpPollInterval,
      watchdogInterval: watchdogInterval,
      backoffSeconds: backoffSeconds,
    );

    _connSub = _connectionManager.stream.listen(_handleConnectionStatus);

    if (autoStart) {
      unawaited(_initAndStart(explicitHost: host));
    }
  }

  static String _resolveInitialHost(String? explicitHost) {
    if (explicitHost != null && explicitHost.trim().isNotEmpty) {
      return explicitHost.trim();
    }
    if (kDebugMode && _envDeviceHost.trim().isNotEmpty) {
      return _envDeviceHost.trim();
    }
    return defaultIp;
  }

  Future<void> _initAndStart({String? explicitHost}) async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      _lastBoot = _prefs?.getInt(prefsLastBootKey) ?? 0;
      _lastSeenEventId = _prefs?.getInt(prefsLastSeenEventIdKey) ?? 0;

      if (explicitHost == null &&
          !(kDebugMode && _envDeviceHost.trim().isNotEmpty)) {
        final savedIp = _prefs?.getString(prefsIpKey)?.trim();
        if (savedIp != null && savedIp.isNotEmpty) {
          _host = savedIp;
        }
      }
    } catch (_) {}

    if (!_disposed) {
      _connectionManager.start();
    }
  }

  @override
  Stream<DeviceState> get state => _stateController.stream;

  @override
  Stream<DeviceState> get stream => _stateController.stream;

  @override
  DeviceState get currentState => _state;

  @override
  Stream<DeviceEvent> get events => _eventController.stream;

  @override
  Stream<List<DeviceEvent>> get eventBatches => _eventBatchController.stream;

  @override
  Stream<ConnectionStatus> get connection => _connectionController.stream;

  @override
  ConnectionStatus get currentConnection => _connection;

  String get host => _host;
  Info? get latestInfo => _latestInfo;
  Usage? get latestUsage => _latestUsage;
  int get lastSeenEventId => _lastSeenEventId;

  @visibleForTesting
  ConnectionManager get connectionManager => _connectionManager;

  void start() {
    if (_disposed) return;
    _connectionManager.start();
  }

  Future<void> setHost(String newHost) async {
    final trimmed = newHost.trim();
    if (trimmed.isEmpty || trimmed == _host) return;
    _host = trimmed;
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs?.setString(prefsIpKey, trimmed);
    } catch (_) {}
    await _closeWebSocketOnly();
    _connectionManager.reconnectNow();
  }

  void reconnect() {
    _connectionManager.reconnectNow();
  }

  void _handleConnectionStatus(ConnectionStatus next) {
    if (_disposed) return;
    _connection = next;
    _connectionController.add(next);

    if (next == ConnectionStatus.stale) {
      _state = _state.copyWith(
        connectionStatus: ConnectionStatus.stale,
        online: true,
      );
      _stateController.add(_state);
    } else if (next == ConnectionStatus.disconnected) {
      _state = _state.copyWith(
        connectionStatus: ConnectionStatus.disconnected,
        online: false,
      );
      _stateController.add(_state);
    }
  }

  Future<bool> _openWebSocket() async {
    await _closeWebSocketOnly();
    if (_disposed) return false;

    try {
      final ws = await _wsConnector(Uri.parse('ws://$_host/ws'));
      if (_disposed) {
        await ws.close();
        return false;
      }

      _ws = ws;
      _wsSub = ws.messages.listen(
        _handleIncomingPayload,
        onError: (_) {
          _closeWebSocketOnly();
          _connectionManager.notifyTransportLost();
        },
        onDone: () {
          _closeWebSocketOnly();
          _connectionManager.notifyTransportLost();
        },
        cancelOnError: true,
      );
      return true;
    } catch (_) {
      await _closeWebSocketOnly();
      return false;
    }
  }

  Future<void> _closeWebSocketOnly() async {
    final sub = _wsSub;
    _wsSub = null;
    await sub?.cancel();

    final ws = _ws;
    _ws = null;
    await ws?.close();
  }

  Future<bool> _pollHttpState() async {
    if (_disposed) return false;
    try {
      final response = await _httpClient
          .get(Uri.parse('http://$_host/api/state'))
          .timeout(const Duration(seconds: 2));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        _handleIncomingPayload(response.body);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _onConnectedSync() async {
    if (_disposed) return;
    await postTime();
    if (_disposed) return;
    try {
      _latestInfo = await fetchInfo();
    } catch (_) {}
    if (_disposed) return;
    try {
      _latestUsage = await fetchUsage();
    } catch (_) {}
    if (_disposed) return;
    try {
      final missed = await fetchEvents(_lastSeenEventId, boot: _lastBoot);
      final sorted = List<DeviceEvent>.from(missed)
        ..sort((a, b) {
          final byBoot = a.boot.compareTo(b.boot);
          return byBoot != 0 ? byBoot : a.id.compareTo(b.id);
        });
      final unseen = <DeviceEvent>[];
      for (final evt in sorted) {
        if (evt.boot != _lastBoot || evt.id > _lastSeenEventId) {
          unseen.add(evt);
        }
      }
      if (unseen.isNotEmpty && !_disposed) {
        _eventBatchController.add(unseen);
        for (final evt in unseen) {
          _recordSeenEvent(evt.boot, evt.id);
          if (!_disposed) {
            _eventController.add(evt);
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _sendHeartbeat() async {
    if (_disposed) return;
    final id = _nextCmdId++;
    final payload = jsonEncode({'id': id, 'cmd': 'hb', 'v': 1});
    if (_ws != null) {
      try {
        _ws!.send(payload);
        return;
      } catch (_) {}
    }
    try {
      await _httpClient
          .post(
            Uri.parse('http://$_host/api/cmd'),
            headers: const {'Content-Type': 'application/json'},
            body: payload,
          )
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  void _handleIncomingPayload(dynamic raw) {
    if (_disposed) return;
    try {
      final Map<String, dynamic> json;
      if (raw is Map<String, dynamic>) {
        json = raw;
      } else if (raw is Map) {
        json = Map<String, dynamic>.from(raw);
      } else {
        final decoded = jsonDecode(raw.toString());
        if (decoded is! Map) return;
        json = Map<String, dynamic>.from(decoded);
      }

      final type = json['t']?.toString();

      if (type == 'ack' ||
          (json.containsKey('ok') && json.containsKey('id') && type == null)) {
        final idRaw = json['id'];
        final id = idRaw is num ? idRaw.toInt() : int.tryParse('$idRaw');
        if (id != null && _pendingAcks.containsKey(id)) {
          final pending = _pendingAcks.remove(id)!;
          pending.timer.cancel();
          if (!pending.completer.isCompleted) {
            pending.completer.complete(CmdResult.fromJson(json));
          }
        }
        return;
      }

      if (type == 'event' || json.containsKey('code')) {
        final evt = parseDeviceEvent(json);
        _recordSeenEvent(evt.boot, evt.id);
        _eventController.add(evt);
        return;
      }

      if (type == 'state' ||
          json.containsKey('g') ||
          json.containsKey('dm') ||
          json.containsKey('cfg')) {
        final parsed = DeviceState.fromJson(
          json,
          connectionStatus: ConnectionStatus.connected,
          receivedAt: _clock(),
        );
        _state = parsed;
        _connectionManager.notifyStateReceived();
        _stateController.add(_state);
      }
    } catch (e) {
      debugPrint('[Esp32DeviceService] Ignored malformed message: $e');
    }
  }

  void _recordSeenEvent(int boot, int id) {
    if (id <= 0) return;
    if (boot > _lastBoot) {
      _lastBoot = boot;
      _lastSeenEventId = id;
      unawaited(_prefs?.setInt(prefsLastBootKey, boot));
      unawaited(_prefs?.setInt(prefsLastSeenEventIdKey, id));
    } else if (boot == _lastBoot && id > _lastSeenEventId) {
      _lastSeenEventId = id;
      unawaited(_prefs?.setInt(prefsLastSeenEventIdKey, id));
    }
  }

  Future<CmdResult> _sendCommand(String cmd, dynamic value) async {
    if (_disposed) {
      return const CmdResult.failure('DISPOSED');
    }

    final id = _nextCmdId++;
    final payload = jsonEncode({'id': id, 'cmd': cmd, 'v': value});
    final completer = Completer<CmdResult>();

    final timer = Timer(ackTimeout, () {
      final pending = _pendingAcks.remove(id);
      if (pending != null && !pending.completer.isCompleted) {
        pending.completer.complete(const CmdResult.failure('TIMEOUT'));
      }
    });

    _pendingAcks[id] = _PendingAck(completer: completer, timer: timer);

    if (_ws != null) {
      try {
        _ws!.send(payload);
        return await completer.future;
      } catch (_) {
        // Fall through to HTTP fallback if WS send threw
      }
    }

    // HTTP fallback (`POST /api/cmd`)
    try {
      final response = await _httpClient
          .post(
            Uri.parse('http://$_host/api/cmd'),
            headers: const {'Content-Type': 'application/json'},
            body: payload,
          )
          .timeout(ackTimeout);

      final pending = _pendingAcks.remove(id);
      pending?.timer.cancel();
      if (completer.isCompleted) {
        return await completer.future;
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          final res = CmdResult.fromJson(Map<String, dynamic>.from(decoded));
          completer.complete(res);
          return res;
        }
        const okRes = CmdResult.success();
        completer.complete(okRes);
        return okRes;
      }

      final errRes = CmdResult.failure('HTTP_${response.statusCode}');
      completer.complete(errRes);
      return errRes;
    } on TimeoutException {
      final pending = _pendingAcks.remove(id);
      pending?.timer.cancel();
      if (!completer.isCompleted) {
        completer.complete(const CmdResult.failure('TIMEOUT'));
      }
      return completer.future;
    } catch (_) {
      final pending = _pendingAcks.remove(id);
      pending?.timer.cancel();
      if (!completer.isCompleted) {
        completer.complete(const CmdResult.failure('OFFLINE'));
      }
      return completer.future;
    }
  }

  @override
  Future<CmdResult> setDailyMode(ChannelMode mode) {
    return _sendCommand('daily', mode.value);
  }

  @override
  Future<CmdResult> setDailyTank(TankId? tank) {
    if (tank == TankId.recycle) {
      return Future.value(const CmdResult.failure('RECYCLE_GARDEN_ONLY'));
    }
    return _sendCommand('dailytank', tank == null ? 0 : tank.contractValue);
  }

  @override
  Future<CmdResult> setGardenMode(ChannelMode mode) {
    return _sendCommand('garden', mode.value);
  }

  @override
  Future<CmdResult> setGardenPump(bool on) {
    return _sendCommand('gardenpump', on ? 1 : 0);
  }

  @override
  Future<CmdResult> setEstop(bool on) {
    return _sendCommand('estop', on ? 1 : 0);
  }

  @override
  Future<void> postTime() async {
    final ok = await _timeSync.sync(_host);
    if (ok && !_disposed && !_state.timeSynced) {
      _state = _state.copyWith(timeSynced: true);
      _stateController.add(_state);
    }
  }

  @override
  Future<List<DeviceEvent>> fetchEvents(int since, {int? boot}) async {
    try {
      final uri = (boot != null && boot > 0)
          ? Uri.parse('http://$_host/api/events?since=$since&boot=$boot')
          : Uri.parse('http://$_host/api/events?since=$since');
      final response = await _httpClient.get(uri).timeout(const Duration(seconds: 4));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return const [];
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return const [];
      final rawEvents = decoded['events'];
      if (rawEvents is! List) return const [];

      final parsed = <DeviceEvent>[];
      for (final item in rawEvents) {
        if (item is Map) {
          parsed.add(parseDeviceEvent(Map<String, dynamic>.from(item)));
        }
      }
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<Calibration> fetchCalibration() async {
    try {
      final response = await _httpClient
          .get(Uri.parse('http://$_host/api/cal'))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          final calObj = decoded['cal'] ?? decoded;
          return Calibration.fromJson(Map<String, dynamic>.from(calObj as Map));
        }
      }
    } catch (_) {}
    return const Calibration();
  }

  int _maskForTanks(Set<TankId> tanks) {
    int m = 0;
    if (tanks.contains(TankId.ground)) m |= 1;
    if (tanks.contains(TankId.rain)) m |= 2;
    if (tanks.contains(TankId.recycle)) m |= 4;
    return m;
  }

  Future<CalResult> _executeCalOp(Map<String, dynamic> payload) async {
    try {
      final response = await _httpClient
          .post(
            Uri.parse('http://$_host/api/cal'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 8));

      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return CalResult.fromJson(decoded);
      } else if (decoded is Map) {
        return CalResult.fromJson(Map<String, dynamic>.from(decoded));
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return const CalResult.success();
      }
      return CalResult.failure('HTTP_${response.statusCode}');
    } on TimeoutException {
      return const CalResult.failure('TIMEOUT');
    } catch (e) {
      return CalResult.failure(e.toString());
    }
  }

  @override
  Future<CalResult> tare(Set<TankId> tanks) =>
      _executeCalOp({'op': 'tare', 'mask': _maskForTanks(tanks)});

  @override
  Future<CalResult> captureFull(Set<TankId> tanks) =>
      _executeCalOp({'op': 'captureFull', 'mask': _maskForTanks(tanks)});

  @override
  Future<CalResult> setHeight(TankId tank, double heightCm) =>
      _executeCalOp({'op': 'setHeight', 'tank': tank.indexZeroBased, 'heightCm': heightCm});

  @override
  Future<CalResult> setCalibration(TankId tank, double emptyCm, double fullCm) =>
      _executeCalOp({'op': 'set', 'tank': tank.indexZeroBased, 'emptyCm': emptyCm, 'fullCm': fullCm});

  @override
  Future<CalResult> resetCalibration(Set<TankId> tanks) =>
      _executeCalOp({'op': 'reset', 'mask': _maskForTanks(tanks)});

  @override
  Future<CalResult> captureSoil(bool isDry) =>
      _executeCalOp({'op': isDry ? 'soilDry' : 'soilWet'});

  @override
  Future<Usage> fetchUsage() async {
    try {
      final response = await _httpClient
          .get(Uri.parse('http://$_host/api/usage'))
          .timeout(const Duration(seconds: 3));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return const Usage();
      }
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        final usage = Usage.fromJson(Map<String, dynamic>.from(decoded));
        _latestUsage = usage;
        return usage;
      }
      return const Usage();
    } catch (_) {
      return const Usage();
    }
  }

  @override
  Future<Info> fetchInfo() async {
    try {
      final response = await _httpClient
          .get(Uri.parse('http://$_host/api/info'))
          .timeout(const Duration(seconds: 3));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return const Info();
      }
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        final info = Info.fromJson(Map<String, dynamic>.from(decoded));
        _latestInfo = info;
        return info;
      }
      return const Info();
    } catch (_) {
      return const Info();
    }
  }

  @override
  Future<CmdResult> calibrate({
    int? tank,
    double? empty,
    double? full,
    int? soilDry,
    int? soilWet,
    String? capture,
  }) async {
    final body = <String, dynamic>{
      'tank': ?tank,
      'empty': ?empty,
      'full': ?full,
      'soilDry': ?soilDry,
      'soilWet': ?soilWet,
      'capture': ?capture,
    };

    try {
      final response = await _httpClient
          .post(
            Uri.parse('http://$_host/api/cal'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 3));

      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          final res = CmdResult.fromJson(Map<String, dynamic>.from(decoded));
          if (response.statusCode >= 200 && response.statusCode < 300) {
            return res;
          }
          return CmdResult.failure(
            res.errorCode.isNotEmpty
                ? res.errorCode
                : 'HTTP_${response.statusCode}',
          );
        }
      } catch (_) {}

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return const CmdResult.success();
      }
      return CmdResult.failure('HTTP_${response.statusCode}');
    } on TimeoutException {
      return const CmdResult.failure('TIMEOUT');
    } catch (_) {
      return const CmdResult.failure('OFFLINE');
    }
  }

  @override
  Future<CmdResult> sendNotifyTest({
    String code = 'TANK_FULL',
    int tank = 1,
    int? to,
    int? v,
    String? r,
  }) {
    return _sendCommand('notifytest', {
      'code': code,
      'tank': tank,
      'to': ?to,
      'v': ?v,
      'r': ?r,
    });
  }

  @override
  Stream<double?> liveDistance(TankId t) =>
      state.map((s) => s.distanceForTank(t));

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;

    for (final pending in _pendingAcks.values) {
      pending.timer.cancel();
      if (!pending.completer.isCompleted) {
        pending.completer.complete(const CmdResult.failure('DISPOSED'));
      }
    }
    _pendingAcks.clear();

    _connSub?.cancel();
    _wsSub?.cancel();
    unawaited(_ws?.close());
    _ws = null;
    _connectionManager.dispose();
    _timeSync.dispose();
    if (_ownsHttpClient) {
      _httpClient.close();
    }
    _stateController.close();
    _eventController.close();
    _eventBatchController.close();
    _connectionController.close();
  }
}
