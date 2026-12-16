import 'calibration.dart';
import 'enums.dart';

export 'calibration.dart';
export 'enums.dart';

const Object _unset = Object();

int? _parseIntOrNull(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim());
  return null;
}

double? _parseDoubleOrNull(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}

bool _parseBool(dynamic v, {bool fallback = false}) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final s = v.trim().toLowerCase();
    if (s == 'true' || s == '1') return true;
    if (s == 'false' || s == '0') return false;
  }
  return fallback;
}

/// Hardware configuration thresholds and calibration points per contract 2.4.
class DeviceConfig {
  final int low;
  final int rec;
  final int full;
  final int fullClear;
  final int maxRun;
  final int soilDry;
  final int soilWet;
  final List<double> emptyCm;
  final List<double> fullCm;
  final List<bool> calibrated;
  final bool soilCalibrated;

  const DeviceConfig({
    this.low = 10,
    this.rec = 20,
    this.full = 90,
    this.fullClear = 85,
    this.maxRun = 600,
    this.soilDry = 35,
    this.soilWet = 55,
    this.emptyCm = const [20.0, 20.0, 20.0],
    this.fullCm = const [2.0, 2.0, 2.0],
    this.calibrated = const [true, true, true],
    this.soilCalibrated = true,
  });

  factory DeviceConfig.fromJson(dynamic raw) {
    if (raw is! Map) return const DeviceConfig();
    final json = Map<String, dynamic>.from(raw);

    List<double> parseDoubles3(dynamic list, List<double> fallback) {
      if (list is! List) return fallback;
      return List<double>.generate(3, (i) {
        if (i < list.length) {
          return _parseDoubleOrNull(list[i]) ?? fallback[i];
        }
        return fallback[i];
      }, growable: false);
    }

    List<bool> parseBools3(dynamic list, List<bool> fallback) {
      if (list is! List) return fallback;
      return List<bool>.generate(3, (i) {
        if (i < list.length) {
          return _parseBool(list[i], fallback: fallback[i]);
        }
        return fallback[i];
      }, growable: false);
    }

    return DeviceConfig(
      low: _parseIntOrNull(json['low']) ?? 10,
      rec: _parseIntOrNull(json['rec']) ?? 20,
      full: _parseIntOrNull(json['full']) ?? 90,
      fullClear: _parseIntOrNull(json['fullClear']) ?? 85,
      maxRun: _parseIntOrNull(json['maxRun']) ?? 600,
      soilDry: _parseIntOrNull(json['soilDry']) ?? 35,
      soilWet: _parseIntOrNull(json['soilWet']) ?? 55,
      emptyCm: parseDoubles3(json['emptyCm'], const [20.0, 20.0, 20.0]),
      fullCm: parseDoubles3(json['fullCm'], const [2.0, 2.0, 2.0]),
      calibrated: parseBools3(json['calibrated'], const [true, true, true]),
      soilCalibrated: _parseBool(json['soilCalibrated'], fallback: true),
    );
  }

  Map<String, dynamic> toJson() => {
        'low': low,
        'rec': rec,
        'full': full,
        'fullClear': fullClear,
        'maxRun': maxRun,
        'soilDry': soilDry,
        'soilWet': soilWet,
        'emptyCm': emptyCm,
        'fullCm': fullCm,
        'calibrated': calibrated,
        'soilCalibrated': soilCalibrated,
      };

  DeviceConfig copyWith({
    int? low,
    int? rec,
    int? full,
    int? fullClear,
    int? maxRun,
    int? soilDry,
    int? soilWet,
    List<double>? emptyCm,
    List<double>? fullCm,
    List<bool>? calibrated,
    bool? soilCalibrated,
  }) {
    return DeviceConfig(
      low: low ?? this.low,
      rec: rec ?? this.rec,
      full: full ?? this.full,
      fullClear: fullClear ?? this.fullClear,
      maxRun: maxRun ?? this.maxRun,
      soilDry: soilDry ?? this.soilDry,
      soilWet: soilWet ?? this.soilWet,
      emptyCm: emptyCm ?? this.emptyCm,
      fullCm: fullCm ?? this.fullCm,
      calibrated: calibrated ?? this.calibrated,
      soilCalibrated: soilCalibrated ?? this.soilCalibrated,
    );
  }
}

typedef DeviceCfg = DeviceConfig;

/// Complete state representation of the Smart Water hardware per contract 2.4 & Logic v2.
class DeviceState {
  final int seq;

  /// Tank fill percentage (0..100), or null on sensor fault (`-1`).
  final int? ground;
  final int? rain;
  final int? recycle;

  /// Per-tank status (`OK`, `LOW`, `FULL`, `FAULT`).
  final TankStatus groundStatus;
  final TankStatus rainStatus;
  final TankStatus recycleStatus;

  /// Raw ultrasonic distances in cm, or null on fault (`-1`).
  final double? groundDistance;
  final double? rainDistance;
  final double? recycleDistance;

  /// Per-tank full latch (`[ground, rain, recycle]`).
  final List<bool> full;

  /// Soil moisture percentage (0..100), or null on fault (`-1`).
  final int? soil;
  final int? soilRaw;
  final String soilStatus; // DRY / OK / WET / FAULT / UNKNOWN

  /// Logic v2 independent channels.
  final ChannelMode dailyMode;
  final ChannelMode gardenMode;
  final TankId? dailyManualTank; // ground, rain, or null (never recycle)
  final TankId? dailySource; // currently running daily pump: ground, rain, or null
  final bool gardenPumpOn; // recycle pump running
  final bool estop;

  final String alert;
  final String alertCode;

  final int dailyRunSec;
  final int gardenRunSec;

  /// Today's runtime in seconds: `[ground, rain, recycle]`.
  final List<int> use;

  final int uptimeSec;
  final int clients;
  final bool timeSynced;
  final int lastEvt;
  final DeviceConfig cfg;
  final String fw;
  final String id;

  final int rssi;
  final bool online;
  final ConnectionStatus connectionStatus;
  final DateTime? lastSeen;

  /// Boot counter from NVS (boot in v1.1 state).
  final int boot;

  /// Float level percentages per tank, or null on fault/uncal (lv in v1.1 state).
  final List<double?> lv;

  /// Per-tank LOW latches (lowf in v1.1 state: on <= 10%, off >= 20%).
  final List<bool> lowf;

  /// Per-tank calibration metadata per Contract v1.1.
  final Calibration cal;

  /// Soil calibration metadata per Contract v1.1.
  final SoilCal soilCal;

  // Legacy overrides preserved solely for existing v1 UI/test compatibility.
  final TankHealth? _legacyGroundHealth;
  final TankHealth? _legacyRainHealth;
  final TankHealth? _legacyRecycleHealth;
  final OperatingMode? _legacyMode;
  final ControlMode? _legacyControl;

  const DeviceState({
    this.seq = 0,
    this.boot = 0,
    this.lv = const [null, null, null],
    this.lowf = const [false, false, false],
    this.cal = const Calibration(),
    this.soilCal = const SoilCal(),
    this.ground,
    this.rain,
    this.recycle,
    this.groundStatus = TankStatus.ok,
    this.rainStatus = TankStatus.ok,
    this.recycleStatus = TankStatus.ok,
    this.groundDistance,
    this.rainDistance,
    this.recycleDistance,
    this.full = const [false, false, false],
    this.soil,
    this.soilRaw,
    this.soilStatus = 'FAULT',
    this.dailyMode = ChannelMode.off,
    this.gardenMode = ChannelMode.off,
    this.dailyManualTank,
    this.dailySource,
    this.gardenPumpOn = false,
    this.estop = false,
    this.alert = '',
    this.alertCode = '',
    this.dailyRunSec = 0,
    this.gardenRunSec = 0,
    this.use = const [0, 0, 0],
    this.uptimeSec = 0,
    this.clients = 0,
    this.timeSynced = false,
    this.lastEvt = 0,
    this.cfg = const DeviceConfig(),
    this.fw = '',
    this.id = '',
    this.rssi = 0,
    this.online = false,
    ConnectionStatus? connectionStatus,
    this.lastSeen,
    TankHealth? groundHealth,
    TankHealth? rainHealth,
    TankHealth? recycleHealth,
    OperatingMode? mode,
    ControlMode? control,
    TankId? activeSource,
    bool? pumpOn,
    int? runSec,
  })  : connectionStatus = connectionStatus ??
            (online ? ConnectionStatus.connected : ConnectionStatus.disconnected), _legacyGroundHealth = groundHealth,
        _legacyRainHealth = rainHealth,
        _legacyRecycleHealth = recycleHealth,
        _legacyMode = mode,
        _legacyControl = control;

  /// Defensive factory parsing contract 2.4 JSON payloads (and legacy nested payloads).
  factory DeviceState.fromJson(
    Map<String, dynamic> json, {
    ConnectionStatus connectionStatus = ConnectionStatus.connected,
    DateTime? receivedAt,
  }) {
    final cfg = DeviceConfig.fromJson(json['cfg']);

    final tanks = json['tanks'] is Map
        ? Map<String, dynamic>.from(json['tanks'] as Map)
        : null;
    final soilObj = json['soil'] is Map
        ? Map<String, dynamic>.from(json['soil'] as Map)
        : null;

    int? parseLevel(dynamic raw) {
      final n = _parseIntOrNull(raw);
      if (n == null || n < 0) return null;
      return n.clamp(0, 100);
    }

    double? parseDistance(dynamic raw) {
      final d = _parseDoubleOrNull(raw);
      if (d == null || d < 0) return null;
      return d;
    }

    Map<String, dynamic>? nestedTank(String key) {
      final t = tanks?[key];
      return t is Map ? Map<String, dynamic>.from(t) : null;
    }

    final gMap = nestedTank('ground');
    final rMap = nestedTank('rain');
    final cMap = nestedTank('recycle');

    final gLevel = parseLevel(json['g'] ?? gMap?['pct']);
    final rLevel = parseLevel(json['r'] ?? rMap?['pct']);
    final cLevel = parseLevel(json['c'] ?? cMap?['pct']);

    final gsRaw = (json['gs'] ?? gMap?['status'])?.toString();
    final rsRaw = (json['rs'] ?? rMap?['status'])?.toString();
    final csRaw = (json['cs'] ?? cMap?['status'])?.toString();

    final rawFull = json['full'];
    final List<bool> fullList = rawFull is List
        ? List<bool>.generate(3, (i) {
            if (i < rawFull.length) return _parseBool(rawFull[i]);
            return false;
          }, growable: false)
        : List<bool>.unmodifiable([
            gLevel != null && gLevel >= cfg.full,
            rLevel != null && rLevel >= cfg.full,
            cLevel != null && cLevel >= cfg.full,
          ]);

    TankStatus resolveTankStatus(
      String? rawStatus,
      int? level,
      bool isFullLatch,
      int tankIndex,
    ) {
      final upper = rawStatus?.toUpperCase().trim() ?? '';
      if (upper == 'UNCAL' || upper == 'UNCALIBRATED') {
        return TankStatus.uncal;
      }
      if (upper == 'FAULT' || level == null) {
        return TankStatus.fault;
      }
      if (!cfg.calibrated[tankIndex]) {
        return TankStatus.fault;
      }
      if (upper == 'LOW' || level < cfg.low) {
        return TankStatus.low;
      }
      if (upper == 'FULL' || isFullLatch) {
        return TankStatus.full;
      }
      if (upper.isNotEmpty) {
        return TankStatus.fromString(upper);
      }
      return TankStatus.ok;
    }

    TankHealth? parseLegacyHealthOverride(String? rawStatus) {
      final upper = rawStatus?.toUpperCase().trim();
      if (upper == 'UNCALIBRATED') return TankHealth.uncalibrated;
      return null;
    }

    final gStatus = resolveTankStatus(gsRaw, gLevel, fullList[0], 0);
    final rStatus = resolveTankStatus(rsRaw, rLevel, fullList[1], 1);
    final cStatus = resolveTankStatus(csRaw, cLevel, fullList[2], 2);

    final gDist = parseDistance(json['gd'] ?? gMap?['cm']);
    final rDist = parseDistance(json['rd'] ?? rMap?['cm']);
    final cDist = parseDistance(json['cd'] ?? cMap?['cm']);

    final rawSoilPct = soilObj != null ? soilObj['pct'] : json['soil'];
    final soilLevel = parseLevel(rawSoilPct);
    final rawSoilAdc = _parseIntOrNull(json['soilRaw']);
    final soilAdc = (rawSoilAdc == null || rawSoilAdc < 0) ? null : rawSoilAdc;

    final rawSoilSt = (json['soilSt'] ?? soilObj?['status'])?.toString().trim();
    String resolvedSoilSt;
    if (soilLevel == null) {
      resolvedSoilSt =
          rawSoilSt != null && rawSoilSt.toUpperCase() == 'UNKNOWN'
              ? 'UNKNOWN'
              : 'FAULT';
    } else if (rawSoilSt != null && rawSoilSt.isNotEmpty) {
      resolvedSoilSt = rawSoilSt.toUpperCase();
    } else if (soilLevel <= cfg.soilDry) {
      resolvedSoilSt = 'DRY';
    } else if (soilLevel >= cfg.soilWet) {
      resolvedSoilSt = 'WET';
    } else {
      resolvedSoilSt = 'OK';
    }

    // Modes: Logic v2 (dm, gm) with legacy fallback (mode, ctl)
    ChannelMode dailyMode;
    ChannelMode gardenMode;
    if (json.containsKey('dm') || json.containsKey('gm')) {
      dailyMode = ChannelMode.fromInt(json['dm']);
      gardenMode = ChannelMode.fromInt(json['gm']);
    } else {
      final rawMode = json['mode'] ?? json['op_mode'];
      final rawCtl = json['ctl'] ?? json['control'];
      final isManual = rawCtl == 1 ||
          rawCtl == '1' ||
          rawCtl?.toString().toUpperCase() == 'MANUAL';
      final chMode = isManual ? ChannelMode.manual : ChannelMode.auto;
      final modeStr = rawMode?.toString().toUpperCase() ?? '';
      if (rawMode == 1 || modeStr == '1' || modeStr == 'DAILY') {
        dailyMode = chMode;
        gardenMode = ChannelMode.off;
      } else if (rawMode == 2 || modeStr == '2' || modeStr == 'GARDEN') {
        dailyMode = ChannelMode.off;
        gardenMode = chMode;
      } else {
        dailyMode = ChannelMode.off;
        gardenMode = ChannelMode.off;
      }
    }

    final dtTank = TankId.fromContractDailyValue(_parseIntOrNull(json['dt']));

    TankId? dsTank;
    if (json.containsKey('ds')) {
      dsTank = TankId.fromContractDailyValue(_parseIntOrNull(json['ds']));
    } else {
      final rawSrc = json['src'] ?? json['active_source'];
      final srcUpper = rawSrc?.toString().toUpperCase() ?? '';
      final pumpBool = _parseBool(json['pump'] ?? json['pump_on'], fallback: true);
      if (pumpBool) {
        if (rawSrc == 1 || srcUpper == '1' || srcUpper == 'GROUND') {
          dsTank = TankId.ground;
        } else if (rawSrc == 2 || srcUpper == '2' || srcUpper == 'RAIN') {
          dsTank = TankId.rain;
        }
      }
    }

    bool gardenPump;
    if (json.containsKey('gp')) {
      gardenPump = _parseBool(json['gp']);
    } else {
      final rawSrc = json['src'] ?? json['active_source'];
      final srcUpper = rawSrc?.toString().toUpperCase() ?? '';
      final pumpBool = _parseBool(json['pump'] ?? json['pump_on'], fallback: false);
      gardenPump = pumpBool &&
          (rawSrc == 3 || srcUpper == '3' || srcUpper == 'RECYCLE');
    }

    // Usage array [g, r, c]
    final rawUse = json['use'];
    List<int> useList;
    if (rawUse is Map) {
      useList = List<int>.unmodifiable([
        (_parseIntOrNull(rawUse['g']) ?? 0).clamp(0, 86400),
        (_parseIntOrNull(rawUse['r']) ?? 0).clamp(0, 86400),
        (_parseIntOrNull(rawUse['c']) ?? 0).clamp(0, 86400),
      ]);
    } else if (rawUse is List) {
      useList = List<int>.generate(3, (i) {
        if (i < rawUse.length) {
          return (_parseIntOrNull(rawUse[i]) ?? 0).clamp(0, 86400);
        }
        return 0;
      }, growable: false);
    } else {
      useList = const [0, 0, 0];
    }

    final dRunVal = _parseIntOrNull(json['dRun'] ?? json['runSec'] ?? json['run_sec']) ?? 0;
    final gRunVal = _parseIntOrNull(json['gRun']) ?? 0;
    final onlineVal = _parseBool(json['online'], fallback: connectionStatus != ConnectionStatus.disconnected);

    final rawLv = json['lv'];
    final List<double?> lvList = rawLv is List
        ? List<double?>.generate(3, (i) {
            if (i < rawLv.length && rawLv[i] is num) {
              final d = (rawLv[i] as num).toDouble();
              return d < 0 ? null : d;
            }
            return null;
          }, growable: false)
        : List<double?>.unmodifiable([
            gLevel?.toDouble(),
            rLevel?.toDouble(),
            cLevel?.toDouble(),
          ]);

    final rawLowf = json['lowf'];
    final List<bool> lowfList = rawLowf is List
        ? List<bool>.generate(3, (i) {
            if (i < rawLowf.length) return _parseBool(rawLowf[i]);
            return false;
          }, growable: false)
        : List<bool>.unmodifiable([
            gStatus == TankStatus.low,
            rStatus == TankStatus.low,
            cStatus == TankStatus.low,
          ]);

    final cal = Calibration.fromJson(
        json['cal'] is Map ? Map<String, dynamic>.from(json['cal'] as Map) : null);
    final soilCal = SoilCal.fromJson(
        json['soilCal'] is Map ? Map<String, dynamic>.from(json['soilCal'] as Map) : null);
    final bootVal = _parseIntOrNull(json['boot']) ?? 0;

    return DeviceState(
      seq: _parseIntOrNull(json['seq']) ?? 0,
      boot: bootVal,
      lv: lvList,
      lowf: lowfList,
      cal: cal,
      soilCal: soilCal,
      ground: gLevel,
      rain: rLevel,
      recycle: cLevel,
      groundStatus: gStatus,
      rainStatus: rStatus,
      recycleStatus: cStatus,
      groundDistance: gDist,
      rainDistance: rDist,
      recycleDistance: cDist,
      full: fullList,
      soil: soilLevel,
      soilRaw: soilAdc,
      soilStatus: resolvedSoilSt,
      dailyMode: dailyMode,
      gardenMode: gardenMode,
      dailyManualTank: dtTank,
      dailySource: dsTank,
      gardenPumpOn: gardenPump,
      estop: _parseBool(json['estop']),
      alert: json['alert']?.toString() ?? '',
      alertCode: json['alertCode']?.toString() ?? '',
      dailyRunSec: dRunVal < 0 ? 0 : dRunVal,
      gardenRunSec: gRunVal < 0 ? 0 : gRunVal,
      use: useList,
      uptimeSec: _parseIntOrNull(json['up'] ?? json['uptime_sec']) ?? 0,
      clients: _parseIntOrNull(json['clients']) ?? 0,
      timeSynced: _parseBool(json['timeSynced']),
      lastEvt: _parseIntOrNull(json['lastEvt']) ?? 0,
      cfg: cfg,
      fw: json['fw']?.toString() ?? '',
      id: json['id']?.toString() ?? '',
      rssi: _parseIntOrNull(json['rssi']) ?? 0,
      online: onlineVal,
      connectionStatus: onlineVal ? connectionStatus : ConnectionStatus.disconnected,
      lastSeen: receivedAt ?? DateTime.now(),
      groundHealth: parseLegacyHealthOverride(gsRaw),
      rainHealth: parseLegacyHealthOverride(rsRaw),
      recycleHealth: parseLegacyHealthOverride(csRaw),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      't': 'state',
      'seq': seq,
      'boot': boot,
      'lv': lv.map((v) => v ?? -1.0).toList(),
      'lowf': lowf,
      'cal': cal.toJson(),
      'soilCal': soilCal.toJson(),
      'g': ground ?? -1,
      'r': rain ?? -1,
      'c': recycle ?? -1,
      'gs': groundStatus.label,
      'rs': rainStatus.label,
      'cs': recycleStatus.label,
      'gd': groundDistance ?? -1,
      'rd': rainDistance ?? -1,
      'cd': recycleDistance ?? -1,
      'full': full,
      'soil': soil ?? -1,
      'soilRaw': soilRaw ?? -1,
      'soilSt': soilStatus,
      'dm': dm,
      'gm': gm,
      'dt': dt,
      'ds': ds,
      'gp': gardenPumpOn,
      'estop': estop,
      'alert': alert,
      'alertCode': alertCode,
      'dRun': dailyRunSec,
      'gRun': gardenRunSec,
      'use': {'g': use[0], 'r': use[1], 'c': use[2]},
      'up': uptimeSec,
      'clients': clients,
      'timeSynced': timeSynced,
      'lastEvt': lastEvt,
      'cfg': cfg.toJson(),
      'fw': fw,
      'id': id,
      'rssi': rssi,
      'online': online,
    };
  }

  DeviceState copyWith({
    int? seq,
    Object? ground = _unset,
    Object? rain = _unset,
    Object? recycle = _unset,
    TankStatus? groundStatus,
    TankStatus? rainStatus,
    TankStatus? recycleStatus,
    Object? groundDistance = _unset,
    Object? rainDistance = _unset,
    Object? recycleDistance = _unset,
    List<bool>? full,
    Object? soil = _unset,
    Object? soilRaw = _unset,
    String? soilStatus,
    ChannelMode? dailyMode,
    ChannelMode? gardenMode,
    Object? dailyManualTank = _unset,
    Object? dailySource = _unset,
    bool? gardenPumpOn,
    bool? estop,
    String? alert,
    String? alertCode,
    int? boot,
    List<double?>? lv,
    List<bool>? lowf,
    Calibration? cal,
    SoilCal? soilCal,
    int? dailyRunSec,
    int? gardenRunSec,
    List<int>? use,
    int? uptimeSec,
    int? clients,
    bool? timeSynced,
    int? lastEvt,
    DeviceConfig? cfg,
    String? fw,
    String? id,
    int? rssi,
    bool? online,
    ConnectionStatus? connectionStatus,
    Object? lastSeen = _unset,
    Object? groundHealth = _unset,
    Object? rainHealth = _unset,
    Object? recycleHealth = _unset,
    Object? mode = _unset,
    Object? control = _unset,
    Object? activeSource = _unset,
    bool? pumpOn,
    int? runSec,
  }) {
    final resolvedDailySource = dailySource != _unset
        ? dailySource as TankId?
        : (activeSource != _unset
            ? ((activeSource == TankId.ground || activeSource == TankId.rain)
                ? activeSource as TankId?
                : null)
            : this.dailySource);

    final resolvedGardenPump = gardenPumpOn ??
        (activeSource != _unset
            ? activeSource == TankId.recycle && (pumpOn ?? true)
            : this.gardenPumpOn);

    return DeviceState(
      seq: seq ?? this.seq,
      boot: boot ?? this.boot,
      lv: lv ?? this.lv,
      lowf: lowf ?? this.lowf,
      cal: cal ?? this.cal,
      soilCal: soilCal ?? this.soilCal,
      ground: ground != _unset ? ground as int? : this.ground,
      rain: rain != _unset ? rain as int? : this.rain,
      recycle: recycle != _unset ? recycle as int? : this.recycle,
      groundStatus: groundStatus ??
          (groundHealth != _unset && groundHealth != null
              ? _statusFromHealth(groundHealth as TankHealth)
              : this.groundStatus),
      rainStatus: rainStatus ??
          (rainHealth != _unset && rainHealth != null
              ? _statusFromHealth(rainHealth as TankHealth)
              : this.rainStatus),
      recycleStatus: recycleStatus ??
          (recycleHealth != _unset && recycleHealth != null
              ? _statusFromHealth(recycleHealth as TankHealth)
              : this.recycleStatus),
      groundDistance:
          groundDistance != _unset ? groundDistance as double? : this.groundDistance,
      rainDistance:
          rainDistance != _unset ? rainDistance as double? : this.rainDistance,
      recycleDistance: recycleDistance != _unset
          ? recycleDistance as double?
          : this.recycleDistance,
      full: full ?? this.full,
      soil: soil != _unset ? soil as int? : this.soil,
      soilRaw: soilRaw != _unset ? soilRaw as int? : this.soilRaw,
      soilStatus: soilStatus ?? this.soilStatus,
      dailyMode: dailyMode ?? this.dailyMode,
      gardenMode: gardenMode ?? this.gardenMode,
      dailyManualTank: dailyManualTank != _unset
          ? dailyManualTank as TankId?
          : this.dailyManualTank,
      dailySource: resolvedDailySource,
      gardenPumpOn: resolvedGardenPump,
      estop: estop ?? this.estop,
      alert: alert ?? this.alert,
      alertCode: alertCode ?? this.alertCode,
      dailyRunSec: dailyRunSec ?? runSec ?? this.dailyRunSec,
      gardenRunSec: gardenRunSec ?? this.gardenRunSec,
      use: use ?? this.use,
      uptimeSec: uptimeSec ?? this.uptimeSec,
      clients: clients ?? this.clients,
      timeSynced: timeSynced ?? this.timeSynced,
      lastEvt: lastEvt ?? this.lastEvt,
      cfg: cfg ?? this.cfg,
      fw: fw ?? this.fw,
      id: id ?? this.id,
      rssi: rssi ?? this.rssi,
      online: online ?? this.online,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      lastSeen: lastSeen != _unset ? lastSeen as DateTime? : this.lastSeen,
      groundHealth:
          groundHealth != _unset ? groundHealth as TankHealth? : _legacyGroundHealth,
      rainHealth:
          rainHealth != _unset ? rainHealth as TankHealth? : _legacyRainHealth,
      recycleHealth: recycleHealth != _unset
          ? recycleHealth as TankHealth?
          : _legacyRecycleHealth,
      mode: mode != _unset ? mode as OperatingMode? : _legacyMode,
      control: control != _unset ? control as ControlMode? : _legacyControl,
    );
  }

  static TankStatus _statusFromHealth(TankHealth h) {
    switch (h) {
      case TankHealth.low:
        return TankStatus.low;
      case TankHealth.fault:
      case TankHealth.uncalibrated:
        return TankStatus.fault;
      case TankHealth.ok:
        return TankStatus.ok;
    }
  }

  // --- Contract 2.4 Short Aliases ---
  int? get g => ground;
  int? get r => rain;
  int? get c => recycle;
  String get gs => groundStatus.label;
  String get rs => rainStatus.label;
  String get cs => recycleStatus.label;
  double? get gd => groundDistance;
  double? get rd => rainDistance;
  double? get cd => recycleDistance;
  int get dm => dailyMode.value;
  int get gm => gardenMode.value;
  int get dt => dailyManualTank == TankId.ground
      ? 1
      : (dailyManualTank == TankId.rain ? 2 : 0);
  int get ds => dailySource == TankId.ground
      ? 1
      : (dailySource == TankId.rain ? 2 : 0);
  bool get gp => gardenPumpOn;
  int get dRun => dailyRunSec;
  int get gRun => gardenRunSec;
  bool get isStale => connectionStatus == ConnectionStatus.stale;
  SoilStatus get soilStatusEnum => SoilStatus.fromString(soilStatus);

  // --- Helpers ---
  int? levelForTank(TankId id) {
    switch (id) {
      case TankId.ground:
        return ground;
      case TankId.rain:
        return rain;
      case TankId.recycle:
        return recycle;
    }
  }

  double? distanceForTank(TankId id) {
    switch (id) {
      case TankId.ground:
        return groundDistance;
      case TankId.rain:
        return rainDistance;
      case TankId.recycle:
        return recycleDistance;
    }
  }

  TankStatus tankStatus(TankId id) {
    switch (id) {
      case TankId.ground:
        return groundStatus;
      case TankId.rain:
        return rainStatus;
      case TankId.recycle:
        return recycleStatus;
    }
  }

  int useForTank(TankId id) => use[id.indexZeroBased];

  bool isPumpOn(TankId t) {
    if (estop || !online || connectionStatus == ConnectionStatus.disconnected) {
      return false;
    }
    switch (t) {
      case TankId.ground:
        return dailySource == TankId.ground;
      case TankId.rain:
        return dailySource == TankId.rain;
      case TankId.recycle:
        return gardenPumpOn;
    }
  }

  bool isTankLocked(TankId t) => lockReason(t) != null;

  /// Returns prioritized single-line lock reason per contract 2.9, or null if unlocked.
  String? lockReason(TankId t) {
    if (estop) {
      return 'Emergency stop';
    }

    if (!online || connectionStatus == ConnectionStatus.disconnected) {
      return 'Device offline';
    }

    final status = tankStatus(t);
    final level = levelForTank(t);

    if (t == TankId.ground || t == TankId.rain) {
      if (dailyMode == ChannelMode.off) {
        return 'Set Daily to Manual first';
      }
      if (dailyMode == ChannelMode.auto) {
        return 'Auto is ON';
      }
    } else {
      if (gardenMode == ChannelMode.off) {
        return 'Set Garden to Manual first';
      }
      if (gardenMode == ChannelMode.auto) {
        return 'Auto is ON';
      }
    }

    if (status == TankStatus.uncal) {
      return 'Tank not calibrated';
    }

    if (status == TankStatus.fault) {
      return 'Tank sensor fault';
    }

    if (status == TankStatus.low || (level != null && level <= cfg.low)) {
      return 'Tank low';
    }

    if (level == null && status != TankStatus.ok && status != TankStatus.full) {
      return 'Tank sensor fault';
    }

    return null;
  }

  double? floatLevelForTank(TankId id) {
    final idx = id.indexZeroBased;
    if (idx >= 0 && idx < lv.length) return lv[idx];
    return null;
  }

  bool isTankLowLatched(TankId id) {
    final idx = id.indexZeroBased;
    if (idx >= 0 && idx < lowf.length) return lowf[idx];
    return false;
  }

  bool isTankCalibrated(TankId id) {
    final idx = id.indexZeroBased;
    if (idx >= 0 && idx < cal.ok.length) return cal.ok[idx];
    return cfg.calibrated.length > idx && cfg.calibrated[idx];
  }

  TankCalibration calibrationForTank(TankId id) => cal.forTankId(id);

  // --- Legacy compatibility getters for untouched v1 screens ---
  TankHealth healthForTank(TankId id) {
    switch (id) {
      case TankId.ground:
        return groundHealth;
      case TankId.rain:
        return rainHealth;
      case TankId.recycle:
        return recycleHealth;
    }
  }

  TankHealth _healthFromStatus(TankStatus status, TankHealth? override, int idx) {
    if (override != null) return override;
    if (!cfg.calibrated[idx]) return TankHealth.uncalibrated;
    switch (status) {
      case TankStatus.uncal:
        return TankHealth.uncalibrated;
      case TankStatus.low:
        return TankHealth.low;
      case TankStatus.fault:
        return TankHealth.fault;
      case TankStatus.ok:
      case TankStatus.full:
        return TankHealth.ok;
    }
  }

  TankHealth get groundHealth =>
      _healthFromStatus(groundStatus, _legacyGroundHealth, 0);
  TankHealth get rainHealth =>
      _healthFromStatus(rainStatus, _legacyRainHealth, 1);
  TankHealth get recycleHealth =>
      _healthFromStatus(recycleStatus, _legacyRecycleHealth, 2);

  OperatingMode get mode {
    if (_legacyMode != null) return _legacyMode;
    if (dailyMode != ChannelMode.off) return OperatingMode.daily;
    if (gardenMode != ChannelMode.off) return OperatingMode.garden;
    return OperatingMode.off;
  }

  ControlMode get control {
    if (_legacyControl != null) return _legacyControl;
    if (dailyMode == ChannelMode.manual || gardenMode == ChannelMode.manual) {
      return ControlMode.manual;
    }
    return ControlMode.auto;
  }

  TankId? get activeSource =>
      dailySource ?? (gardenPumpOn ? TankId.recycle : null);

  bool get pumpOn => dailySource != null || gardenPumpOn;

  int get runSec => dailySource != null ? dailyRunSec : gardenRunSec;
}
