import '../../models/device_state.dart';

/// Threshold configuration parsed defensively from `cfg` in Contract 2.4.
class ControlConfig {
  final int low;
  final int rec;
  final int maxRun;
  final int soilDry;
  final int soilWet;

  const ControlConfig({
    this.low = 10,
    this.rec = 20,
    this.maxRun = 600,
    this.soilDry = 35,
    this.soilWet = 55,
  });

  factory ControlConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ControlConfig();
    return ControlConfig(
      low: _parseInt(json['low'], 10),
      rec: _parseInt(json['rec'], 20),
      maxRun: _parseInt(json['maxRun'], 600),
      soilDry: _parseInt(json['soilDry'], 35),
      soilWet: _parseInt(json['soilWet'], 55),
    );
  }

  factory ControlConfig.fromDynamic(dynamic raw) {
    if (raw == null) return const ControlConfig();
    if (raw is ControlConfig) return raw;
    if (raw is Map<String, dynamic>) return ControlConfig.fromJson(raw);
    if (raw is Map) {
      return ControlConfig.fromJson(
        raw.map((k, v) => MapEntry(k.toString(), v)),
      );
    }
    try {
      final d = raw as dynamic;
      return ControlConfig(
        low: _parseInt(d.low, 10),
        rec: _parseInt(d.rec, 20),
        maxRun: _parseInt(d.maxRun, 600),
        soilDry: _parseInt(d.soilDry, 35),
        soilWet: _parseInt(d.soilWet, 55),
      );
    } catch (_) {
      return const ControlConfig();
    }
  }

  static int _parseInt(dynamic v, int fallback) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim()) ?? fallback;
    return fallback;
  }
}

/// Defensive Logic v2 state snapshot for the Control tab per Contract 2.2 - 2.9.
class ControlStateData {
  final int dm; // Daily mode: 0 off, 1 auto, 2 manual
  final int gm; // Garden mode: 0 off, 1 auto, 2 manual
  final int dt; // Manual Daily tank: 0 none, 1 Ground, 2 Rain
  final int ds; // Daily source running: 0 none, 1 Ground, 2 Rain
  final bool gp; // Recycle pump running

  final int? ground;
  final int? rain;
  final int? recycle;

  final TankHealth groundHealth;
  final TankHealth rainHealth;
  final TankHealth recycleHealth;

  final int? soil;
  final String soilStatus;

  final int dRun;
  final int gRun;

  final bool estop;
  final bool online;
  final bool isStale;
  final DateTime? lastSeen;

  final String alert;
  final String alertCode;

  final ControlConfig cfg;

  const ControlStateData({
    this.dm = 0,
    this.gm = 0,
    this.dt = 0,
    this.ds = 0,
    this.gp = false,
    this.ground,
    this.rain,
    this.recycle,
    this.groundHealth = TankHealth.ok,
    this.rainHealth = TankHealth.ok,
    this.recycleHealth = TankHealth.ok,
    this.soil,
    this.soilStatus = 'OK',
    this.dRun = 0,
    this.gRun = 0,
    this.estop = false,
    this.online = true,
    this.isStale = false,
    this.lastSeen,
    this.alert = '',
    this.alertCode = '',
    this.cfg = const ControlConfig(),
  });

  /// Parses Contract 2.4 JSON payload defensively.
  factory ControlStateData.fromJson(
    Map<String, dynamic> json, {
    bool? online,
    bool? isStale,
    DateTime? lastSeen,
  }) {
    final cfg = json['cfg'] is Map
        ? ControlConfig.fromDynamic(json['cfg'])
        : const ControlConfig();

    final g = _parseNullableLevel(json['g']);
    final r = _parseNullableLevel(json['r']);
    final c = _parseNullableLevel(json['c']);

    final gh = _parseHealth(json['gs'], g, cfg.low);
    final rh = _parseHealth(json['rs'], r, cfg.low);
    final ch = _parseHealth(json['cs'], c, cfg.low);

    final soilVal = _parseNullableLevel(json['soil']);
    final soilSt = json['soilSt']?.toString().toUpperCase().trim() ??
        (soilVal == null ? 'FAULT' : 'OK');

    final dmVal = _clampRange(_parseInt(json['dm'], 0), 0, 2);
    final gmVal = _clampRange(_parseInt(json['gm'], 0), 0, 2);
    final dtVal = _clampRange(_parseInt(json['dt'], 0), 0, 2);
    final dsVal = _clampRange(_parseInt(json['ds'], 0), 0, 2);
    final gpVal = _parseBool(json['gp'], false);

    return ControlStateData(
      dm: dmVal,
      gm: gmVal,
      dt: dtVal,
      ds: dsVal,
      gp: gpVal,
      ground: g,
      rain: r,
      recycle: c,
      groundHealth: gh,
      rainHealth: rh,
      recycleHealth: ch,
      soil: soilVal,
      soilStatus: soilSt,
      dRun: _parseInt(json['dRun'], 0).clamp(0, 86400),
      gRun: _parseInt(json['gRun'], 0).clamp(0, 86400),
      estop: _parseBool(json['estop'], false),
      online: online ?? _parseBool(json['online'], true),
      isStale: isStale ?? false,
      lastSeen: lastSeen ?? _parseDateTime(json['lastSeen']),
      alert: json['alert']?.toString() ?? '',
      alertCode: json['alertCode']?.toString() ?? '',
      cfg: cfg,
    );
  }

  /// Adapts from Logic v2 `DeviceState` (once landed), `Map`, or legacy v1 `DeviceState`.
  factory ControlStateData.fromDynamic(
    dynamic raw, {
    dynamic connectionStatus,
  }) {
    if (raw == null) {
      return const ControlStateData(online: false);
    }
    if (raw is ControlStateData) return raw;
    if (raw is Map<String, dynamic>) {
      return ControlStateData.fromJson(raw);
    }
    if (raw is Map) {
      return ControlStateData.fromJson(
        raw.map((k, v) => MapEntry(k.toString(), v)),
      );
    }

    final d = raw as dynamic;
    ControlConfig cfg = const ControlConfig();
    try {
      cfg = ControlConfig.fromDynamic(d.cfg);
    } catch (_) {}

    int? g;
    int? r;
    int? c;
    try {
      g = _parseNullableLevel(d.g);
    } catch (_) {
      try {
        g = _parseNullableLevel(d.ground);
      } catch (_) {}
    }
    try {
      r = _parseNullableLevel(d.r);
    } catch (_) {
      try {
        r = _parseNullableLevel(d.rain);
      } catch (_) {}
    }
    try {
      c = _parseNullableLevel(d.c);
    } catch (_) {
      try {
        c = _parseNullableLevel(d.recycle);
      } catch (_) {}
    }

    TankHealth gh = TankHealth.ok;
    TankHealth rh = TankHealth.ok;
    TankHealth ch = TankHealth.ok;
    try {
      gh = _parseHealth(d.gs, g, cfg.low);
    } catch (_) {
      try {
        gh = d.groundHealth as TankHealth;
      } catch (_) {
        gh = _parseHealth(null, g, cfg.low);
      }
    }
    try {
      rh = _parseHealth(d.rs, r, cfg.low);
    } catch (_) {
      try {
        rh = d.rainHealth as TankHealth;
      } catch (_) {
        rh = _parseHealth(null, r, cfg.low);
      }
    }
    try {
      ch = _parseHealth(d.cs, c, cfg.low);
    } catch (_) {
      try {
        ch = d.recycleHealth as TankHealth;
      } catch (_) {
        ch = _parseHealth(null, c, cfg.low);
      }
    }

    int? soilVal;
    try {
      soilVal = _parseNullableLevel(d.soil);
    } catch (_) {}

    String soilSt = 'OK';
    try {
      soilSt = (d.soilSt ?? d.soilStatus)?.toString().toUpperCase().trim() ?? 'OK';
    } catch (_) {
      try {
        soilSt = d.soilStatus?.toString().toUpperCase().trim() ?? 'OK';
      } catch (_) {}
    }

    // Extract Logic v2 channel fields if present, else fall back to v1 DeviceState.
    int? dmVal;
    try {
      dmVal = _parseMode(d.dm);
    } catch (_) {}
    if (dmVal == null) {
      try {
        dmVal = _parseMode(d.dailyMode);
      } catch (_) {}
    }

    int? gmVal;
    try {
      gmVal = _parseMode(d.gm);
    } catch (_) {}
    if (gmVal == null) {
      try {
        gmVal = _parseMode(d.gardenMode);
      } catch (_) {}
    }

    int? dtVal;
    try {
      dtVal = _parseDailyTank(d.dt);
    } catch (_) {}
    if (dtVal == null) {
      try {
        dtVal = _parseDailyTank(d.dailyTarget);
      } catch (_) {}
    }

    int? dsVal;
    try {
      dsVal = _parseDailyTank(d.ds);
    } catch (_) {}
    if (dsVal == null) {
      try {
        dsVal = _parseDailyTank(d.dailySource);
      } catch (_) {}
    }

    bool? gpVal;
    try {
      gpVal = _parseBool(d.gp, false);
    } catch (_) {}
    if (gpVal == null) {
      try {
        gpVal = _parseBool(d.gardenPumpOn, false);
      } catch (_) {}
    }

    // Legacy v1 fallback when dm/gm are absent on DeviceState
    if ((dmVal == null || gmVal == null) && raw is DeviceState) {
      final isAuto = raw.control == ControlMode.auto;
      if (raw.mode == OperatingMode.daily) {
        dmVal ??= isAuto ? 1 : 2;
        gmVal ??= 0;
        if (dsVal == null) {
          if (raw.pumpOn && raw.activeSource == TankId.ground) {
            dsVal = 1;
          } else if (raw.pumpOn && raw.activeSource == TankId.rain) {
            dsVal = 2;
          } else {
            dsVal = 0;
          }
        }
        dtVal ??= isAuto ? 0 : dsVal;
        gpVal ??= false;
      } else if (raw.mode == OperatingMode.garden) {
        dmVal ??= 0;
        gmVal ??= isAuto ? 1 : 2;
        dsVal ??= 0;
        dtVal ??= 0;
        gpVal ??= raw.pumpOn && raw.activeSource == TankId.recycle;
      } else {
        dmVal ??= 0;
        gmVal ??= 0;
        dsVal ??= 0;
        dtVal ??= 0;
        gpVal ??= false;
      }
    }

    int dRunVal = 0;
    try {
      dRunVal = _parseInt(d.dRun, 0);
    } catch (_) {
      try {
        dRunVal = _parseInt(d.dailyRunSec, 0);
      } catch (_) {
        try {
          dRunVal = (dsVal ?? 0) != 0 ? _parseInt(d.runSec, 0) : 0;
        } catch (_) {}
      }
    }

    int gRunVal = 0;
    try {
      gRunVal = _parseInt(d.gRun, 0);
    } catch (_) {
      try {
        gRunVal = _parseInt(d.gardenRunSec, 0);
      } catch (_) {
        try {
          gRunVal = (gpVal ?? false) ? _parseInt(d.runSec, 0) : 0;
        } catch (_) {}
      }
    }

    bool estopVal = false;
    try {
      estopVal = _parseBool(d.estop, false);
    } catch (_) {}

    bool onlineVal = true;
    try {
      onlineVal = _parseBool(d.online, true);
    } catch (_) {}

    bool staleVal = false;
    if (connectionStatus != null) {
      final csStr = connectionStatus.toString().toLowerCase();
      if (csStr.contains('disconnected')) onlineVal = false;
      if (csStr.contains('stale')) staleVal = true;
    }
    try {
      final conn = d.connectionStatus?.toString().toLowerCase() ?? '';
      if (conn.contains('disconnected')) onlineVal = false;
      if (conn.contains('stale')) staleVal = true;
    } catch (_) {}
    try {
      if (d.isStale == true) staleVal = true;
    } catch (_) {}

    DateTime? lastSeenVal;
    try {
      lastSeenVal = d.lastSeen as DateTime?;
    } catch (_) {}

    String alertStr = '';
    try {
      alertStr = d.alert?.toString() ?? '';
    } catch (_) {}

    String alertCodeStr = '';
    try {
      alertCodeStr = d.alertCode?.toString() ?? '';
    } catch (_) {}

    return ControlStateData(
      dm: _clampRange(dmVal ?? 0, 0, 2),
      gm: _clampRange(gmVal ?? 0, 0, 2),
      dt: _clampRange(dtVal ?? 0, 0, 2),
      ds: _clampRange(dsVal ?? 0, 0, 2),
      gp: gpVal ?? false,
      ground: g,
      rain: r,
      recycle: c,
      groundHealth: gh,
      rainHealth: rh,
      recycleHealth: ch,
      soil: soilVal,
      soilStatus: soilSt,
      dRun: dRunVal < 0 ? 0 : dRunVal,
      gRun: gRunVal < 0 ? 0 : gRunVal,
      estop: estopVal,
      online: onlineVal,
      isStale: staleVal,
      lastSeen: lastSeenVal,
      alert: alertStr,
      alertCode: alertCodeStr,
      cfg: cfg,
    );
  }

  String get dailyModeLabel => modeLabel(dm);
  String get gardenModeLabel => modeLabel(gm);

  bool get anyPumpRunning => ds != 0 || gp;
  bool get runningTogether => ds != 0 && gp;

  /// Stop Pump button is enabled only when a manual pump is currently running.
  bool get hasManualPumpRunning =>
      !estop && online && ((dm == 2 && ds != 0) || (gm == 2 && gp));

  String get subtitle {
    final base = 'Daily $dailyModeLabel - Garden $gardenModeLabel';
    return anyPumpRunning ? '$base - Pump running' : base;
  }

  bool get isGardenRecycleWaiting {
    if (gm != 1) return false;
    final code = alertCode.toUpperCase().trim();
    if (code == 'RECYCLE_LOW' || code == 'GARDEN_RECYCLE_LOW') return true;
    final raw = alert.toUpperCase();
    return raw.contains('RECYCLE') && raw.contains('LOW');
  }

  bool get isGardenTimeout {
    final code = alertCode.toUpperCase().trim();
    if (code == 'GARDEN_TIMEOUT') return true;
    final raw = alert.toUpperCase();
    return raw.contains('GARDEN_TIMEOUT') || raw.contains('GARDEN TIMEOUT');
  }

  int? levelForTank(TankId tank) {
    switch (tank) {
      case TankId.ground:
        return ground;
      case TankId.rain:
        return rain;
      case TankId.recycle:
        return recycle;
    }
  }

  TankHealth healthForTank(TankId tank) {
    switch (tank) {
      case TankId.ground:
        return groundHealth;
      case TankId.rain:
        return rainHealth;
      case TankId.recycle:
        return recycleHealth;
    }
  }

  /// Priority lock reasons per Contract 2.9:
  /// Emergency stop; Device offline;
  /// Ground/Rain: Daily off -> "Set Daily to Manual first", Daily auto -> "Auto is ON",
  /// tank fault -> "Tank sensor fault", tank low -> "Tank low";
  /// Recycle: Garden off -> "Set Garden to Manual first", Garden auto -> "Auto is ON",
  /// tank fault -> "Tank sensor fault", tank low -> "Tank low".
  String? lockReason(TankId tank) {
    if (estop) {
      return 'Emergency stop is active';
    }
    if (!online) {
      return 'Device offline';
    }

    if (tank == TankId.ground || tank == TankId.rain) {
      if (dm == 0) return 'Set Daily to Manual first';
      if (dm == 1) return 'Auto is ON';
    } else {
      if (gm == 0) return 'Set Garden to Manual first';
      if (gm == 1) return 'Auto is ON';
    }

    final health = healthForTank(tank);
    final level = levelForTank(tank);

    if (health == TankHealth.fault || level == null) {
      return 'Tank sensor fault';
    }
    if (health == TankHealth.uncalibrated) {
      return 'Tank not calibrated';
    }
    if (health == TankHealth.low || level < cfg.low) {
      return 'Tank low';
    }

    return null;
  }

  bool isTankLocked(TankId tank) => lockReason(tank) != null;

  static String modeLabel(int mode) {
    switch (mode) {
      case 1:
        return 'Auto';
      case 2:
        return 'Manual';
      case 0:
      default:
        return 'Off';
    }
  }

  static String formatMmSs(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    final m = (safe ~/ 60).toString().padLeft(2, '0');
    final s = (safe % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// Maps Contract 2.5 command error codes to human-readable snackbar messages.
  static String mapErrorCode(String? code) {
    final normalized = (code ?? '').trim().toUpperCase();
    switch (normalized) {
      case 'DAILY_NOT_MANUAL':
        return 'Set Daily to Manual first.';
      case 'GARDEN_NOT_MANUAL':
        return 'Set Garden to Manual first.';
      case 'RECYCLE_GARDEN_ONLY':
        return 'Recycle tank is for Garden watering only.';
      case 'ESTOP_ACTIVE':
        return 'Emergency stop is active. Release it first.';
      case 'TANK_LOW':
        return 'Selected tank is too low to run.';
      case 'BAD_VALUE':
        return 'Invalid command value rejected by device.';
      case 'BUSY_CAL':
        return 'Device is calibrating. Finish calibration first.';
      case 'OFFLINE':
      case 'DEVICE_OFFLINE':
        return 'Device is offline. Cannot send command.';
      case 'TIMEOUT':
        return 'Device did not acknowledge in time (3s).';
      case '':
        return 'Command failed. Try again.';
      default:
        return 'Command rejected ($normalized).';
    }
  }

  static int _parseInt(dynamic v, int fallback) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim()) ?? fallback;
    return fallback;
  }

  static int _clampRange(int v, int min, int max) {
    if (v < min) return min;
    if (v > max) return max;
    return v;
  }

  static int? _parseNullableLevel(dynamic v) {
    if (v == null) return null;
    final parsed = v is num ? v.toInt() : int.tryParse(v.toString().trim());
    if (parsed == null || parsed < 0) return null;
    return parsed > 100 ? 100 : parsed;
  }

  static bool _parseBool(dynamic v, bool fallback) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) {
      final s = v.trim().toLowerCase();
      if (s == 'true' || s == '1') return true;
      if (s == 'false' || s == '0') return false;
    }
    return fallback;
  }

  static int? _parseMode(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is ChannelMode) return v.value;
    final s = v.toString().trim().toUpperCase();
    if (s == '0' || s == 'OFF' || s.endsWith('.OFF')) return 0;
    if (s == '1' || s == 'AUTO' || s.endsWith('.AUTO')) return 1;
    if (s == '2' || s == 'MANUAL' || s.endsWith('.MANUAL')) return 2;
    return null;
  }

  static int? _parseDailyTank(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is TankId) {
      if (v == TankId.ground) return 1;
      if (v == TankId.rain) return 2;
      return 0;
    }
    final s = v.toString().trim().toUpperCase();
    if (s == '1' || s == 'GROUND' || s.endsWith('.GROUND')) return 1;
    if (s == '2' || s == 'RAIN' || s.endsWith('.RAIN')) return 2;
    if (s == '0' || s == 'NONE' || s == 'OFF') return 0;
    return 0;
  }

  static TankHealth _parseHealth(dynamic v, int? level, int lowThreshold) {
    if (v is TankHealth) {
      if (v == TankHealth.fault || level == null) return TankHealth.fault;
      return v;
    }
    final s = v?.toString().toUpperCase().trim() ?? 'OK';
    if (s == 'UNCALIBRATED') return TankHealth.uncalibrated;
    if (s == 'FAULT' || level == null) return TankHealth.fault;
    if (s == 'LOW' || level < lowThreshold) return TankHealth.low;
    return TankHealth.ok;
  }

  static DateTime? _parseDateTime(dynamic v) {
    if (v is DateTime) return v;
    if (v is String) return DateTime.tryParse(v);
    return null;
  }
}
