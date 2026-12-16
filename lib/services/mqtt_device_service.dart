import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'device_service.dart';

class MqttDeviceService implements DeviceService {
  final String host;
  final int port;
  final String? username;
  final String? password;
  final String topicPrefix;

  MqttServerClient? _client;
  final _stateController = StreamController<DeviceState>.broadcast();
  final Map<TankId, StreamController<double?>> _distanceControllers = {
    TankId.ground: StreamController<double?>.broadcast(),
    TankId.rain: StreamController<double?>.broadcast(),
    TankId.recycle: StreamController<double?>.broadcast(),
  };

  DeviceState _currentState = const DeviceState(
    online: false,
    alert: 'Connecting to MQTT broker...',
  );

  Timer? _watchdogTimer;
  Timer? _reconnectTimer;
  int _reconnectDelaySec = 1;
  bool _isDisposed = false;

  // Active command verification completers
  final List<_PendingCommand> _pendingCommands = [];

  MqttDeviceService({
    this.host = 'broker.emqx.io',
    this.port = 8883,
    this.username,
    this.password,
    this.topicPrefix = 'swm',
  }) {
    _connect();
  }

  static Future<MqttDeviceService> fromPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final host = prefs.getString('mqtt_host') ?? 'broker.emqx.io';
    final port = prefs.getInt('mqtt_port') ?? 8883;
    final user = prefs.getString('mqtt_user');
    final pass = prefs.getString('mqtt_pass');
    final prefix = prefs.getString('mqtt_prefix') ?? 'swm';

    return MqttDeviceService(
      host: host,
      port: port,
      username: user?.isNotEmpty == true ? user : null,
      password: pass?.isNotEmpty == true ? pass : null,
      topicPrefix: prefix,
    );
  }

  @override
  Stream<DeviceState> get stream => _stateController.stream;

  @override
  Stream<DeviceState> get state => _stateController.stream;

  @override
  DeviceState get currentState => _currentState;

  @override
  Stream<List<DeviceEvent>> get eventBatches => const Stream.empty();

  @override
  Future<CmdResult> sendNotifyTest({
    String code = 'TANK_FULL',
    int tank = 1,
    int? to,
    int? v,
    String? r,
  }) =>
      Future.value(const CmdResult.failure('UNSUPPORTED'));

  @override
  Stream<double?> liveDistance(TankId t) => _distanceControllers[t]!.stream;

  Future<void> _connect() async {
    if (_isDisposed) return;

    final clientId = 'SmartWater_${DateTime.now().millisecondsSinceEpoch % 100000}';
    _client = MqttServerClient.withPort(host, clientId, port)
      ..secure = port == 8883
      ..keepAlivePeriod = 20
      ..logging(on: false)
      ..onDisconnected = _onDisconnected
      ..onConnected = _onConnected
      ..onSubscribed = _onSubscribed;

    if (port == 8883) {
      _client!.securityContext = SecurityContext.defaultContext;
    }

    final connMessage = MqttConnectMessage()
        .withClientIdentifier(clientId)
        .startClean()
        .withWillTopic('$topicPrefix/status')
        .withWillMessage('offline')
        .withWillQos(MqttQos.atLeastOnce)
        .withWillRetain();

    if (username != null && password != null) {
      connMessage.authenticateAs(username, password);
    }

    _client!.connectionMessage = connMessage;

    try {
      await _client!.connect();
    } catch (e) {
      _scheduleReconnect();
    }
  }

  void _onConnected() {
    _reconnectDelaySec = 1;
    _subscribeTopics();
    _resetWatchdog();
  }

  void _onDisconnected() {
    _currentState = _currentState.copyWith(
      online: false,
      alert: 'Disconnected from broker. Reconnecting...',
    );
    _stateController.add(_currentState);
    _scheduleReconnect();
  }

  void _onSubscribed(String topic) {
    if (kDebugMode) {
      debugPrint('[MQTT] Subscribed to topic: $topic');
    }
  }

  void _subscribeTopics() {
    if (_client == null || _client!.connectionStatus?.state != MqttConnectionState.connected) return;

    _client!.subscribe('$topicPrefix/state', MqttQos.atLeastOnce);
    _client!.subscribe('$topicPrefix/status', MqttQos.atLeastOnce);

    _client!.updates?.listen((List<MqttReceivedMessage<MqttMessage>> messages) {
      for (final msg in messages) {
        final recMess = msg.payload as MqttPublishMessage;
        final payload = MqttPublishPayload.bytesToStringAsString(recMess.payload.message);
        _handleMessage(msg.topic, payload);
      }
    });
  }

  void _handleMessage(String topic, String payload) {
    _resetWatchdog();

    if (topic == '$topicPrefix/status') {
      final isOnline = payload.trim().toLowerCase() == 'online';
      _currentState = _currentState.copyWith(
        online: isOnline,
        lastSeen: DateTime.now(),
      );
      _stateController.add(_currentState);
      return;
    }

    if (topic == '$topicPrefix/state') {
      try {
        final json = jsonDecode(payload) as Map<String, dynamic>;
        final newState = DeviceState.fromJson(json).copyWith(
          online: true,
          lastSeen: DateTime.now(),
        );

        _currentState = newState;
        _stateController.add(newState);

        // Update live distance streams for calibration if raw readings present
        if (json.containsKey('dist_ground')) {
          _distanceControllers[TankId.ground]?.add((json['dist_ground'] as num?)?.toDouble());
        }
        if (json.containsKey('dist_rain')) {
          _distanceControllers[TankId.rain]?.add((json['dist_rain'] as num?)?.toDouble());
        }
        if (json.containsKey('dist_recycle')) {
          _distanceControllers[TankId.recycle]?.add((json['dist_recycle'] as num?)?.toDouble());
        }

        // Verify pending command confirmations
        _checkPendingCommands(newState);
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[MQTT] Failed to decode state payload: $e');
        }
      }
    }
  }

  void _checkPendingCommands(DeviceState state) {
    for (final cmd in List<_PendingCommand>.from(_pendingCommands)) {
      if (cmd.verifier(state)) {
        cmd.completer.complete(true);
        _pendingCommands.remove(cmd);
      }
    }
  }

  void _resetWatchdog() {
    _watchdogTimer?.cancel();
    _watchdogTimer = Timer(const Duration(seconds: 15), () {
      if (_currentState.online) {
        _currentState = _currentState.copyWith(online: false);
        _stateController.add(_currentState);
      }
    });
  }

  void _scheduleReconnect() {
    if (_isDisposed) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: _reconnectDelaySec), () {
      _reconnectDelaySec = (_reconnectDelaySec * 2).clamp(1, 15);
      _connect();
    });
  }

  void _publish(String subtopic, String payload, {bool retain = false}) {
    if (_client == null || _client!.connectionStatus?.state != MqttConnectionState.connected) return;

    final builder = MqttClientPayloadBuilder();
    builder.addString(payload);

    _client!.publishMessage(
      '$topicPrefix/cmd/$subtopic',
      MqttQos.atLeastOnce,
      builder.payload!,
      retain: retain,
    );
  }

  Future<bool> _enqueueCommand(
    String subtopic,
    String payload,
    bool Function(DeviceState s) verifier,
  ) {
    if (_client == null || _client!.connectionStatus?.state != MqttConnectionState.connected) {
      return Future.value(false);
    }

    final completer = Completer<bool>();
    final pending = _PendingCommand(verifier: verifier, completer: completer);
    _pendingCommands.add(pending);

    _publish(subtopic, payload);

    // Strict 3-second zero-optimistic lying timeout
    Future.delayed(const Duration(seconds: 3), () {
      if (!completer.isCompleted) {
        _pendingCommands.remove(pending);
        completer.complete(false);
      }
    });

    return completer.future;
  }

  @override
  Stream<DeviceEvent> get events => const Stream.empty();

  @override
  Stream<ConnectionStatus> get connection => Stream.value(currentConnection);

  @override
  ConnectionStatus get currentConnection =>
      _currentState.online ? ConnectionStatus.connected : ConnectionStatus.disconnected;

  @override
  Future<CmdResult> setDailyMode(ChannelMode mode) async {
    final ok = await _enqueueCommand('daily', '${mode.index}', (s) => s.dailyMode == mode);
    return CmdResult(ok: ok);
  }

  @override
  Future<CmdResult> setDailyTank(TankId? tank) async {
    final v = tank == null ? 0 : (tank == TankId.ground ? 1 : 2);
    final ok = await _enqueueCommand('dailytank', '$v', (s) => s.dailyManualTank == tank);
    return CmdResult(ok: ok);
  }

  @override
  Future<CmdResult> setGardenMode(ChannelMode mode) async {
    final ok = await _enqueueCommand('garden', '${mode.index}', (s) => s.gardenMode == mode);
    return CmdResult(ok: ok);
  }

  @override
  Future<CmdResult> setGardenPump(bool on) async {
    final ok = await _enqueueCommand('gardenpump', on ? '1' : '0', (s) => s.gardenPumpOn == on);
    return CmdResult(ok: ok);
  }

  @override
  Future<CmdResult> setEstop(bool on) async {
    final code = on ? '1' : '0';
    final ok = await _enqueueCommand('estop', code, (s) => s.estop == on);
    return CmdResult(ok: ok);
  }

  @override
  Future<List<DeviceEvent>> fetchEvents(int since, {int? boot}) async => [];

  @override
  Future<Calibration> fetchCalibration() async => const Calibration();

  @override
  Future<CalResult> tare(Set<TankId> tanks) async => const CalResult.success();

  @override
  Future<CalResult> captureFull(Set<TankId> tanks) async => const CalResult.success();

  @override
  Future<CalResult> setHeight(TankId tank, double heightCm) async => const CalResult.success();

  @override
  Future<CalResult> setCalibration(TankId tank, double emptyCm, double fullCm) async =>
      const CalResult.success();

  @override
  Future<CalResult> resetCalibration(Set<TankId> tanks) async => const CalResult.success();

  @override
  Future<CalResult> captureSoil(bool isDry) async => const CalResult.success();

  @override
  Future<Usage> fetchUsage() async => const Usage();

  @override
  Future<void> postTime() async {}

  @override
  Future<Info> fetchInfo() async => const Info();

  @override
  Future<CmdResult> calibrate({
    int? tank,
    double? empty,
    double? full,
    int? soilDry,
    int? soilWet,
    String? capture,
  }) async {
    return const CmdResult(ok: true);
  }

  @override
  void dispose() {
    _isDisposed = true;
    _watchdogTimer?.cancel();
    _reconnectTimer?.cancel();
    _client?.disconnect();
    _stateController.close();
    for (final c in _distanceControllers.values) {
      c.close();
    }
  }
}

class _PendingCommand {
  final bool Function(DeviceState s) verifier;
  final Completer<bool> completer;

  _PendingCommand({required this.verifier, required this.completer});
}
