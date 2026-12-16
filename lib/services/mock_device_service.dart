import 'dart:async';
import 'dart:math' as math;
import 'device_service.dart';

enum MockScenario {
  normal,
  bothRunning,
  groundLow,
  recycleLow,
  rainSensorFault,
  recycleUncalibrated,
  soilSensorError,
  gardenTimeout,
  deviceOffline,
  emergencyStop,
  commandTimeout,
}

/// Logic v2 mock implementation for unit tests and debug-only simulation.
class MockDeviceService implements DeviceService {
  final _stateController = StreamController<DeviceState>.broadcast();
  final _eventController = StreamController<DeviceEvent>.broadcast();
  final _connectionController = StreamController<ConnectionStatus>.broadcast();

  DeviceState _state;
  ConnectionStatus _connection = ConnectionStatus.connected;
  Timer? _tickerTimer;
  MockScenario _activeScenario = MockScenario.normal;
  bool _simulateTimeout = false;
  bool _disposed = false;

  int _tickCount = 0;
  int _nextEventId = 1;
  bool _soilWateringActive = false;
  bool _gardenLocked = false;
  int _gardenCooldownRemaining = 0;
  final List<bool> _usable = [true, true, true];
  final List<DeviceEvent> _eventsHistory = [];

  MockDeviceService({bool autoStart = true})
      : _state = DeviceState(
          seq: 1,
          ground: 78,
          rain: 100,
          recycle: 37,
          groundStatus: TankStatus.ok,
          rainStatus: TankStatus.full,
          recycleStatus: TankStatus.ok,
          groundDistance: 5.9,
          rainDistance: 2.0,
          recycleDistance: 13.3,
          full: const [false, true, false],
          soil: 35,
          soilRaw: 2750,
          soilStatus: 'DRY',
          dailyMode: ChannelMode.auto,
          gardenMode: ChannelMode.off,
          dailySource: TankId.ground,
          gardenPumpOn: false,
          estop: false,
          alert: 'DAILY SUPPLY ACTIVE',
          alertCode: 'DAILY_ACTIVE',
          dailyRunSec: 124,
          gardenRunSec: 0,
          use: const [780, 240, 1080],
          uptimeSec: 8040,
          clients: 1,
          timeSynced: true,
          cfg: const DeviceConfig(),
          fw: '2.0.0-mock',
          id: 'ESP32_MOCK_01',
          rssi: -61,
          online: true,
          connectionStatus: ConnectionStatus.connected,
          lastSeen: DateTime.now(),
        ) {
    if (autoStart) {
      _startSimulationLoop();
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
  Stream<List<DeviceEvent>> get eventBatches => const Stream.empty();

  @override
  Future<CmdResult> sendNotifyTest({
    String code = 'TANK_FULL',
    int tank = 1,
    int? to,
    int? v,
    String? r,
  }) async {
    _nextEventId++;
    final evt = DeviceEvent(
      boot: _state.boot > 0 ? _state.boot : 1,
      id: _nextEventId,
      ts: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      up: _state.uptimeSec,
      code: code,
      tank: tank,
      to: to,
      v: v ?? 91,
      r: r ?? 'TEST',
    );
    _eventsHistory.add(evt);
    if (!_disposed) {
      _eventController.add(evt);
    }
    return const CmdResult.success();
  }

  @override
  Stream<ConnectionStatus> get connection => _connectionController.stream;

  @override
  ConnectionStatus get currentConnection => _connection;

  MockScenario get activeScenario => _activeScenario;

  void _emit(DeviceState newState) {
    if (_disposed) return;
    _state = newState;
    _stateController.add(_state);
  }

  void _emitConnection(ConnectionStatus status) {
    if (_disposed) return;
    _connection = status;
    _connectionController.add(status);
  }

  void _emitEvent(String code, {int? tank, int? v}) {
    if (_disposed) return;
    final evt = DeviceEvent(
      id: _nextEventId++,
      ts: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      code: code,
      tank: tank,
      v: v,
    );
    _eventsHistory.add(evt);
    if (_eventsHistory.length > 30) {
      _eventsHistory.removeAt(0);
    }
    _state = _state.copyWith(lastEvt: evt.id);
    _eventController.add(evt);
  }

  void _startSimulationLoop() {
    _tickerTimer?.cancel();
    _tickerTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _tick();
    });
  }

  void _updateUsability(int? g, int? r, int? c) {
    final levels = [g, r, c];
    final statuses = [_state.groundStatus, _state.rainStatus, _state.recycleStatus];
    for (int i = 0; i < 3; i++) {
      final lvl = levels[i];
      if (lvl == null || statuses[i] == TankStatus.fault || !_state.cfg.calibrated[i]) {
        _usable[i] = false;
        continue;
      }
      if (_usable[i] && lvl < _state.cfg.low) {
        _usable[i] = false;
      } else if (!_usable[i] && lvl >= _state.cfg.rec) {
        _usable[i] = true;
      }
    }
  }

  void _tick() {
    _tickCount++;
    if (!_state.online) {
      _emit(_state.copyWith(lastSeen: _state.lastSeen ?? DateTime.now()));
      return;
    }

    int? g = _state.ground;
    int? r = _state.rain;
    int? c = _state.recycle;
    int? soil = _state.soil;
    String soilSt = _state.soilStatus;
    int dRun = _state.dailyRunSec;
    int gRun = _state.gardenRunSec;
    TankId? dailySrc = _state.dailySource;
    bool gp = _state.gardenPumpOn;
    String alert = _state.alert;
    String alertCode = _state.alertCode;
    final use = List<int>.from(_state.use);

    if (_state.estop) {
      _emit(_state.copyWith(
        seq: _state.seq + 1,
        dailyMode: ChannelMode.off,
        gardenMode: ChannelMode.off,
        dailyManualTank: null,
        dailySource: null,
        gardenPumpOn: false,
        dailyRunSec: 0,
        gardenRunSec: 0,
        alert: 'EMERGENCY STOP ACTIVE',
        alertCode: 'ESTOP',
        uptimeSec: _state.uptimeSec + 1,
        lastSeen: DateTime.now(),
      ));
      return;
    }

    _updateUsability(g, r, c);

    // Daily channel evaluation (Logic v2)
    if (_state.dailyMode == ChannelMode.off) {
      dailySrc = null;
      dRun = 0;
    } else if (_state.dailyMode == ChannelMode.auto) {
      if (_usable[0]) {
        dailySrc = TankId.ground;
        alert = 'DAILY SUPPLY ACTIVE';
        alertCode = 'DAILY_ACTIVE';
      } else if (_usable[1]) {
        dailySrc = TankId.rain;
        alert = 'GROUND LOW - DAILY SUPPLY: RAIN';
        alertCode = 'DAILY_RAIN';
      } else {
        dailySrc = null;
        dRun = 0;
        alert = 'DAILY WATER LOW';
        alertCode = 'DAILY_LOW';
      }
    } else {
      final picked = _state.dailyManualTank;
      if (picked == TankId.ground && _usable[0]) {
        dailySrc = TankId.ground;
      } else if (picked == TankId.rain && _usable[1]) {
        dailySrc = TankId.rain;
      } else {
        dailySrc = null;
        dRun = 0;
        if (picked != null) {
          alert = 'SELECTED TANK LOW';
          alertCode = 'TANK_LOW';
        }
      }
    }

    // Garden channel evaluation (Logic v2, Recycle only)
    if (_state.gardenMode == ChannelMode.off) {
      gp = false;
      gRun = 0;
      _soilWateringActive = false;
    } else if (!_usable[2]) {
      gp = false;
      gRun = 0;
      _soilWateringActive = false;
      alert = 'RECYCLE LOW';
      alertCode = 'RECYCLE_LOW';
    } else if (_state.gardenMode == ChannelMode.manual) {
      if (gp) {
        if (gRun >= _state.cfg.maxRun) {
          gp = false;
          gRun = 0;
          _gardenLocked = true;
          _gardenCooldownRemaining = 1800;
          alert = 'GARDEN TIMEOUT';
          alertCode = 'GARDEN_TIMEOUT';
          _emitEvent('GARDEN_TIMEOUT', tank: 2);
        }
      } else {
        gRun = 0;
      }
    } else {
      // Garden Auto
      if (soil == null || soilSt == 'FAULT' || soilSt == 'UNKNOWN') {
        gp = false;
        gRun = 0;
        _soilWateringActive = false;
        alert = 'SOIL SENSOR ERR';
        alertCode = 'SOIL_FAULT';
      } else {
        if (_gardenLocked) {
          if (soil >= _state.cfg.soilWet || _gardenCooldownRemaining <= 0) {
            _gardenLocked = false;
          } else {
            _gardenCooldownRemaining--;
            gp = false;
            gRun = 0;
          }
        }
        if (!_gardenLocked) {
          if (!_soilWateringActive && soil <= _state.cfg.soilDry) {
            _soilWateringActive = true;
          } else if (_soilWateringActive && soil >= _state.cfg.soilWet) {
            _soilWateringActive = false;
          }
          if (_soilWateringActive) {
            if (gRun >= _state.cfg.maxRun) {
              gp = false;
              gRun = 0;
              _soilWateringActive = false;
              _gardenLocked = true;
              _gardenCooldownRemaining = 1800;
              alert = 'GARDEN TIMEOUT';
              alertCode = 'GARDEN_TIMEOUT';
              _emitEvent('GARDEN_TIMEOUT', tank: 2);
            } else {
              gp = true;
            }
          } else {
            gp = false;
            gRun = 0;
          }
        }
      }
    }

    // Dynamics
    if (dailySrc != null) {
      dRun++;
      use[dailySrc.indexZeroBased]++;
      if (_tickCount % 2 == 0) {
        if (dailySrc == TankId.ground && g != null && g > 0) g--;
        if (dailySrc == TankId.rain && r != null && r > 0) r--;
      }
    } else {
      dRun = 0;
    }

    if (gp) {
      gRun++;
      use[2]++;
      if (_tickCount % 2 == 0 && c != null && c > 0) {
        c--;
      }
      if (_tickCount % 2 == 0 && soil != null && soil < 100) {
        soil++;
      }
    } else {
      gRun = 0;
      if (_tickCount % 30 == 0 && soil != null && soil > 15) {
        soil--;
      }
    }

    if (soil != null && soilSt != 'UNKNOWN' && soilSt != 'FAULT') {
      if (soil <= _state.cfg.soilDry) {
        soilSt = 'DRY';
      } else if (soil >= _state.cfg.soilWet) {
        soilSt = 'WET';
      } else {
        soilSt = 'OK';
      }
    }

    TankStatus resolveStatus(TankStatus prev, int? lvl, bool wasFull) {
      if (prev == TankStatus.fault || lvl == null) return TankStatus.fault;
      if (lvl < _state.cfg.low) return TankStatus.low;
      if (wasFull || lvl >= _state.cfg.full) return TankStatus.full;
      return TankStatus.ok;
    }

    final newFull = [
      if (g != null && g >= _state.cfg.full)
        true
      else if (g != null && g < _state.cfg.fullClear)
        false
      else
        _state.full[0],
      if (r != null && r >= _state.cfg.full)
        true
      else if (r != null && r < _state.cfg.fullClear)
        false
      else
        _state.full[1],
      if (c != null && c >= _state.cfg.full)
        true
      else if (c != null && c < _state.cfg.fullClear)
        false
      else
        _state.full[2],
    ];

    final gSt = resolveStatus(_state.groundStatus, g, newFull[0]);
    final rSt = resolveStatus(_state.rainStatus, r, newFull[1]);
    final cSt = resolveStatus(_state.recycleStatus, c, newFull[2]);

    double? distFor(int? lvl, int idx) {
      if (lvl == null) return null;
      final empty = _state.cfg.emptyCm[idx];
      final full = _state.cfg.fullCm[idx];
      return double.parse((empty - (lvl / 100.0) * (empty - full)).toStringAsFixed(1));
    }

    _emit(_state.copyWith(
      seq: _state.seq + 1,
      ground: g,
      rain: r,
      recycle: c,
      groundStatus: gSt,
      rainStatus: rSt,
      recycleStatus: cSt,
      groundDistance: distFor(g, 0),
      rainDistance: distFor(r, 1),
      recycleDistance: distFor(c, 2),
      full: newFull,
      soil: soil,
      soilStatus: soilSt,
      dailySource: dailySrc,
      gardenPumpOn: gp,
      dailyRunSec: dRun,
      gardenRunSec: gRun,
      use: use,
      alert: alert,
      alertCode: alertCode,
      uptimeSec: _state.uptimeSec + 1,
      lastSeen: DateTime.now(),
    ));
  }

  Future<CmdResult> _simulateRoundTrip() async {
    if (_simulateTimeout) {
      await Future.delayed(const Duration(milliseconds: 3200));
      return const CmdResult.failure('TIMEOUT');
    }
    final delayMs = 80 + math.Random().nextInt(120);
    await Future.delayed(Duration(milliseconds: delayMs));
    return const CmdResult.success();
  }

  @override
  Future<CmdResult> setDailyMode(ChannelMode mode) async {
    final res = await _simulateRoundTrip();
    if (!res.ok) return res;
    if (_state.estop) return const CmdResult.failure('ESTOP_ACTIVE');

    _emit(_state.copyWith(
      dailyMode: mode,
      dailyManualTank: null,
    ));
    _tick();
    return const CmdResult.success();
  }

  @override
  Future<CmdResult> setDailyTank(TankId? tank) async {
    final res = await _simulateRoundTrip();
    if (!res.ok) return res;
    if (_state.estop) return const CmdResult.failure('ESTOP_ACTIVE');
    if (_state.dailyMode != ChannelMode.manual) {
      return const CmdResult.failure('DAILY_NOT_MANUAL');
    }
    if (tank == TankId.recycle) {
      return const CmdResult.failure('RECYCLE_GARDEN_ONLY');
    }
    if (tank != null) {
      final lvl = _state.levelForTank(tank);
      if (lvl == null || lvl < _state.cfg.low) {
        return const CmdResult.failure('TANK_LOW');
      }
    }

    _emit(_state.copyWith(
      dailyManualTank: tank,
      dailySource: tank,
      dailyRunSec: 0,
    ));
    _tick();
    return const CmdResult.success();
  }

  @override
  Future<CmdResult> setGardenMode(ChannelMode mode) async {
    final res = await _simulateRoundTrip();
    if (!res.ok) return res;
    if (_state.estop) return const CmdResult.failure('ESTOP_ACTIVE');

    _gardenLocked = false;
    _gardenCooldownRemaining = 0;
    _soilWateringActive = false;
    _emit(_state.copyWith(
      gardenMode: mode,
      gardenPumpOn: false,
      gardenRunSec: 0,
    ));
    _tick();
    return const CmdResult.success();
  }

  @override
  Future<CmdResult> setGardenPump(bool on) async {
    final res = await _simulateRoundTrip();
    if (!res.ok) return res;
    if (_state.estop) return const CmdResult.failure('ESTOP_ACTIVE');
    if (_state.gardenMode != ChannelMode.manual) {
      return const CmdResult.failure('GARDEN_NOT_MANUAL');
    }
    if (on && (_state.recycle == null || _state.recycle! < _state.cfg.low)) {
      return const CmdResult.failure('TANK_LOW');
    }

    _emit(_state.copyWith(
      gardenPumpOn: on,
      gardenRunSec: on ? _state.gardenRunSec : 0,
    ));
    _tick();
    return const CmdResult.success();
  }

  @override
  Future<CmdResult> setEstop(bool on) async {
    final res = await _simulateRoundTrip();
    if (!res.ok) return res;

    _emit(_state.copyWith(
      estop: on,
      dailyMode: ChannelMode.off,
      gardenMode: ChannelMode.off,
      dailyManualTank: null,
      dailySource: null,
      gardenPumpOn: false,
      dailyRunSec: 0,
      gardenRunSec: 0,
    ));
    if (on) {
      _emitEvent('ESTOP');
    }
    _tick();
    return const CmdResult.success();
  }

  @override
  Future<void> postTime() async {
    _emit(_state.copyWith(timeSynced: true));
  }

  @override
  Future<List<DeviceEvent>> fetchEvents(int since, {int? boot}) async {
    return _eventsHistory.where((e) => e.id > since).toList();
  }

  @override
  Future<Usage> fetchUsage() async {
    return Usage(
      groundSec: _state.use[0],
      rainSec: _state.use[1],
      recycleSec: _state.use[2],
      timeSynced: _state.timeSynced,
    );
  }

  @override
  Future<Info> fetchInfo() async {
    return Info(
      id: _state.id.isNotEmpty ? _state.id : 'ESP32_MOCK_01',
      fw: _state.fw.isNotEmpty ? _state.fw : '2.0.0-mock',
      build: 'mock',
      ssid: 'SmartWater_ESP32',
      ip: '127.0.0.1',
    );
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
    if (_state.dailyMode != ChannelMode.off ||
        _state.gardenMode != ChannelMode.off) {
      return const CmdResult.failure('BUSY_CAL');
    }
    if (empty != null && full != null && (empty - full) < 5.0) {
      return const CmdResult.failure('BAD_VALUE');
    }

    var cfg = _state.cfg;
    if (tank != null && tank >= 0 && tank < 3 && empty != null && full != null) {
      final emptyCm = List<double>.from(cfg.emptyCm)..[tank] = empty;
      final fullCm = List<double>.from(cfg.fullCm)..[tank] = full;
      final cal = List<bool>.from(cfg.calibrated)..[tank] = true;
      cfg = cfg.copyWith(emptyCm: emptyCm, fullCm: fullCm, calibrated: cal);
    }
    if (soilDry != null && soilWet != null) {
      cfg = cfg.copyWith(
        soilDry: soilDry,
        soilWet: soilWet,
        soilCalibrated: true,
      );
    }
    _emit(_state.copyWith(cfg: cfg));
    return const CmdResult.success();
  }

  @override
  Stream<double?> liveDistance(TankId t) =>
      state.map((s) => s.distanceForTank(t));

  @override
  Future<Calibration> fetchCalibration() async => _state.cal;

  @override
  Future<CalResult> tare(Set<TankId> tanks) async {
    if (_state.dailyMode != ChannelMode.off || _state.gardenMode != ChannelMode.off) {
      return const CalResult.failure('BUSY_CAL');
    }
    final res = <CalTankResult>[];
    for (final t in tanks) {
      res.add(CalTankResult(
        tank: t.indexZeroBased,
        emptyCm: 12.0,
        fullCm: 3.8,
        spreadCm: 0.1,
        samples: 21,
        levelNow: 0.0,
      ));
    }
    return CalResult.success(res);
  }

  @override
  Future<CalResult> captureFull(Set<TankId> tanks) async {
    if (_state.dailyMode != ChannelMode.off || _state.gardenMode != ChannelMode.off) {
      return const CalResult.failure('BUSY_CAL');
    }
    return const CalResult.success();
  }

  @override
  Future<CalResult> setHeight(TankId tank, double heightCm) async {
    if (_state.dailyMode != ChannelMode.off || _state.gardenMode != ChannelMode.off) {
      return const CalResult.failure('BUSY_CAL');
    }
    if (heightCm < 3.0) {
      return const CalResult.failure('HEIGHT_TOO_SMALL');
    }
    return const CalResult.success();
  }

  @override
  Future<CalResult> setCalibration(TankId tank, double emptyCm, double fullCm) async {
    if (_state.dailyMode != ChannelMode.off || _state.gardenMode != ChannelMode.off) {
      return const CalResult.failure('BUSY_CAL');
    }
    if (emptyCm - fullCm < 3.0) {
      return const CalResult.failure('HEIGHT_TOO_SMALL');
    }
    return const CalResult.success();
  }

  @override
  Future<CalResult> resetCalibration(Set<TankId> tanks) async {
    return const CalResult.success();
  }

  @override
  Future<CalResult> captureSoil(bool isDry) async {
    return const CalResult.success();
  }

  void triggerScenario(MockScenario scenario) {
    _activeScenario = scenario;
    _simulateTimeout = false;

    switch (scenario) {
      case MockScenario.normal:
        _emitConnection(ConnectionStatus.connected);
        _emit(_state.copyWith(
          ground: 78,
          rain: 100,
          recycle: 37,
          groundStatus: TankStatus.ok,
          rainStatus: TankStatus.full,
          recycleStatus: TankStatus.ok,
          soil: 52,
          soilStatus: 'OK',
          dailyMode: ChannelMode.auto,
          gardenMode: ChannelMode.off,
          dailySource: TankId.ground,
          gardenPumpOn: false,
          estop: false,
          online: true,
          connectionStatus: ConnectionStatus.connected,
          alert: 'DAILY SUPPLY ACTIVE',
        ));
        break;

      case MockScenario.bothRunning:
        _emitConnection(ConnectionStatus.connected);
        _emit(_state.copyWith(
          ground: 78,
          rain: 90,
          recycle: 50,
          groundStatus: TankStatus.ok,
          rainStatus: TankStatus.full,
          recycleStatus: TankStatus.ok,
          soil: 30,
          soilStatus: 'DRY',
          dailyMode: ChannelMode.auto,
          gardenMode: ChannelMode.auto,
          dailySource: TankId.ground,
          gardenPumpOn: true,
          estop: false,
          online: true,
          connectionStatus: ConnectionStatus.connected,
          alert: 'DAILY & GARDEN ACTIVE',
        ));
        break;

      case MockScenario.groundLow:
        _emit(_state.copyWith(
          ground: 8,
          groundStatus: TankStatus.low,
          dailySource: TankId.rain,
          alert: 'GROUND LOW - SWITCHED TO RAIN',
        ));
        break;

      case MockScenario.recycleLow:
        _emit(_state.copyWith(
          recycle: 5,
          recycleStatus: TankStatus.low,
          gardenPumpOn: false,
          alert: 'RECYCLE LOW',
        ));
        break;

      case MockScenario.rainSensorFault:
        _emit(_state.copyWith(
          rain: null,
          rainStatus: TankStatus.fault,
          alert: 'RAIN SENSOR FAULT',
        ));
        break;

      case MockScenario.recycleUncalibrated:
        _emit(_state.copyWith(
          recycle: null,
          recycleStatus: TankStatus.fault,
          cfg: _state.cfg.copyWith(calibrated: [true, true, false]),
          alert: 'RECYCLE NOT CALIBRATED',
        ));
        break;

      case MockScenario.soilSensorError:
        _emit(_state.copyWith(
          soil: null,
          soilStatus: 'FAULT',
          alert: 'SOIL SENSOR ERROR',
        ));
        break;

      case MockScenario.gardenTimeout:
        _gardenLocked = true;
        _gardenCooldownRemaining = 1800;
        _emit(_state.copyWith(
          gardenPumpOn: false,
          gardenRunSec: 0,
          alert: 'GARDEN TIMEOUT',
        ));
        break;

      case MockScenario.deviceOffline:
        _emitConnection(ConnectionStatus.disconnected);
        _emit(_state.copyWith(
          online: false,
          connectionStatus: ConnectionStatus.disconnected,
          alert: 'DEVICE OFFLINE',
        ));
        break;

      case MockScenario.emergencyStop:
        _emit(_state.copyWith(
          estop: true,
          dailyMode: ChannelMode.off,
          gardenMode: ChannelMode.off,
          dailyManualTank: null,
          dailySource: null,
          gardenPumpOn: false,
          alert: 'EMERGENCY STOP ACTIVE',
        ));
        break;

      case MockScenario.commandTimeout:
        _simulateTimeout = true;
        break;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _tickerTimer?.cancel();
    _stateController.close();
    _eventController.close();
    _connectionController.close();
  }
}
