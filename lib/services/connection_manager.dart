import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:wifi_iot/wifi_iot.dart';
import '../models/enums.dart';

typedef WifiForceUsageFn = Future<void> Function(bool enabled);

Future<void> defaultForceWifiUsage(bool enabled) async {
  if (kIsWeb) return;
  try {
    if (Platform.isAndroid) {
      await WiFiForIoTPlugin.forceWifiUsage(enabled);
    }
  } catch (e) {
    debugPrint('[ConnectionManager] forceWifiUsage($enabled) ignored: $e');
  }
}

/// Manages WebSocket/HTTP transport lifecycle, reconnect back-off, stale/disconnected
/// watchdog timers, 5 s heartbeats, and Android Wi-Fi binding per contract 2.8.
class ConnectionManager {
  static const List<int> defaultBackoffSeconds = [2, 4, 8, 10];
  static const Duration defaultStaleThreshold = Duration(seconds: 5);
  static const Duration defaultDisconnectThreshold = Duration(seconds: 15);
  static const Duration defaultHeartbeatInterval = Duration(seconds: 5);
  static const Duration defaultHttpPollInterval = Duration(seconds: 2);

  final Future<bool> Function() _connectWebSocket;
  final Future<bool> Function() _pollHttpState;
  final Future<void> Function() _onConnectedSync;
  final Future<void> Function() _sendHeartbeat;
  final void Function()? _onWatchdogDisconnect;
  final WifiForceUsageFn _forceWifiUsage;
  final DateTime Function() _clock;

  final Duration staleThreshold;
  final Duration disconnectThreshold;
  final Duration heartbeatInterval;
  final Duration httpPollInterval;
  final Duration watchdogInterval;
  final List<int> backoffSeconds;

  final _statusController = StreamController<ConnectionStatus>.broadcast();
  ConnectionStatus _status = ConnectionStatus.disconnected;

  Timer? _watchdogTimer;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;
  Timer? _httpPollTimer;

  DateTime? _lastStateAt;
  int _backoffIndex = 0;
  bool _wsActive = false;
  bool _running = false;
  bool _disposed = false;
  bool _connectingInFlight = false;
  bool _syncRanForSession = false;
  bool _wifiForced = false;

  ConnectionManager({
    required this._connectWebSocket,
    required this._pollHttpState,
    required this._onConnectedSync,
    required this._sendHeartbeat,
    this._onWatchdogDisconnect,
    WifiForceUsageFn? forceWifiUsage,
    DateTime Function()? clock,
    this.staleThreshold = defaultStaleThreshold,
    this.disconnectThreshold = defaultDisconnectThreshold,
    this.heartbeatInterval = defaultHeartbeatInterval,
    this.httpPollInterval = defaultHttpPollInterval,
    this.watchdogInterval = const Duration(seconds: 1),
    this.backoffSeconds = defaultBackoffSeconds,
  })  : _forceWifiUsage = forceWifiUsage ?? defaultForceWifiUsage,
        _clock = clock ?? DateTime.now;

  Stream<ConnectionStatus> get stream => _statusController.stream;
  ConnectionStatus get status => _status;
  bool get isWebSocketActive => _wsActive;
  bool get isHttpFallbackActive => _httpPollTimer?.isActive ?? false;
  DateTime? get lastStateAt => _lastStateAt;
  int get currentBackoffSeconds =>
      backoffSeconds[math.min(_backoffIndex, backoffSeconds.length - 1)];

  void start() {
    if (_disposed || _running) return;
    _running = true;
    _backoffIndex = 0;
    _startWatchdog();
    _attemptConnect();
  }

  void stop() {
    _running = false;
    _wsActive = false;
    _syncRanForSession = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _stopHeartbeat();
    _stopHttpPolling();
    _setWifiForced(false);
    _setStatus(ConnectionStatus.disconnected);
  }

  void reconnectNow() {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _backoffIndex = 0;
    _syncRanForSession = false;
    if (!_running) {
      _running = true;
      _startWatchdog();
    }
    _attemptConnect();
  }

  Future<void> _setWifiForced(bool enabled) async {
    if (_wifiForced == enabled) return;
    _wifiForced = enabled;
    await _forceWifiUsage(enabled);
  }

  void _setStatus(ConnectionStatus next) {
    if (_disposed || _status == next) return;
    _status = next;
    _statusController.add(next);
  }

  void _startWatchdog() {
    _watchdogTimer?.cancel();
    _watchdogTimer = Timer.periodic(watchdogInterval, (_) {
      checkWatchdog();
    });
  }

  /// Evaluates elapsed time since the last state message (`5 s` stale, `15 s` disconnected).
  @visibleForTesting
  void checkWatchdog() {
    if (_disposed || !_running) return;
    final last = _lastStateAt;
    if (last == null) return;

    final age = _clock().difference(last);
    if (age >= disconnectThreshold) {
      if (_status != ConnectionStatus.disconnected) {
        _wsActive = false;
        _syncRanForSession = false;
        _stopHeartbeat();
        _onWatchdogDisconnect?.call();
        _setWifiForced(false);
        _setStatus(ConnectionStatus.disconnected);
        _scheduleReconnect();
      }
    } else if (age >= staleThreshold) {
      if (_status == ConnectionStatus.connected) {
        _setStatus(ConnectionStatus.stale);
      }
    }
  }

  Future<void> _attemptConnect() async {
    if (_disposed || !_running || _connectingInFlight) return;
    _connectingInFlight = true;

    try {
      if (_status == ConnectionStatus.disconnected) {
        _setStatus(ConnectionStatus.connecting);
      }
      await _setWifiForced(true);

      final wsOk = await _connectWebSocket();
      if (_disposed || !_running) return;

      if (wsOk) {
        _wsActive = true;
        _backoffIndex = 0;
        _stopHttpPolling();
        _lastStateAt ??= _clock();
        _setStatus(ConnectionStatus.connected);
        _startHeartbeat();
        if (!_syncRanForSession) {
          _syncRanForSession = true;
          unawaited(_onConnectedSync());
        }
      } else {
        await _handleWsFailure();
      }
    } catch (_) {
      if (!_disposed && _running) {
        await _handleWsFailure();
      }
    } finally {
      _connectingInFlight = false;
    }
  }

  /// Called by transport when the WebSocket drops or encounters an error.
  void notifyTransportLost() {
    if (_disposed || !_running) return;
    _wsActive = false;
    unawaited(_handleWsFailure());
  }

  /// Called by transport whenever a valid state payload arrives (WS or HTTP).
  void notifyStateReceived() {
    if (_disposed || !_running) return;
    final wasOffline = _status == ConnectionStatus.disconnected ||
        _status == ConnectionStatus.connecting;
    _lastStateAt = _clock();
    _setStatus(ConnectionStatus.connected);
    if (wasOffline) {
      unawaited(_setWifiForced(true));
      _startHeartbeat();
      if (!_syncRanForSession) {
        _syncRanForSession = true;
        unawaited(_onConnectedSync());
      }
    }
  }

  /// Alias for test and backward compatibility.
  void recordStateReceived() => notifyStateReceived();

  Future<void> _handleWsFailure() async {
    if (_disposed || !_running) return;
    _wsActive = false;

    // Immediately try HTTP fallback if not already polling
    if (_httpPollTimer == null || !_httpPollTimer!.isActive) {
      _startHttpPolling();
      final httpOk = await _pollHttpState();
      if (!httpOk && _lastStateAt == null && _status == ConnectionStatus.connecting) {
        await _setWifiForced(false);
        _setStatus(ConnectionStatus.disconnected);
      }
    }

    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed || !_running) return;
    if (_reconnectTimer != null && _reconnectTimer!.isActive) return;

    final delaySec =
        backoffSeconds[math.min(_backoffIndex, backoffSeconds.length - 1)];
    if (_backoffIndex < backoffSeconds.length - 1) {
      _backoffIndex++;
    }

    _reconnectTimer = Timer(Duration(seconds: delaySec), () {
      _reconnectTimer = null;
      if (_running && !_disposed && !_wsActive) {
        _attemptConnect();
      }
    });
  }

  void _startHeartbeat() {
    if (_heartbeatTimer != null && _heartbeatTimer!.isActive) return;
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      if (_disposed || !_running) return;
      if (_status == ConnectionStatus.connected ||
          _status == ConnectionStatus.stale) {
        unawaited(_sendHeartbeat());
      }
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  void _startHttpPolling() {
    if (_httpPollTimer != null && _httpPollTimer!.isActive) return;
    _httpPollTimer = Timer.periodic(httpPollInterval, (_) {
      if (_disposed || !_running || _wsActive) {
        _stopHttpPolling();
        return;
      }
      unawaited(_pollHttpState());
    });
  }

  void _stopHttpPolling() {
    _httpPollTimer?.cancel();
    _httpPollTimer = null;
  }

  void dispose() {
    _disposed = true;
    stop();
    _statusController.close();
  }
}
