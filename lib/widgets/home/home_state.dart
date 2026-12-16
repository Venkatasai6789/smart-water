import 'package:intl/intl.dart';
import '../../models/device_state.dart';

enum ConnectionStateMode {
  connected,
  stale,
  disconnected,
}

enum TankChipState {
  fault,
  full,
  running,
  low,
  ok,
  uncal,
}

enum SoilChipState {
  dry,
  ok,
  wet,
  fault,
}

enum HomeBannerSeverity {
  info,
  warning,
  danger,
}

class HomeBannerData {
  final HomeBannerSeverity severity;
  final String message;
  final String? actionLabel;
  final bool isCalibration;

  const HomeBannerData({
    required this.severity,
    required this.message,
    this.actionLabel,
    this.isCalibration = false,
  });
}

/// Unified, defensive state model for the Home tab representing Contract 2.4.
class HomeState {
  final int? ground;
  final int? rain;
  final int? recycle;

  final TankHealth groundHealth;
  final TankHealth rainHealth;
  final TankHealth recycleHealth;

  final List<bool> full; // [ground, rain, recycle]

  final int? soil;
  final String soilStatus; // DRY / OK / WET / FAULT / UNKNOWN

  final int dm; // Daily mode: 0 off, 1 auto, 2 manual
  final int gm; // Garden mode: 0 off, 1 auto, 2 manual
  final int dt; // Manual daily tank: 0 none, 1 ground, 2 rain
  final int ds; // Daily source running: 0 none, 1 ground, 2 rain
  final bool gp; // Recycle pump running
  final bool estop;

  final String alert;
  final String alertCode;
  final int dRun;
  final int gRun;

  final int useGround; // Runtime seconds today
  final int useRain;
  final int useRecycle;

  final bool timeSynced;
  final int lowThreshold;
  final int soilDry;
  final int soilWet;

  final bool online;
  final ConnectionStateMode? connectionOverride;
  final DateTime? lastSeen;
  final bool isLoaded;
  final DateTime now;

  const HomeState({
    required this.ground,
    required this.rain,
    required this.recycle,
    required this.groundHealth,
    required this.rainHealth,
    required this.recycleHealth,
    required this.full,
    required this.soil,
    required this.soilStatus,
    required this.dm,
    required this.gm,
    required this.dt,
    required this.ds,
    required this.gp,
    required this.estop,
    required this.alert,
    required this.alertCode,
    required this.dRun,
    required this.gRun,
    required this.useGround,
    required this.useRain,
    required this.useRecycle,
    required this.timeSynced,
    this.lowThreshold = 10,
    required this.soilDry,
    required this.soilWet,
    required this.online,
    this.connectionOverride,
    required this.lastSeen,
    required this.isLoaded,
    required this.now,
  });

  /// Factory constructor parsing from service state or json
  factory HomeState.from({
    required dynamic rawState,
    bool isLoaded = true,
    ConnectionStatus? connectionStatus,
    DateTime? lastSeenOverride,
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();

    if (rawState == null || !isLoaded) {
      return HomeState.skeleton(now: currentTime);
    }

    if (rawState is Map<String, dynamic>) {
      return HomeState.fromJson(
        rawState,
        now: currentTime,
        isLoaded: isLoaded,
        connectionStatus: connectionStatus,
        lastSeenOverride: lastSeenOverride,
      );
    }

    // Try extracting from dynamic object (supports Contract 2.4 fields or legacy DeviceState)
    return HomeState.fromDynamic(
      rawState,
      now: currentTime,
      isLoaded: isLoaded,
      connectionStatus: connectionStatus,
      lastSeenOverride: lastSeenOverride,
    );
  }

  factory HomeState.skeleton({DateTime? now}) {
    final currentTime = now ?? DateTime.now();
    return HomeState(
      ground: null,
      rain: null,
      recycle: null,
      groundHealth: TankHealth.ok,
      rainHealth: TankHealth.ok,
      recycleHealth: TankHealth.ok,
      full: const [false, false, false],
      soil: null,
      soilStatus: 'OK',
      dm: 0,
      gm: 0,
      dt: 0,
      ds: 0,
      gp: false,
      estop: false,
      alert: '',
      alertCode: '',
      dRun: 0,
      gRun: 0,
      useGround: 0,
      useRain: 0,
      useRecycle: 0,
      timeSynced: true,
      lowThreshold: 10,
      soilDry: 35,
      soilWet: 55,
      online: false,
      lastSeen: null,
      isLoaded: false,
      now: currentTime,
    );
  }

  factory HomeState.fromJson(
    Map<String, dynamic> json, {
    DateTime? now,
    bool isLoaded = true,
    ConnectionStatus? connectionStatus,
    DateTime? lastSeenOverride,
  }) {
    final currentTime = now ?? DateTime.now();

    // Cfg (parse before health/soil fallbacks so low/soilDry/soilWet are known)
    int lowThresh = 10;
    int sDry = 35;
    int sWet = 55;
    final cfgObj = json['cfg'];
    if (cfgObj is Map) {
      lowThresh = (cfgObj['low'] is num)
          ? (cfgObj['low'] as num).toInt()
          : (int.tryParse(cfgObj['low']?.toString() ?? '10') ?? 10);
      sDry = (cfgObj['soilDry'] is num)
          ? (cfgObj['soilDry'] as num).toInt()
          : (int.tryParse(cfgObj['soilDry']?.toString() ?? '35') ?? 35);
      sWet = (cfgObj['soilWet'] is num)
          ? (cfgObj['soilWet'] as num).toInt()
          : (int.tryParse(cfgObj['soilWet']?.toString() ?? '55') ?? 55);
    }

    TankHealth parseHealth(dynamic v, int? level) {
      final s = v?.toString().toUpperCase() ?? 'OK';
      if (s == 'UNCALIBRATED') return TankHealth.uncalibrated;
      if (s == 'FAULT' || level == null || level < 0) return TankHealth.fault;
      if (s == 'LOW' || level < lowThresh) return TankHealth.low;
      return TankHealth.ok;
    }

    int? parseLevel(dynamic val) {
      if (val == null) return null;
      if (val is num) {
        final n = val.toInt();
        return n < 0 ? null : n.clamp(0, 100);
      }
      final numVal = int.tryParse(val.toString());
      if (numVal == null || numVal < 0) return null;
      return numVal.clamp(0, 100);
    }

    final g = parseLevel(json['g']);
    final r = parseLevel(json['r']);
    final c = parseLevel(json['c']);

    final gsStr = json['gs']?.toString().toUpperCase();
    final rsStr = json['rs']?.toString().toUpperCase();
    final csStr = json['cs']?.toString().toUpperCase();

    final gh = parseHealth(gsStr, g);
    final rh = parseHealth(rsStr, r);
    final ch = parseHealth(csStr, c);

    final rawFull = json['full'];
    List<bool> fullList;
    if (rawFull is List && rawFull.length >= 3) {
      fullList = [
        rawFull[0] == true || rawFull[0] == 1 || gsStr == 'FULL',
        rawFull[1] == true || rawFull[1] == 1 || rsStr == 'FULL',
        rawFull[2] == true || rawFull[2] == 1 || csStr == 'FULL',
      ];
    } else {
      fullList = [
        gsStr == 'FULL' || (g != null && g >= 90),
        rsStr == 'FULL' || (r != null && r >= 90),
        csStr == 'FULL' || (c != null && c >= 90),
      ];
    }

    final soilVal = parseLevel(json['soil']);
    final rawSoilSt = json['soilSt']?.toString().toUpperCase().trim();
    final String soilStStr;
    if (rawSoilSt != null && rawSoilSt.isNotEmpty) {
      soilStStr = rawSoilSt;
    } else if (soilVal == null) {
      soilStStr = 'FAULT';
    } else if (soilVal <= sDry) {
      soilStStr = 'DRY';
    } else if (soilVal >= sWet) {
      soilStStr = 'WET';
    } else {
      soilStStr = 'OK';
    }

    // Daily & Garden modes
    int dmVal = 0;
    if (json.containsKey('dm')) {
      dmVal = int.tryParse(json['dm'].toString()) ?? 0;
    } else if (json.containsKey('mode')) {
      final m = json['mode'];
      if (m == 1 || m == '1' || m.toString().toUpperCase() == 'DAILY') {
        final isAuto = json['ctl'] == 0 || json['ctl'] == '0' || json['control'] == 0;
        dmVal = isAuto ? 1 : 2;
      }
    }

    int gmVal = 0;
    if (json.containsKey('gm')) {
      gmVal = int.tryParse(json['gm'].toString()) ?? 0;
    } else if (json.containsKey('mode')) {
      final m = json['mode'];
      if (m == 2 || m == '2' || m.toString().toUpperCase() == 'GARDEN') {
        final isAuto = json['ctl'] == 0 || json['ctl'] == '0' || json['control'] == 0;
        gmVal = isAuto ? 1 : 2;
      }
    }

    final dtVal = int.tryParse(json['dt']?.toString() ?? '0') ?? 0;

    // ds running: 0 none, 1 Ground, 2 Rain
    int dsVal = 0;
    if (json.containsKey('ds')) {
      dsVal = int.tryParse(json['ds'].toString()) ?? 0;
    } else if (json['src'] == 1) {
      dsVal = (json['pump'] == true || json['pump_on'] == true) ? 1 : 0;
    } else if (json['src'] == 2) {
      dsVal = (json['pump'] == true || json['pump_on'] == true) ? 2 : 0;
    }

    // gp running: Recycle pump
    bool gpVal = false;
    if (json.containsKey('gp')) {
      gpVal = json['gp'] == true || json['gp'] == 1 || json['gp'] == '1';
    } else if (json['src'] == 3) {
      gpVal = json['pump'] == true || json['pump_on'] == true;
    }

    final estopVal = json['estop'] == true || json['estop'] == 1;
    final alertStr = json['alert']?.toString() ?? '';
    final alertCodeStr = json['alertCode']?.toString() ?? '';

    // Usage
    int ug = 0;
    int ur = 0;
    int uc = 0;
    final useObj = json['use'];
    if (useObj is Map) {
      ug = int.tryParse(useObj['g']?.toString() ?? '0') ?? 0;
      ur = int.tryParse(useObj['r']?.toString() ?? '0') ?? 0;
      uc = int.tryParse(useObj['c']?.toString() ?? '0') ?? 0;
    } else if (json.containsKey('runSec')) {
      ug = int.tryParse(json['runSec'].toString()) ?? 0;
    }

    final timeSyncedVal = json['timeSynced'] as bool? ?? true;

    final onlineVal = json['online'] as bool? ?? true;

    ConnectionStateMode? connOverride;
    if (connectionStatus != null) {
      connOverride = _mapConnectionStatus(connectionStatus);
    }

    DateTime? parsedJsonLastSeen;
    final rawLastSeen = json['lastSeen'];
    if (rawLastSeen is DateTime) {
      parsedJsonLastSeen = rawLastSeen;
    } else if (rawLastSeen is int) {
      parsedJsonLastSeen = rawLastSeen > 1000000000000
          ? DateTime.fromMillisecondsSinceEpoch(rawLastSeen)
          : DateTime.fromMillisecondsSinceEpoch(rawLastSeen * 1000);
    } else if (rawLastSeen is String) {
      parsedJsonLastSeen = DateTime.tryParse(rawLastSeen);
    }

    final parsedLastSeen =
        lastSeenOverride ?? parsedJsonLastSeen ?? (onlineVal ? currentTime : null);

    return HomeState(
      ground: g,
      rain: r,
      recycle: c,
      groundHealth: gh,
      rainHealth: rh,
      recycleHealth: ch,
      full: fullList,
      soil: soilVal,
      soilStatus: soilStStr,
      dm: dmVal,
      gm: gmVal,
      dt: dtVal,
      ds: dsVal,
      gp: gpVal,
      estop: estopVal,
      alert: alertStr,
      alertCode: alertCodeStr,
      dRun: int.tryParse(json['dRun']?.toString() ?? '0') ?? 0,
      gRun: int.tryParse(json['gRun']?.toString() ?? '0') ?? 0,
      useGround: ug,
      useRain: ur,
      useRecycle: uc,
      timeSynced: timeSyncedVal,
      lowThreshold: lowThresh,
      soilDry: sDry,
      soilWet: sWet,
      online: onlineVal,
      connectionOverride: connOverride,
      lastSeen: parsedLastSeen,
      isLoaded: isLoaded,
      now: currentTime,
    );
  }

  static ConnectionStateMode _mapConnectionStatus(ConnectionStatus status) {
    switch (status) {
      case ConnectionStatus.connected:
        return ConnectionStateMode.connected;
      case ConnectionStatus.stale:
        return ConnectionStateMode.stale;
      case ConnectionStatus.disconnected:
      case ConnectionStatus.connecting:
        return ConnectionStateMode.disconnected;
    }
  }

  factory HomeState.fromDynamic(
    dynamic s, {
    DateTime? now,
    bool isLoaded = true,
    ConnectionStatus? connectionStatus,
    DateTime? lastSeenOverride,
  }) {
    final currentTime = now ?? DateTime.now();

    int parseInt(dynamic v, [int fallback = 0]) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v) ?? fallback;
      return fallback;
    }

    int parseModeVal(dynamic v) {
      if (v is ChannelMode) return v.value;
      if (v is int) return v;
      if (v is num) return v.toInt();
      final str = v?.toString().toLowerCase().trim();
      if (str == '1' || str == 'auto') return 1;
      if (str == '2' || str == 'manual') return 2;
      return 0;
    }

    int? sanitizePct(dynamic v) {
      if (v == null) return null;
      final n = v is num ? v.toInt() : int.tryParse(v.toString());
      if (n == null || n < 0) return null;
      return n.clamp(0, 100);
    }

    try {
      if (s is DeviceState) {
        final dynamic dyn = s;

        int? g = sanitizePct(s.ground);
        int? r = sanitizePct(s.rain);
        int? c = sanitizePct(s.recycle);
        int? soilVal = sanitizePct(s.soil);

        try {
          if (dyn.g != null) g = sanitizePct(dyn.g);
        } catch (_) {}
        try {
          if (dyn.r != null) r = sanitizePct(dyn.r);
        } catch (_) {}
        try {
          if (dyn.c != null) c = sanitizePct(dyn.c);
        } catch (_) {}

        int dm = 0;
        int gm = 0;
        int dt = 0;
        int ds = 0;
        bool gp = false;
        List<bool> full = [
          g != null && g >= 90,
          r != null && r >= 90,
          c != null && c >= 90,
        ];
        int ug = 0;
        int ur = 0;
        int uc = 0;
        bool timeSynced = true;
        int lowThresh = 10;
        int sDry = 35;
        int sWet = 55;
        String alertCode = '';
        int dRun = s.runSec;
        int gRun = 0;
        ConnectionStateMode? connOverride =
            connectionStatus != null ? _mapConnectionStatus(connectionStatus) : null;

        try {
          final dynDm = dyn.dm;
          if (dynDm != null) {
            dm = parseModeVal(dynDm);
          } else if (s.mode == OperatingMode.daily) {
            dm = s.control == ControlMode.auto ? 1 : 2;
          }
        } catch (_) {
          if (s.mode == OperatingMode.daily) {
            dm = s.control == ControlMode.auto ? 1 : 2;
          }
        }

        try {
          final dynGm = dyn.gm;
          if (dynGm != null) {
            gm = parseModeVal(dynGm);
          } else if (s.mode == OperatingMode.garden) {
            gm = s.control == ControlMode.auto ? 1 : 2;
          }
        } catch (_) {
          if (s.mode == OperatingMode.garden) {
            gm = s.control == ControlMode.auto ? 1 : 2;
          }
        }

        try {
          final dynDt = dyn.dt;
          if (dynDt is TankId) {
            dt = dynDt.contractValue;
          } else if (dynDt != null) {
            dt = parseInt(dynDt);
          }
        } catch (_) {}

        try {
          final dynDs = dyn.ds;
          if (dynDs is TankId) {
            ds = dynDs.contractValue;
          } else if (dynDs != null) {
            ds = parseInt(dynDs);
          } else if (s.pumpOn) {
            if (s.activeSource == TankId.ground) ds = 1;
            if (s.activeSource == TankId.rain) ds = 2;
          }
        } catch (_) {
          if (s.pumpOn) {
            if (s.activeSource == TankId.ground) ds = 1;
            if (s.activeSource == TankId.rain) ds = 2;
          }
        }

        try {
          final dynGp = dyn.gp;
          if (dynGp is bool) {
            gp = dynGp;
          } else if (dynGp != null) {
            gp = dynGp == 1 || dynGp == '1' || dynGp == 'true';
          } else if (s.pumpOn && s.activeSource == TankId.recycle) {
            gp = true;
          }
        } catch (_) {
          if (s.pumpOn && s.activeSource == TankId.recycle) {
            gp = true;
          }
        }

        try {
          final dynFull = dyn.full;
          if (dynFull is List && dynFull.length >= 3) {
            full = [
              dynFull[0] == true || dynFull[0] == 1,
              dynFull[1] == true || dynFull[1] == 1,
              dynFull[2] == true || dynFull[2] == 1,
            ];
          }
        } catch (_) {}

        try {
          if (dyn.gs?.toString().toUpperCase() == 'FULL') full[0] = true;
        } catch (_) {}
        try {
          if (dyn.rs?.toString().toUpperCase() == 'FULL') full[1] = true;
        } catch (_) {}
        try {
          if (dyn.cs?.toString().toUpperCase() == 'FULL') full[2] = true;
        } catch (_) {}

        try {
          final dynUse = dyn.use;
          if (dynUse is List && dynUse.length >= 3) {
            ug = parseInt(dynUse[0]);
            ur = parseInt(dynUse[1]);
            uc = parseInt(dynUse[2]);
          } else if (dynUse is Map) {
            ug = parseInt(dynUse['g']);
            ur = parseInt(dynUse['r']);
            uc = parseInt(dynUse['c']);
          } else if (dynUse != null) {
            ug = parseInt(dynUse.g);
            ur = parseInt(dynUse.r);
            uc = parseInt(dynUse.c);
          }
        } catch (_) {}

        try {
          if (ug == 0 && dyn.useGround != null) ug = parseInt(dyn.useGround);
          if (ur == 0 && dyn.useRain != null) ur = parseInt(dyn.useRain);
          if (uc == 0 && dyn.useRecycle != null) uc = parseInt(dyn.useRecycle);
        } catch (_) {}

        try {
          if (dyn.dRun != null) dRun = parseInt(dyn.dRun);
        } catch (_) {}
        try {
          if (dyn.gRun != null) gRun = parseInt(dyn.gRun);
        } catch (_) {}

        try {
          final dynTs = dyn.timeSynced;
          if (dynTs is bool) timeSynced = dynTs;
        } catch (_) {}

        try {
          final dynCode = dyn.alertCode;
          if (dynCode != null) alertCode = dynCode.toString();
        } catch (_) {}

        try {
          final dynCfg = dyn.cfg;
          if (dynCfg is Map) {
            lowThresh = parseInt(dynCfg['low'], 10);
            sDry = parseInt(dynCfg['soilDry'], 35);
            sWet = parseInt(dynCfg['soilWet'], 55);
          } else if (dynCfg != null) {
            lowThresh = parseInt(dynCfg.low, 10);
            sDry = parseInt(dynCfg.soilDry, 35);
            sWet = parseInt(dynCfg.soilWet, 55);
          }
        } catch (_) {}

        if (connOverride == null) {
          try {
            final dynConn = dyn.connectionStatus;
            if (dynConn is ConnectionStatus) {
              connOverride = _mapConnectionStatus(dynConn);
            }
          } catch (_) {}
        }

        DateTime? resolvedLastSeen = lastSeenOverride ?? s.lastSeen;
        try {
          resolvedLastSeen ??= dyn.lastStateAt as DateTime?;
        } catch (_) {}

        return HomeState(
          ground: g,
          rain: r,
          recycle: c,
          groundHealth: g == null ? TankHealth.fault : s.groundHealth,
          rainHealth: r == null ? TankHealth.fault : s.rainHealth,
          recycleHealth: c == null ? TankHealth.fault : s.recycleHealth,
          full: full,
          soil: soilVal,
          soilStatus: s.soilStatus,
          dm: dm,
          gm: gm,
          dt: dt,
          ds: ds,
          gp: gp,
          estop: s.estop,
          alert: s.alert,
          alertCode: alertCode,
          dRun: dRun,
          gRun: gRun,
          useGround: ug,
          useRain: ur,
          useRecycle: uc,
          timeSynced: timeSynced,
          lowThreshold: lowThresh,
          soilDry: sDry,
          soilWet: sWet,
          online: s.online,
          connectionOverride: connOverride,
          lastSeen: resolvedLastSeen ?? (s.online ? currentTime : null),
          isLoaded: isLoaded,
          now: currentTime,
        );
      }
    } catch (_) {}

    return HomeState.skeleton(now: currentTime);
  }

  // --- Computed UI Helpers ---

  /// Connection status: connected (green), stale (amber), disconnected (red)
  ConnectionStateMode get connectionStatus {
    if (connectionOverride != null) return connectionOverride!;
    if (!online) return ConnectionStateMode.disconnected;
    if (lastSeen == null) return ConnectionStateMode.connected;
    final age = now.difference(lastSeen!).inSeconds;
    if (age >= 15) return ConnectionStateMode.disconnected;
    if (age >= 5) return ConnectionStateMode.stale;
    return ConnectionStateMode.connected;
  }

  bool get isOfflineOrStale =>
      connectionStatus == ConnectionStateMode.disconnected ||
      connectionStatus == ConnectionStateMode.stale;

  /// Greeting chip running count: N = (ds != 0 ? 1 : 0) + (gp ? 1 : 0)
  int get runningPumpCount => (ds != 0 ? 1 : 0) + (gp ? 1 : 0);

  /// Greeting chip pump label
  String get greetingPumpsText {
    final n = runningPumpCount;
    if (n == 0) return 'No pumps running';
    if (n == 1) return '1 pump running';
    return '$n pumps running';
  }

  /// Water Tanks mode chip: "Daily {Off|Auto|Manual} - Garden {Off|Auto|Manual}"
  String get waterTanksModeChipText {
    final dStr = _modeName(dm);
    final gStr = _modeName(gm);
    return 'Daily $dStr - Garden $gStr';
  }

  static String _modeName(int m) {
    switch (m) {
      case 1:
        return 'Auto';
      case 2:
        return 'Manual';
      case 0:
      default:
        return 'Off';
    }
  }

  /// Manifold supplying pill:
  /// "Supplying: Rain", "Supplying: Recycle (Garden)", "Supplying: Ground + Recycle", else "Idle".
  String get supplyingText {
    if (ds == 1 && gp) {
      return 'Supplying: Ground + Recycle';
    } else if (ds == 2 && gp) {
      return 'Supplying: Rain + Recycle';
    } else if (ds == 1) {
      return 'Supplying: Ground';
    } else if (ds == 2) {
      return 'Supplying: Rain';
    } else if (gp) {
      return 'Supplying: Recycle (Garden)';
    } else {
      return 'Idle';
    }
  }

  /// Status chip for a given tank
  /// UNCAL grey; FAULT grey; FULL green (full[i]); RUNNING lime when on; LOW orange; OK none.
  TankChipState chipForTank(TankId tank) {
    switch (tank) {
      case TankId.ground:
        if (groundHealth == TankHealth.uncalibrated) return TankChipState.uncal;
        if (groundHealth == TankHealth.fault || ground == null) return TankChipState.fault;
        if (full.isNotEmpty && full[0]) return TankChipState.full;
        if (ds == 1) return TankChipState.running;
        if (groundHealth == TankHealth.low || ground! <= lowThreshold) return TankChipState.low;
        return TankChipState.ok;
      case TankId.rain:
        if (rainHealth == TankHealth.uncalibrated) return TankChipState.uncal;
        if (rainHealth == TankHealth.fault || rain == null) return TankChipState.fault;
        if (full.length > 1 && full[1]) return TankChipState.full;
        if (ds == 2) return TankChipState.running;
        if (rainHealth == TankHealth.low || rain! <= lowThreshold) return TankChipState.low;
        return TankChipState.ok;
      case TankId.recycle:
        if (recycleHealth == TankHealth.uncalibrated) return TankChipState.uncal;
        if (recycleHealth == TankHealth.fault || recycle == null) return TankChipState.fault;
        if (full.length > 2 && full[2]) return TankChipState.full;
        if (gp) return TankChipState.running;
        if (recycleHealth == TankHealth.low || recycle! <= lowThreshold) return TankChipState.low;
        return TankChipState.ok;
    }
  }

  /// Whether pipe flow animates for tank
  bool isPipeFlowActive(TankId tank) {
    switch (tank) {
      case TankId.ground:
        return ds == 1;
      case TankId.rain:
        return ds == 2;
      case TankId.recycle:
        return gp;
    }
  }

  /// Switch value for pump rows: switch value from isPumpOn
  bool isPumpOn(TankId tank) {
    switch (tank) {
      case TankId.ground:
        return ds == 1;
      case TankId.rain:
        return ds == 2;
      case TankId.recycle:
        return gp;
    }
  }

  /// Priority lock reason per CONTRACT 2.9:
  /// Emergency stop; Device offline;
  /// for Ground/Rain: Daily off -> "Set Daily to Manual first", Daily auto -> "Auto is ON", tank fault -> "Tank sensor fault", tank low -> "Tank low";
  /// for Recycle: Garden off -> "Set Garden to Manual first", Garden auto -> "Auto is ON", tank fault, tank low. Recycle is labelled "Garden only".
  String? lockReason(TankId tank) {
    if (estop) {
      return 'Emergency stop is active';
    }

    if (isOfflineOrStale) {
      return 'Device offline';
    }

    if (tank == TankId.ground) {
      if (dm == 0) return 'Set Daily to Manual first';
      if (dm == 1) return 'Auto is ON';
      if (groundHealth == TankHealth.fault || ground == null) return 'Tank sensor fault';
      if (groundHealth == TankHealth.low || ground! < lowThreshold) return 'Tank low';
      return null;
    }

    if (tank == TankId.rain) {
      if (dm == 0) return 'Set Daily to Manual first';
      if (dm == 1) return 'Auto is ON';
      if (rainHealth == TankHealth.fault || rain == null) return 'Tank sensor fault';
      if (rainHealth == TankHealth.low || rain! < lowThreshold) return 'Tank low';
      return null;
    }

    if (tank == TankId.recycle) {
      if (gm == 0) return 'Set Garden to Manual first';
      if (gm == 1) return 'Auto is ON';
      if (recycleHealth == TankHealth.fault || recycle == null) return 'Tank sensor fault';
      if (recycleHealth == TankHealth.low || recycle! < lowThreshold) return 'Tank low';
      return null;
    }

    return null;
  }

  bool isTankLocked(TankId tank) => lockReason(tank) != null;

  /// Subtitle for the pump rows
  String pumpRowSubtitle(TankId tank) {
    final reason = lockReason(tank);
    if (reason != null) return reason;

    if (tank == TankId.recycle) {
      return 'Garden only';
    }

    final level = tank == TankId.ground ? ground : rain;
    final health = tank == TankId.ground ? groundHealth : rainHealth;
    return '${level ?? 0}% • ${health.label}';
  }

  /// Soil status chip: DRY orange, OK green, WET blue, FAULT grey
  SoilChipState get soilChip {
    final st = soilStatus.toUpperCase().trim();
    if (st == 'FAULT' || st == 'UNKNOWN' || soil == null) return SoilChipState.fault;
    if (st == 'DRY') return SoilChipState.dry;
    if (st == 'WET') return SoilChipState.wet;
    if (st == 'OK') return SoilChipState.ok;
    if (soil! <= soilDry) return SoilChipState.dry;
    if (soil! >= soilWet) return SoilChipState.wet;
    return SoilChipState.ok;
  }

  /// Global banner resolution:
  /// disconnected, stale, e-stop, sensor faults, alertCode warnings
  /// (Recycle low, Garden timeout, Garden waits, etc.)
  HomeBannerData? get globalBanner {
    if (!isLoaded) return null;

    if (connectionStatus == ConnectionStateMode.disconnected) {
      final timePart = lastSeen != null ? ' • Last updated ${formatLastUpdated()}' : '';
      return HomeBannerData(
        severity: HomeBannerSeverity.danger,
        message: 'Device disconnected$timePart',
      );
    }

    if (estop) {
      return const HomeBannerData(
        severity: HomeBannerSeverity.danger,
        message: 'Emergency stop active. All pumps physically halted.',
      );
    }

    if (connectionStatus == ConnectionStateMode.stale) {
      return HomeBannerData(
        severity: HomeBannerSeverity.warning,
        message: 'Connection stale • Last updated ${formatLastUpdated()}',
      );
    }

    final uncalibratedTanks = <String>[];
    if (groundHealth == TankHealth.uncalibrated) uncalibratedTanks.add('Ground');
    if (rainHealth == TankHealth.uncalibrated) uncalibratedTanks.add('Rain');
    if (recycleHealth == TankHealth.uncalibrated) uncalibratedTanks.add('Recycle');

    final faultedSensors = <String>[];
    if (groundHealth == TankHealth.fault ||
        (ground == null && groundHealth != TankHealth.uncalibrated)) {
      faultedSensors.add('Ground');
    }
    if (rainHealth == TankHealth.fault ||
        (rain == null && rainHealth != TankHealth.uncalibrated)) {
      faultedSensors.add('Rain');
    }
    if (recycleHealth == TankHealth.fault ||
        (recycle == null && recycleHealth != TankHealth.uncalibrated)) {
      faultedSensors.add('Recycle');
    }
    if (soilChip == SoilChipState.fault) faultedSensors.add('Soil');

    final code = alertCode.toUpperCase().trim();
    if (faultedSensors.isNotEmpty || code.contains('SENSOR_FAULT') || code.contains('FAULT')) {
      final detail = faultedSensors.isNotEmpty
          ? 'Sensor fault (${faultedSensors.join(', ')}). Check sensor wiring.'
          : (alert.isNotEmpty ? alert : 'Sensor fault detected. Check wiring.');
      return HomeBannerData(
        severity: HomeBannerSeverity.danger,
        message: detail,
      );
    }

    if (uncalibratedTanks.isNotEmpty) {
      final text = uncalibratedTanks.length == 1
          ? '${uncalibratedTanks.first} tank not calibrated'
          : 'Tanks not calibrated (${uncalibratedTanks.join(', ')})';
      return HomeBannerData(
        severity: HomeBannerSeverity.warning,
        message: '$text. Tap to zero now.',
        actionLabel: 'Calibrate',
        isCalibration: true,
      );
    }

    if (code == 'GARDEN_TIMEOUT') {
      return const HomeBannerData(
        severity: HomeBannerSeverity.warning,
        message: 'Garden run timed out (10 min limit). Cooldown active.',
      );
    }

    if (code.contains('RECYCLE_LOW') || code == 'GARDEN_WAIT_RECYCLE') {
      return const HomeBannerData(
        severity: HomeBannerSeverity.warning,
        message: 'Recycle tank is low. Garden watering paused.',
      );
    }

    if (code.contains('GARDEN_WAIT') || code.contains('COOLDOWN')) {
      return HomeBannerData(
        severity: HomeBannerSeverity.warning,
        message: alert.isNotEmpty ? alert : 'Garden watering is waiting.',
      );
    }

    if (code == 'DAILY_LOW' || code == 'ALL_TANKS_LOW' || code == 'TANK_LOW') {
      return HomeBannerData(
        severity: HomeBannerSeverity.warning,
        message: alert.isNotEmpty ? alert : 'Tank level low. Supply paused.',
      );
    }

    // Ignore normal informational codes
    const infoCodes = {
      '',
      'OK',
      'IDLE',
      'NONE',
      'DAILY_ACTIVE',
      'GARDEN_ACTIVE',
      'SYSTEM_OFF',
    };
    if (!infoCodes.contains(code)) {
      return HomeBannerData(
        severity: HomeBannerSeverity.warning,
        message: alert.isNotEmpty ? alert : code.replaceAll('_', ' '),
      );
    }

    // Fallback structural checks if alertCode is not populated
    if (groundHealth == TankHealth.low && rainHealth == TankHealth.low && dm != 0) {
      return const HomeBannerData(
        severity: HomeBannerSeverity.warning,
        message: 'Ground and Rain tanks are low. Daily supply paused.',
      );
    }

    if (recycleHealth == TankHealth.low && gm == 1) {
      return const HomeBannerData(
        severity: HomeBannerSeverity.warning,
        message: 'Recycle tank is low. Garden Auto waiting.',
      );
    }

    return null;
  }

  /// Soil caption:
  /// DRY "Soil is dry, watering needed", OK "Soil moisture optimal", WET "Soil is wet"
  String get soilCaption {
    switch (soilChip) {
      case SoilChipState.dry:
        return 'Soil is dry, watering needed';
      case SoilChipState.wet:
        return 'Soil is wet';
      case SoilChipState.ok:
        return 'Soil moisture optimal';
      case SoilChipState.fault:
        return 'Check soil sensor';
    }
  }

  /// Usage formatter: under 60 s show "<1 min", else "X mins"
  static String formatUsage(int seconds) {
    if (seconds < 60) return '<1 min';
    return '${seconds ~/ 60} mins';
  }

  /// Formatted last updated string
  String formatLastUpdated() {
    if (lastSeen == null) return 'Never';
    return DateFormat('HH:mm:ss').format(lastSeen!);
  }
}
