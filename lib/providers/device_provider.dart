import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/alert_item.dart';
import '../services/background_service.dart';
import '../services/device_service.dart';
import '../services/esp32_device_service.dart';
import '../services/mock_device_service.dart';
import '../services/notification_service.dart';

const bool _envUseMock = bool.fromEnvironment('USE_MOCK', defaultValue: false);

class DeviceProvider extends ChangeNotifier {
  static const String prefsUseMockKey = 'use_mock_device';
  static const String prefsDeviceIpKey = 'device_ip';

  DeviceService _service;
  final NotificationService? _injectedNotificationService;
  final BackgroundService? _injectedBackgroundService;
  final bool _wireNotifications;

  StreamSubscription<DeviceState>? _subscription;
  StreamSubscription<ConnectionStatus>? _connectionSubscription;
  StreamSubscription<DeviceEvent>? _eventSubscription;
  StreamSubscription<List<DeviceEvent>>? _eventBatchSubscription;
  final StreamController<DeviceEvent> _eventController =
      StreamController<DeviceEvent>.broadcast();

  DeviceState _state = const DeviceState();
  ConnectionStatus _connectionStatus = ConnectionStatus.disconnected;
  Info? _deviceInfo;
  Usage? _usage;

  bool _hasReceivedInitialState = false;
  bool _isSendingMode = false;
  bool _isSendingControl = false;
  bool _isSendingTank = false;
  bool _isSendingGardenMode = false;
  bool _isSendingGardenPump = false;
  bool _isSendingEstop = false;
  bool _disposed = false;

  String? _snackbarMessage;
  String? _lastErrorCode;

  final List<AlertItem> _alertsHistory = [];
  String? _lastAlertMessage;

  DeviceProvider({
    DeviceService? service,
    NotificationService? notificationService,
    BackgroundService? backgroundService,
    bool? enableNotifications,
  })  : _service = service ?? _createDefaultService(),
        _injectedNotificationService = notificationService,
        _injectedBackgroundService = backgroundService,
        _wireNotifications = enableNotifications ??
            (notificationService != null || _defaultWireNotifications) {
    _bindService(_service, preserveHistory: true);
    if (service == null && kDebugMode && !_envUseMock) {
      unawaited(_syncDebugMockPreference());
    }
  }

  static bool get _defaultWireNotifications {
    if (Platform.environment['FLUTTER_TEST'] == 'true') return false;
    try {
      if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
        return false;
      }
    } catch (_) {}
    return true;
  }

  NotificationService get _notificationService =>
      _injectedNotificationService ?? NotificationService.instance;

  BackgroundService get _backgroundService =>
      _injectedBackgroundService ?? BackgroundService.instance;

  static DeviceService _createDefaultService() {
    final bool isTest = (kDebugMode && Platform.environment['FLUTTER_TEST'] == 'true') ||
        (WidgetsBinding.instance.runtimeType.toString().contains('Test'));
    if (kDebugMode && (_envUseMock || isTest)) {
      return MockDeviceService(autoStart: false);
    }
    return Esp32DeviceService();
  }

  Future<void> _syncDebugMockPreference() async {
    if (!kDebugMode || _disposed) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed) return;
      final wantMock = prefs.getBool(prefsUseMockKey) ?? false;
      if (wantMock && _service is! MockDeviceService) {
        switchService(MockDeviceService());
      }
    } catch (_) {}
  }

  void _bindService(DeviceService svc, {bool preserveHistory = false}) {
    _subscription?.cancel();
    _connectionSubscription?.cancel();
    _eventSubscription?.cancel();
    _eventBatchSubscription?.cancel();

    _state = svc.currentState;
    _connectionStatus = svc.currentConnection;

    if (svc is Esp32DeviceService) {
      _deviceInfo = svc.latestInfo;
      _usage = svc.latestUsage;
      _hasReceivedInitialState =
          _state.seq > 0 || _state.online || _state.lastSeen != null;
    } else {
      // MockDeviceService or test spy service starts with an initial state.
      _hasReceivedInitialState = true;
    }

    if (!preserveHistory) {
      _lastAlertMessage = null;
    }
    if (_state.alert.isNotEmpty) {
      _captureAlerts(_state);
    }

    _subscription = svc.state.listen((newState) {
      if (_disposed) return;
      _hasReceivedInitialState = true;
      _state = newState;
      _connectionStatus = newState.connectionStatus;
      if (svc is Esp32DeviceService) {
        _deviceInfo = svc.latestInfo ?? _deviceInfo;
        _usage = svc.latestUsage ?? _usage;
      }
      _captureAlerts(newState);
      if (_wireNotifications) {
        _notificationService.onStateUpdate(
          newState,
          fromBackgroundIsolate: false,
        );
        _backgroundService.updateLiveState(newState, _connectionStatus);
      }
      notifyListeners();
    });

    _connectionSubscription = svc.connection.listen((status) {
      if (_disposed) return;
      _connectionStatus = status;
      if (status == ConnectionStatus.connected) {
        if (svc is Esp32DeviceService) {
          _deviceInfo = svc.latestInfo ?? _deviceInfo;
          _usage = svc.latestUsage ?? _usage;
        }
        unawaited(refreshMetadata());
      }
      if (status == ConnectionStatus.disconnected &&
          _hasReceivedInitialState &&
          _state.online) {
        _state = _state.copyWith(
          online: false,
          connectionStatus: ConnectionStatus.disconnected,
        );
        _captureAlerts(_state);
      }
      if (_wireNotifications) {
        unawaited(_backgroundService.onConnectionStatusChanged(
          status,
          latestState: _state,
        ));
      }
      notifyListeners();
    });

    try {
      _eventBatchSubscription = svc.eventBatches.listen((batch) {
        if (_disposed || batch.isEmpty) return;
        if (_wireNotifications) {
          if (_backgroundService.isRunning && !isMock) {
            _backgroundService.forwardBatchToTask(batch);
            unawaited(_notificationService.processFetchedEvents(
              batch,
              fromBackgroundIsolate: false,
            ));
          } else {
            unawaited(_notificationService.processFetchedEvents(batch));
          }
        }
      });
    } catch (_) {
      // Guard against Fake test mocks that omit eventBatches.
    }

    _eventSubscription = svc.events.listen((evt) {
      if (_disposed) return;
      _eventController.add(evt);
      _captureDeviceEvent(evt);
      if (_wireNotifications) {
        if (_backgroundService.isRunning && !isMock) {
          _backgroundService.forwardEventToTask(evt);
          unawaited(_notificationService.handleDeviceEvent(
            evt,
            fromBackgroundIsolate: false,
          ));
        } else {
          unawaited(_notificationService.handleDeviceEvent(evt));
        }
      }
      notifyListeners();
    });
  }

  DeviceState get state => _state;
  DeviceService get service => _service;
  ConnectionStatus get connectionStatus => _connectionStatus;
  Stream<DeviceEvent> get events => _eventController.stream;
  Info? get deviceInfo => _deviceInfo;
  Usage? get usage => _usage;

  bool get isMock => _service is MockDeviceService;
  bool get isLoaded => _hasReceivedInitialState;
  bool get isConnected => _connectionStatus == ConnectionStatus.connected;
  bool get isStale => _connectionStatus == ConnectionStatus.stale;
  bool get isDisconnected => _connectionStatus == ConnectionStatus.disconnected;
  List<AlertItem> get alertsHistory => List.unmodifiable(_alertsHistory);

  String? get lastErrorCode => _lastErrorCode;
  String? get lastCommandError => _lastErrorCode;

  bool get isSendingMode => _isSendingMode;
  bool get isSendingDailyMode => _isSendingMode;
  bool get isSendingControl => _isSendingControl;
  bool get isSendingTank => _isSendingTank;
  bool get isSendingDailyTank => _isSendingTank;
  bool get isSendingGardenMode => _isSendingGardenMode;
  bool get isSendingGardenPump => _isSendingGardenPump;
  bool get isSendingEstop => _isSendingEstop;

  bool isSendingForTank(TankId t) {
    if (t == TankId.recycle) return _isSendingGardenPump;
    return _isSendingTank;
  }

  void switchService(DeviceService newService) {
    if (identical(_service, newService)) return;
    final oldService = _service;
    _service = newService;
    _bindService(newService);
    oldService.dispose();
    notifyListeners();
  }

  /// Debug-only toggle between real [Esp32DeviceService] and [MockDeviceService].
  /// Ignored in release builds.
  Future<void> setUseMock(bool enabled) async {
    if (!kDebugMode || _disposed) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefsUseMockKey, enabled);
    } catch (_) {}
    if (_disposed) return;
    if (enabled && _service is! MockDeviceService) {
      switchService(MockDeviceService());
    } else if (!enabled && _service is MockDeviceService) {
      switchService(Esp32DeviceService());
    }
  }

  Future<void> setDeviceIp(String ip) async {
    final trimmed = ip.trim();
    if (trimmed.isEmpty || _disposed) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsDeviceIpKey, trimmed);
    } catch (_) {}
    final svc = _service;
    if (svc is Esp32DeviceService) {
      await svc.setHost(trimmed);
    }
    notifyListeners();
  }

  Future<void> refreshMetadata() async {
    if (_disposed) return;
    try {
      final info = await _service.fetchInfo();
      final usage = await _service.fetchUsage();
      if (_disposed) return;
      _deviceInfo = info;
      _usage = usage;
      notifyListeners();
    } catch (_) {}
  }

  /// Consumes and clears the one-shot snackbar error message.
  String? consumeSnackbarMessage() {
    final msg = _snackbarMessage;
    _snackbarMessage = null;
    return msg;
  }

  void _showError(String message, {String? errorCode}) {
    _lastErrorCode = errorCode;
    _snackbarMessage = message;
    notifyListeners();
  }

  void clearAlerts() {
    _alertsHistory.clear();
    notifyListeners();
  }

  void addAlert(String message, AlertSeverity severity) {
    _alertsHistory.insert(
      0,
      AlertItem(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        message: message,
        severity: severity,
        timestamp: DateTime.now(),
      ),
    );
    notifyListeners();
  }

  void _captureDeviceEvent(DeviceEvent evt) {
    final severity = switch (evt.code) {
      'ESTOP' || 'SENSOR_FAULT' || 'TANK_LOW' => AlertSeverity.danger,
      'TANK_FULL' ||
      'GARDEN_TIMEOUT' ||
      'LINK_LOST_MANUAL' =>
        AlertSeverity.warning,
      _ => AlertSeverity.info,
    };
    final msg = '${evt.title}: ${evt.body}';
    _insertAlert(msg, severity);
  }

  void _captureAlerts(DeviceState s) {
    if (!s.online) {
      const offlineMsg = 'Device offline. Safety rules running locally.';
      if (_lastAlertMessage != offlineMsg) {
        _lastAlertMessage = offlineMsg;
        _insertAlert(offlineMsg, AlertSeverity.danger);
      }
      return;
    }

    if (s.estop) {
      const estopMsg = 'Emergency stop latched. All pumps stopped.';
      if (_lastAlertMessage != estopMsg) {
        _lastAlertMessage = estopMsg;
        _insertAlert(estopMsg, AlertSeverity.danger);
      }
      return;
    }

    if (s.alert.isNotEmpty && s.alert != _lastAlertMessage) {
      _lastAlertMessage = s.alert;
      final humanMsg = _humanizeAlert(s.alert);
      final severity = AlertItem.resolveSeverity(s.alert);
      _insertAlert(humanMsg, severity);
    }
  }

  void _insertAlert(String msg, AlertSeverity severity) {
    _alertsHistory.insert(
      0,
      AlertItem(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        message: msg,
        severity: severity,
        timestamp: DateTime.now(),
      ),
    );
    if (_alertsHistory.length > 50) {
      _alertsHistory.removeLast();
    }
  }

  String _humanizeAlert(String raw) {
    if (raw == 'DAILY SUPPLY ACTIVE') {
      return 'Ground tank is supplying the Daily water line.';
    }
    if (raw == 'GARDEN IRRIGATION ACTIVE') {
      return 'Garden irrigation is actively watering.';
    }
    if (raw == 'SYSTEM PAUSED / IDLE') {
      return 'All pumps are currently idle.';
    }
    if (raw.contains('ESTOP')) {
      return 'Emergency stop latched. All pumps stopped.';
    }
    if (raw.contains('LOW')) {
      return 'Water level low (<10%). Pump locked for protection.';
    }
    if (raw.contains('FAULT')) {
      return 'Ultrasonic level sensor fault detected.';
    }
    return raw;
  }

  String _humanizeErrorCode(String code, String fallback) {
    switch (code) {
      case 'DAILY_NOT_MANUAL':
        return 'Set Daily to Manual first.';
      case 'GARDEN_NOT_MANUAL':
        return 'Set Garden to Manual first.';
      case 'RECYCLE_GARDEN_ONLY':
        return 'Recycle is for garden use only.';
      case 'ESTOP_ACTIVE':
        return 'Emergency stop active. Release E-Stop first.';
      case 'TANK_LOW':
        return 'Tank water level is low (<10%).';
      case 'BUSY_CAL':
        return 'Calibration active. Turn channels off first.';
      case 'BAD_VALUE':
        return 'Invalid command value.';
      case 'TIMEOUT':
        return 'Device did not respond within 3 s.';
      case 'OFFLINE':
        return 'Device offline.';
      default:
        return code.isNotEmpty ? code : fallback;
    }
  }

  // ---- Logic v2 commands (return bool for UI + spy compatibility, record lastErrorCode) ----

  Future<CmdResult> setDailyModeResult(ChannelMode mode) async {
    if (_isSendingMode) {
      return CmdResult.failure('BUSY');
    }
    _isSendingMode = true;
    _lastErrorCode = null;
    notifyListeners();

    try {
      final result = await _service.setDailyMode(mode).timeout(
        const Duration(seconds: 3),
        onTimeout: () => CmdResult.failure('TIMEOUT'),
      );
      _isSendingMode = false;
      if (!result.ok) {
        _showError(
          _humanizeErrorCode(
            result.errorCode,
            'Device did not respond to Daily mode change.',
          ),
          errorCode: result.errorCode,
        );
      } else {
        notifyListeners();
      }
      return result;
    } catch (_) {
      _isSendingMode = false;
      _showError('Error sending Daily mode command.', errorCode: 'ERROR');
      return CmdResult.failure('ERROR');
    }
  }

  Future<bool> setDailyMode(ChannelMode mode) async {
    final res = await setDailyModeResult(mode);
    return res.ok;
  }

  Future<CmdResult> setDailyTankResult(TankId? tank) async {
    if (_isSendingTank) {
      return CmdResult.failure('BUSY');
    }
    _isSendingTank = true;
    _lastErrorCode = null;
    notifyListeners();

    try {
      final result = await _service.setDailyTank(tank).timeout(
        const Duration(seconds: 3),
        onTimeout: () => CmdResult.failure('TIMEOUT'),
      );
      _isSendingTank = false;
      if (!result.ok) {
        final fallback = tank == TankId.recycle
            ? 'Recycle is for garden use only.'
            : 'Device did not respond. Try again.';
        _showError(
          _humanizeErrorCode(result.errorCode, fallback),
          errorCode: result.errorCode,
        );
      } else {
        notifyListeners();
      }
      return result;
    } catch (_) {
      _isSendingTank = false;
      _showError('Failed to change Daily pump source.', errorCode: 'ERROR');
      return CmdResult.failure('ERROR');
    }
  }

  Future<bool> setDailyTank(TankId? tank) async {
    final res = await setDailyTankResult(tank);
    return res.ok;
  }

  Future<CmdResult> setGardenModeResult(ChannelMode mode) async {
    if (_isSendingGardenMode) {
      return CmdResult.failure('BUSY');
    }
    _isSendingGardenMode = true;
    _lastErrorCode = null;
    notifyListeners();

    try {
      final result = await _service.setGardenMode(mode).timeout(
        const Duration(seconds: 3),
        onTimeout: () => CmdResult.failure('TIMEOUT'),
      );
      _isSendingGardenMode = false;
      if (!result.ok) {
        _showError(
          _humanizeErrorCode(
            result.errorCode,
            'Device did not respond to Garden mode change.',
          ),
          errorCode: result.errorCode,
        );
      } else {
        notifyListeners();
      }
      return result;
    } catch (_) {
      _isSendingGardenMode = false;
      _showError('Error sending Garden mode command.', errorCode: 'ERROR');
      return CmdResult.failure('ERROR');
    }
  }

  Future<bool> setGardenMode(ChannelMode mode) async {
    final res = await setGardenModeResult(mode);
    return res.ok;
  }

  Future<CmdResult> setGardenPumpResult(bool on) async {
    if (_isSendingGardenPump) {
      return CmdResult.failure('BUSY');
    }
    _isSendingGardenPump = true;
    _lastErrorCode = null;
    notifyListeners();

    try {
      final result = await _service.setGardenPump(on).timeout(
        const Duration(seconds: 3),
        onTimeout: () => CmdResult.failure('TIMEOUT'),
      );
      _isSendingGardenPump = false;
      if (!result.ok) {
        _showError(
          _humanizeErrorCode(
            result.errorCode,
            'Device did not respond to Garden pump command.',
          ),
          errorCode: result.errorCode,
        );
      } else {
        notifyListeners();
      }
      return result;
    } catch (_) {
      _isSendingGardenPump = false;
      _showError('Error sending Garden pump command.', errorCode: 'ERROR');
      return CmdResult.failure('ERROR');
    }
  }

  Future<bool> setGardenPump(bool on) async {
    final res = await setGardenPumpResult(on);
    return res.ok;
  }

  Future<CmdResult> setEstopResult(bool on) async {
    if (_isSendingEstop) {
      return CmdResult.failure('BUSY');
    }
    _isSendingEstop = true;
    _lastErrorCode = null;
    notifyListeners();

    try {
      final result = await _service.setEstop(on).timeout(
        const Duration(seconds: 3),
        onTimeout: () => CmdResult.failure('TIMEOUT'),
      );
      _isSendingEstop = false;
      if (!result.ok) {
        _showError(
          _humanizeErrorCode(
            result.errorCode,
            'Emergency stop command failed.',
          ),
          errorCode: result.errorCode,
        );
      } else {
        notifyListeners();
      }
      return result;
    } catch (_) {
      _isSendingEstop = false;
      _showError('Emergency stop signal error.', errorCode: 'ERROR');
      return CmdResult.failure('ERROR');
    }
  }

  Future<bool> setEstop(bool on) async {
    final res = await setEstopResult(on);
    return res.ok;
  }

  // ---- Legacy v1 wrappers retained for older UI paths ----

  Future<bool> setMode(OperatingMode mode) async {
    switch (mode) {
      case OperatingMode.off:
        final dOk = await setDailyMode(ChannelMode.off);
        final gOk = await setGardenMode(ChannelMode.off);
        return dOk && gOk;
      case OperatingMode.daily:
        final target = _state.dailyMode == ChannelMode.manual
            ? ChannelMode.manual
            : ChannelMode.auto;
        return setDailyMode(target);
      case OperatingMode.garden:
        final target = _state.gardenMode == ChannelMode.manual
            ? ChannelMode.manual
            : ChannelMode.auto;
        return setGardenMode(target);
    }
  }

  Future<bool> setControl(ControlMode control) async {
    if (_isSendingControl) return false;
    _isSendingControl = true;
    notifyListeners();

    final target =
        control == ControlMode.auto ? ChannelMode.auto : ChannelMode.manual;
    try {
      bool ok = false;
      if (_state.dailyMode != ChannelMode.off) {
        ok = await setDailyMode(target);
      } else if (_state.gardenMode != ChannelMode.off) {
        ok = await setGardenMode(target);
      } else {
        ok = await setDailyMode(target);
      }
      _isSendingControl = false;
      notifyListeners();
      return ok;
    } catch (_) {
      _isSendingControl = false;
      _showError('Error sending control command.', errorCode: 'ERROR');
      return false;
    }
  }

  Future<bool> setManualTank(TankId? tank) async {
    if (tank == TankId.recycle) {
      if (_state.dailyMode != ChannelMode.off &&
          _state.gardenMode == ChannelMode.off) {
        final res = await setDailyTankResult(TankId.recycle);
        return res.ok;
      }
      return setGardenPump(true);
    }
    return setDailyTank(tank);
  }

  // ---- Calibration Operations ----

  Future<CalResult> tare(Set<TankId> tanks) => _service.tare(tanks);

  Future<CalResult> captureFull(Set<TankId> tanks) =>
      _service.captureFull(tanks);

  Future<CalResult> setHeight(TankId tank, double heightCm) =>
      _service.setHeight(tank, heightCm);

  Future<CalResult> setCalibration(
    TankId tank,
    double emptyCm,
    double fullCm,
  ) =>
      _service.setCalibration(tank, emptyCm, fullCm);

  Future<CalResult> resetCalibration(Set<TankId> tanks) =>
      _service.resetCalibration(tanks);

  Future<CalResult> captureSoil(bool isDry) =>
      _service.captureSoil(isDry);

  Future<Calibration> fetchCalibration() => _service.fetchCalibration();

  Future<CmdResult> sendNotifyTest({
    String code = 'TANK_FULL',
    int tank = 1,
    int? to,
    int? v,
    String? r,
  }) =>
      _service.sendNotifyTest(code: code, tank: tank, to: to, v: v, r: r);

  void triggerScenario(MockScenario scenario) {
    final s = _service;
    if (s is MockDeviceService) {
      s.triggerScenario(scenario);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    _connectionSubscription?.cancel();
    _eventSubscription?.cancel();
    _eventBatchSubscription?.cancel();
    _eventController.close();
    _service.dispose();
    super.dispose();
  }
}
