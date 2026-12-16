import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'hardware_models.dart';

class HardwareManager extends ChangeNotifier {
  static const String defaultDeviceIp = '192.168.4.1';
  static const String prefsDeviceIpKey = 'device_ip';
  static const String prefsUseMockKey = 'use_mock_device';

  static HardwareManager? _instance;
  static HardwareManager get instance => _instance ??= HardwareManager._internal();

  HardwareStateData _state;
  String _deviceIp;
  bool _useMockDevice;
  final bool _autoConnect;
  final HttpClient Function()? _httpClientFactory;
  final Future<bool> Function(Uri uri)? _onLaunchExternalUrl;

  WebSocket? _socket;
  Timer? _pollTimer;
  Timer? _watchdogTimer;
  Timer? _reconnectTimer;
  HttpClient? _httpClient;
  int _reconnectDelaySec = 2;
  int _refCount = 0;
  bool _manuallyStarted = false;
  bool _prefsLoaded = false;
  bool _isDisposed = false;

  HardwareManager._internal()
      : _state = const HardwareStateData(),
        _deviceIp = defaultDeviceIp,
        _useMockDevice = false,
        _autoConnect = !(Platform.environment['FLUTTER_TEST'] == 'true' ||
            WidgetsBinding.instance.runtimeType.toString().contains('Test')),
        _httpClientFactory = null,
        _onLaunchExternalUrl = null;

  /// Isolated constructor for unit, widget, and fake-server tests.
  factory HardwareManager.forTesting({
    HardwareStateData initialState = const HardwareStateData(),
    String deviceIp = defaultDeviceIp,
    bool useMockDevice = false,
    bool autoConnect = false,
    HttpClient Function()? httpClientFactory,
    Future<bool> Function(Uri uri)? onLaunchExternalUrl,
  }) {
    return HardwareManager._withConfig(
      initialState,
      deviceIp,
      kReleaseMode ? false : useMockDevice,
      autoConnect,
      httpClientFactory,
      onLaunchExternalUrl,
      true,
    );
  }

  HardwareManager._withConfig(
    this._state,
    this._deviceIp,
    this._useMockDevice,
    this._autoConnect,
    this._httpClientFactory,
    this._onLaunchExternalUrl,
    this._prefsLoaded,
  );

  @visibleForTesting
  static void resetInstance([HardwareManager? customInstance]) {
    _instance?.dispose();
    _instance = customInstance;
  }

  HardwareStateData get state => _state;
  String get deviceIp => _deviceIp;
  String get wsUrl => 'ws://$_deviceIp/ws';
  Uri get firmwareUpdateUri => Uri.parse('http://$_deviceIp/update');
  bool get useMockDevice => kReleaseMode ? false : _useMockDevice;
  bool get isConnected => _state.connectionState == 'connected';
  bool get isStale => _state.connectionState == 'stale';
  bool get isOffline => _state.isOffline;

  /// Acquires an active UI consumer reference and starts network sync if enabled.
  void acquire() {
    if (_isDisposed) return;
    _refCount++;
    if (_refCount == 1) {
      if (!_prefsLoaded) {
        _loadPreferencesAndStart();
      } else if (_autoConnect) {
        _startConnection();
        _startWatchdog();
      }
    }
  }

  /// Releases an active UI consumer reference and stops timers when unused.
  void release() {
    if (_refCount > 0) _refCount--;
    if (_refCount == 0 && !_manuallyStarted) {
      _disconnectLive();
    }
  }

  /// Explicitly start live WebSocket / HTTP connection (useful in fake-server tests).
  Future<void> start() async {
    if (_isDisposed) return;
    _manuallyStarted = true;
    if (!_prefsLoaded) {
      await _loadPreferencesAndStart();
    } else {
      _startConnection();
      _startWatchdog();
    }
  }

  Future<void> _loadPreferencesAndStart() async {
    await _loadPreferences();
    if (_isDisposed) return;
    if (_autoConnect && (_refCount > 0 || _manuallyStarted)) {
      _startConnection();
      _startWatchdog();
    }
  }

  Future<void> _loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedIp = prefs.getString(prefsDeviceIpKey);
      if (savedIp != null && savedIp.trim().isNotEmpty) {
        _deviceIp = _sanitizeIp(savedIp);
      }
      _useMockDevice =
          kReleaseMode ? false : (prefs.getBool(prefsUseMockKey) ?? false);
      _prefsLoaded = true;
      if (_useMockDevice) {
        _state = _buildMockState();
      }
      if (!_isDisposed) notifyListeners();
    } catch (e) {
      _prefsLoaded = true;
      debugPrint('Error loading hardware preferences: $e');
    }
  }

  void _startWatchdog() {
    _watchdogTimer?.cancel();
    if (_useMockDevice || _isDisposed) return;
    _watchdogTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_useMockDevice || _isDisposed) return;

      final last = _state.lastMessageTime;
      if (last == null) return;

      final ageSec = DateTime.now().difference(last).inSeconds;
      if (ageSec >= 15) {
        if (_state.connectionState != 'disconnected' || _state.online) {
          _state = _state.copyWith(
            connectionState: 'disconnected',
            online: false,
          );
          notifyListeners();
        }
      } else if (ageSec >= 5) {
        if (_state.connectionState != 'stale') {
          _state = _state.copyWith(
            connectionState: 'stale',
          );
          notifyListeners();
        }
      }
    });
  }

  void _startConnection() {
    if (_useMockDevice || _isDisposed) {
      _disconnectLive();
      return;
    }
    _connectWebSocket();
  }

  Future<void> _connectWebSocket() async {
    _reconnectTimer?.cancel();
    _socket?.close();
    _socket = null;

    if (_useMockDevice || _isDisposed) return;

    if (!_state.hasReceivedState) {
      _state = _state.copyWith(connectionState: 'connecting');
      notifyListeners();
    }

    try {
      final socket = await WebSocket.connect(wsUrl)
          .timeout(const Duration(seconds: 3));
      if (_isDisposed || _useMockDevice || (_refCount == 0 && !_manuallyStarted)) {
        await socket.close();
        return;
      }

      _socket = socket;
      _reconnectDelaySec = 2;
      _state = _state.copyWith(
        connectionState: 'connected',
        online: true,
        lastMessageTime: DateTime.now(),
      );
      notifyListeners();

      _stopHttpPolling();
      _fetchDeviceInfo();

      _socket!.listen(
        _handleIncomingMessage,
        onError: (_) => _handleWsFailure(),
        onDone: _handleWsFailure,
        cancelOnError: true,
      );
    } catch (_) {
      _handleWsFailure();
    }
  }

  void _handleWsFailure() {
    if (_isDisposed || _useMockDevice) return;
    _socket?.close();
    _socket = null;

    if (_refCount == 0 && !_manuallyStarted) return;

    // Fallback HTTP polling per Contract 2.8
    _startHttpPolling();

    // Reconnect backoff: 2, 4, 8, then 10 s
    final nextDelay = _reconnectDelaySec;
    if (_reconnectDelaySec < 8) {
      _reconnectDelaySec *= 2;
    } else {
      _reconnectDelaySec = 10;
    }

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: nextDelay), () {
      if (!_useMockDevice &&
          !_isDisposed &&
          (_refCount > 0 || _manuallyStarted)) {
        _connectWebSocket();
      }
    });
  }

  void _startHttpPolling() {
    if (_pollTimer != null && _pollTimer!.isActive) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (_useMockDevice ||
          _isDisposed ||
          (_refCount == 0 && !_manuallyStarted)) {
        timer.cancel();
        return;
      }
      _pollHttpState();
    });
    _pollHttpState();
    _fetchDeviceInfo();
  }

  void _stopHttpPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  HttpClient _getClient() {
    final existing = _httpClient;
    if (existing != null) return existing;
    final created = _httpClientFactory?.call() ?? HttpClient();
    _httpClient = created;
    return created;
  }

  /// Manual refresh triggered from the Device tab refresh button.
  Future<void> refresh() async {
    if (_useMockDevice) {
      _state = _state.copyWith(lastMessageTime: DateTime.now());
      notifyListeners();
      return;
    }
    await Future.wait([
      _fetchDeviceInfo(),
      _pollHttpState(),
    ]);
    if (_socket == null && !_isDisposed) {
      _reconnectDelaySec = 2;
      unawaited(_connectWebSocket());
    }
  }

  Future<void> _fetchDeviceInfo() async {
    if (_useMockDevice || _isDisposed) return;
    try {
      final client = _getClient();
      client.connectionTimeout = const Duration(seconds: 2);
      final request = await client.getUrl(Uri.parse('http://$_deviceIp/api/info'));
      final response = await request.close().timeout(const Duration(seconds: 2));
      if (response.statusCode == 200) {
        final body = await response.transform(utf8.decoder).join();
        final decoded = jsonDecode(body);
        if (decoded is Map) {
          final json = Map<String, dynamic>.from(decoded);
          final ssid = json['ssid']?.toString() ?? '';
          final id = json['id']?.toString() ?? '';
          final fw = json['fw']?.toString() ?? '';
          final build = json['build']?.toString() ?? '';
          final ip = json['ip']?.toString() ?? '';
          _state = _state.copyWith(
            ssid: ssid.isNotEmpty ? ssid : _state.ssid,
            id: id.isNotEmpty ? id : _state.id,
            fw: fw.isNotEmpty ? fw : _state.fw,
            build: build.isNotEmpty ? build : _state.build,
            ip: ip.isNotEmpty ? ip : _state.ip,
          );
          if (!_isDisposed) notifyListeners();
        }
      }
    } catch (_) {}
  }

  Future<void> _pollHttpState() async {
    if (_useMockDevice || _isDisposed) return;
    try {
      final client = _getClient();
      client.connectionTimeout = const Duration(seconds: 2);
      final request = await client.getUrl(Uri.parse('http://$_deviceIp/api/state'));
      final response = await request.close().timeout(const Duration(seconds: 2));
      if (response.statusCode == 200) {
        final body = await response.transform(utf8.decoder).join();
        _handleIncomingMessage(body);
      }
    } catch (_) {
      if (_state.lastMessageTime == null &&
          _state.connectionState != 'disconnected') {
        _state = _state.copyWith(
          connectionState: 'disconnected',
          online: false,
        );
        if (!_isDisposed) notifyListeners();
      }
    }
  }

  void _handleIncomingMessage(dynamic raw) {
    if (_isDisposed) return;
    try {
      final decoded = raw is Map ? raw : jsonDecode(raw.toString());
      if (decoded is! Map) return;
      final json = Map<String, dynamic>.from(decoded);

      if (json['t'] == 'state' ||
          json.containsKey('g') ||
          json.containsKey('cfg')) {
        _state = HardwareStateData.fromJson(
          json,
          fallbackId: _state.id,
          fallbackFw: _state.fw,
          fallbackBuild: _state.build,
          fallbackSsid: _state.ssid,
          fallbackIp: _state.ip,
          connectionState: 'connected',
          lastMessageTime: DateTime.now(),
        );
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Defensive parser caught malformed payload: $e');
    }
  }

  void _disconnectLive() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _stopHttpPolling();
    _socket?.close();
    _socket = null;
  }

  static String _sanitizeIp(String raw) {
    var cleaned = raw.trim();
    cleaned = cleaned.replaceFirst(RegExp(r'^(https?|wss?)://'), '');
    if (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  /// Update ESP32 device IP (default 192.168.4.1) and persist to SharedPreferences.
  Future<void> setDeviceIp(String newIp) async {
    final cleaned = _sanitizeIp(newIp);
    if (cleaned.isEmpty || cleaned == _deviceIp) return;

    _deviceIp = cleaned;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsDeviceIpKey, cleaned);
    } catch (e) {
      debugPrint('Error saving device_ip: $e');
    }

    if (!_isDisposed) notifyListeners();
    if (!_useMockDevice && (_refCount > 0 || _manuallyStarted)) {
      _reconnectDelaySec = 2;
      _state = const HardwareStateData(connectionState: 'connecting');
      if (!_isDisposed) notifyListeners();
      unawaited(_connectWebSocket());
    }
  }

  /// Debug-only toggle between live ESP32 mode and mock device mode.
  Future<void> setUseMockDevice(bool val) async {
    if (kReleaseMode) return;
    if (_useMockDevice == val) return;
    _useMockDevice = val;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefsUseMockKey, val);
    } catch (e) {
      debugPrint('Error saving use_mock_device: $e');
    }

    if (val) {
      _disconnectLive();
      _state = _buildMockState();
    } else {
      _state = const HardwareStateData(connectionState: 'connecting');
      if (_autoConnect && (_refCount > 0 || _manuallyStarted)) {
        _startConnection();
        _startWatchdog();
      }
    }

    if (!_isDisposed) notifyListeners();
  }

  /// Direct state updater (used in unit/widget tests).
  void updateState(HardwareStateData newState) {
    _state = newState;
    if (!_isDisposed) notifyListeners();
  }

  /// Opens `http://<deviceIp>/update` in the external browser.
  Future<bool> openFirmwareUpdate() async {
    final uri = firmwareUpdateUri;
    if (_onLaunchExternalUrl != null) {
      return _onLaunchExternalUrl(uri);
    }
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', uri.toString()]);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [uri.toString()]);
        return true;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [uri.toString()]);
        return true;
      }
    } catch (_) {}
    return false;
  }

  // --- CALIBRATION ACTIONS (Contract 2.7 POST /api/cal) ---

  /// Captures empty or full reading for [tank] (0: Ground, 1: Rain, 2: Recycle).
  /// Returns null on success or a human-readable error message.
  Future<String?> captureTank({required int tank, required String point}) async {
    if (_state.isOffline) {
      return 'Device offline';
    }
    if (_state.dm != 0 || _state.gm != 0) {
      return 'Turn both channels Off before calibrating';
    }
    if (tank < 0 || tank > 2 || (point != 'empty' && point != 'full')) {
      return 'Invalid tank calibration request';
    }

    if (useMockDevice) {
      await Future.delayed(const Duration(milliseconds: 150));
      final emptyList = List<double>.from(_state.cfg.emptyCm);
      final fullList = List<double>.from(_state.cfg.fullCm);
      final calList = List<bool>.from(_state.cfg.calibrated);
      final reading = _state.distanceForTank(tank);
      if (reading > 0) {
        if (point == 'empty') {
          emptyList[tank] = reading;
        } else {
          fullList[tank] = reading;
        }
      }
      calList[tank] = (emptyList[tank] - fullList[tank]) >= 5.0;
      _state = _state.copyWith(
        cfg: _state.cfg.copyWith(
          emptyCm: emptyList,
          fullCm: fullList,
          calibrated: calList,
        ),
        lastMessageTime: DateTime.now(),
      );
      if (!_isDisposed) notifyListeners();
      return null;
    }

    return _postCalRequest({
      'op': point == 'empty' ? 'tare' : 'captureFull',
      'mask': 1 << tank,
    });
  }

  /// Saves manual empty and full ultrasonic distances (cm) for [tank] (0..2).
  Future<String?> setTankLimits({
    required int tank,
    required double empty,
    required double full,
  }) async {
    if (_state.isOffline) {
      return 'Device offline';
    }
    if (_state.dm != 0 || _state.gm != 0) {
      return 'Turn both channels Off before calibrating';
    }
    if (!empty.isFinite || !full.isFinite || empty <= 0 || full < 0) {
      return 'Enter valid distance values in cm';
    }
    if (full < 2.5) {
      return 'Full level is too close to sensor (blind zone < 2.5 cm)';
    }
    if (empty - full < 3.0) {
      return 'Water height must be at least 3.0 cm';
    }

    if (useMockDevice) {
      await Future.delayed(const Duration(milliseconds: 150));
      final emptyList = List<double>.from(_state.cfg.emptyCm);
      final fullList = List<double>.from(_state.cfg.fullCm);
      final calList = List<bool>.from(_state.cfg.calibrated);
      if (tank >= 0 && tank < 3) {
        emptyList[tank] = empty;
        fullList[tank] = full;
        calList[tank] = true;
      }
      _state = _state.copyWith(
        cfg: _state.cfg.copyWith(
          emptyCm: emptyList,
          fullCm: fullList,
          calibrated: calList,
        ),
        lastMessageTime: DateTime.now(),
      );
      if (!_isDisposed) notifyListeners();
      return null;
    }

    return _postCalRequest({
      'op': 'set',
      'tank': tank,
      'emptyCm': empty,
      'fullCm': full,
    });
  }

  /// Captures soil moisture calibration point (`'soilDry'` or `'soilWet'`).
  Future<String?> captureSoil({required String point}) async {
    if (_state.isOffline) {
      return 'Device offline';
    }
    if (_state.dm != 0 || _state.gm != 0) {
      return 'Turn both channels Off before calibrating';
    }
    if (point != 'soilDry' && point != 'soilWet') {
      return 'Invalid soil calibration point';
    }

    if (useMockDevice) {
      await Future.delayed(const Duration(milliseconds: 150));
      _state = _state.copyWith(
        cfg: _state.cfg.copyWith(soilCalibrated: true),
        lastMessageTime: DateTime.now(),
      );
      if (!_isDisposed) notifyListeners();
      return null;
    }

    return _postCalRequest({'op': point});
  }

  Future<String?> _postCalRequest(Map<String, dynamic> body) async {
    try {
      final client = _getClient();
      client.connectionTimeout = const Duration(seconds: 4);
      final payloadBytes = utf8.encode(jsonEncode(body));
      final request = await client.postUrl(Uri.parse('http://$_deviceIp/api/cal'));
      request.headers.contentType = ContentType.json;
      // ESPAsyncWebServer skips body parsing unless Content-Length is explicitly set.
      request.contentLength = payloadBytes.length;
      request.add(payloadBytes);

      final response = await request.close().timeout(const Duration(seconds: 8));
      final respBody = await response.transform(utf8.decoder).join();

      Map<String, dynamic>? json;
      try {
        final decoded = jsonDecode(respBody);
        if (decoded is Map) {
          json = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}

      final err = json?['err']?.toString() ?? '';
      if (err == 'BUSY_CAL' || respBody.contains('BUSY_CAL')) {
        return 'Turn both channels Off before calibrating';
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (json != null && json['ok'] == false) {
          return _humanizeCalError(err.isNotEmpty ? err : 'Calibration rejected by device');
        }
        // Pull fresh state so cfg.calibrated / soilCalibrated update immediately
        unawaited(_pollHttpState());
        return null;
      }

      if (err.isNotEmpty) return _humanizeCalError(err);
      return 'Server returned HTTP ${response.statusCode}';
    } catch (e) {
      return 'Failed to reach http://$_deviceIp/api/cal: $e';
    }
  }

  String _humanizeCalError(String code) {
    switch (code) {
      case 'UNSTABLE':
        return 'Water surface is moving. Wait a few seconds and retry.';
      case 'NO_ECHO':
        return 'No echo. Check sensor wiring and ensure sensor path is clear.';
      case 'OUT_OF_RANGE':
        return 'Distance out of range (valid range is 2.5 cm to 100 cm).';
      case 'BUSY_CAL':
        return 'Turn both channels Off before calibrating';
      case 'NOT_TARED':
        return 'Zero the tank (Tare) first before capturing full level.';
      case 'FULL_TOO_CLOSE':
        return 'Full level is too close to sensor (blind zone < 2.5 cm).';
      case 'HEIGHT_TOO_SMALL':
        return 'Water height is too small (minimum height is 3.0 cm).';
      case 'BAD_JSON':
        return 'Invalid calibration request payload. Please retry.';
      default:
        return code;
    }
  }

  // --- MOCK SCENARIO INJECTOR (DEBUG + MOCK MODE ONLY) ---

  HardwareStateData _buildMockState({
    int dm = 1,
    int gm = 1,
    int ds = 1,
    bool gp = false,
    bool estop = false,
    bool online = true,
    String connectionState = 'connected',
    int g = 78,
    int r = 100,
    int c = 37,
    String gs = 'OK',
    String rs = 'OK',
    String cs = 'OK',
    double gd = 4.4,
    double rd = 2.0,
    double cd = 12.6,
    int soil = 52,
    int soilRaw = 2410,
    String soilSt = 'OK',
    String alert = 'DAILY SUPPLY ACTIVE',
    List<bool> calibrated = const [true, true, true],
    bool soilCalibrated = true,
    DateTime? lastMessageTime,
  }) {
    return HardwareStateData(
      id: 'ESP32_SWM_MOCK',
      fw: '2.0.0',
      build: 'mock',
      uptimeSec: 8700,
      clients: 1,
      timeSynced: true,
      ssid: 'SmartWater_ESP32',
      ip: _deviceIp,
      cfg: HardwareConfig(
        calibrated: calibrated,
        soilCalibrated: soilCalibrated,
      ),
      gd: gd,
      rd: rd,
      cd: cd,
      soilRaw: soilRaw,
      ds: ds,
      gp: gp,
      seq: _state.seq + 1,
      dm: dm,
      gm: gm,
      g: g,
      r: r,
      c: c,
      gs: gs,
      rs: rs,
      cs: cs,
      soil: soil,
      soilSt: soilSt,
      estop: estop,
      alert: alert,
      online: online,
      connectionState: connectionState,
      lastMessageTime: lastMessageTime ?? DateTime.now(),
      hasReceivedState: true,
    );
  }

  void injectScenario(String scenarioName) {
    if (!useMockDevice) return;

    switch (scenarioName) {
      case 'normal':
        _state = _buildMockState();
        break;
      case 'channels_off':
        _state = _buildMockState(
          dm: 0,
          gm: 0,
          ds: 0,
          gp: false,
          alert: 'SYSTEM IDLE',
        );
        break;
      case 'channels_active':
        _state = _buildMockState(
          dm: 1,
          gm: 1,
          ds: 1,
          gp: true,
          alert: 'DAILY + GARDEN ACTIVE',
        );
        break;
      case 'offline':
        _state = _state.copyWith(
          online: false,
          connectionState: 'disconnected',
          alert: 'DEVICE OFFLINE',
        );
        break;
      case 'stale':
        _state = _state.copyWith(
          online: true,
          connectionState: 'stale',
          lastMessageTime: DateTime.now().subtract(const Duration(seconds: 8)),
        );
        break;
      case 'ground_low':
        _state = _buildMockState(
          g: 8,
          gs: 'LOW',
          gd: 18.6,
          ds: 2,
          alert: 'GROUND LOW - SWITCHED TO RAIN',
        );
        break;
      case 'rain_fault':
        _state = _buildMockState(
          r: -1,
          rs: 'FAULT',
          rd: -1.0,
          alert: 'RAIN SENSOR FAULT',
        );
        break;
      case 'soil_dry':
        _state = _buildMockState(
          soil: 25,
          soilRaw: 3120,
          soilSt: 'DRY',
          gp: true,
          alert: 'SOIL DRY - GARDEN ACTIVE',
        );
        break;
      case 'estop':
        _state = _buildMockState(
          ds: 0,
          gp: false,
          estop: true,
          alert: 'EMERGENCY STOP ACTIVE',
        );
        break;
      case 'uncalibrated':
        _state = _buildMockState(
          dm: 0,
          gm: 0,
          ds: 0,
          gp: false,
          calibrated: const [false, false, false],
          soilCalibrated: false,
          alert: 'CALIBRATION REQUIRED',
        );
        break;
    }
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _disconnectLive();
    _httpClient?.close(force: true);
    _httpClient = null;
    super.dispose();
  }
}
