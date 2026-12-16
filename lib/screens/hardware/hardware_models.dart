/// Per-tank and system configuration limits from ESP32 state payload `cfg`
class HardwareConfig {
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

  const HardwareConfig({
    this.low = 10,
    this.rec = 20,
    this.full = 90,
    this.fullClear = 85,
    this.maxRun = 600,
    this.soilDry = 35,
    this.soilWet = 55,
    this.emptyCm = const [20.0, 20.0, 20.0],
    this.fullCm = const [2.0, 2.0, 2.0],
    this.calibrated = const [false, false, false],
    this.soilCalibrated = false,
  });

  factory HardwareConfig.fromJson(dynamic raw) {
    if (raw is! Map) return const HardwareConfig();
    final json = raw;

    int parseInt(dynamic v, int fallback) {
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v) ?? fallback;
      return fallback;
    }

    double parseDouble(dynamic v, double fallback) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? fallback;
      return fallback;
    }

    List<double> parseDoubleList(dynamic list, List<double> fallback) {
      if (list is List) {
        final parsed = list.map((e) => parseDouble(e, 0.0)).toList();
        return List<double>.generate(
          3,
          (i) => i < parsed.length ? parsed[i] : fallback[i],
          growable: false,
        );
      }
      return fallback;
    }

    List<bool> parseBoolList(dynamic list, List<bool> fallback) {
      if (list is List) {
        final parsed = list
            .map((e) => e == true || e == 'true' || e == 1 || e == '1')
            .toList();
        return List<bool>.generate(
          3,
          (i) => i < parsed.length ? parsed[i] : fallback[i],
          growable: false,
        );
      }
      return fallback;
    }

    return HardwareConfig(
      low: parseInt(json['low'], 10),
      rec: parseInt(json['rec'], 20),
      full: parseInt(json['full'], 90),
      fullClear: parseInt(json['fullClear'], 85),
      maxRun: parseInt(json['maxRun'], 600),
      soilDry: parseInt(json['soilDry'], 35),
      soilWet: parseInt(json['soilWet'], 55),
      emptyCm: parseDoubleList(json['emptyCm'], const [20.0, 20.0, 20.0]),
      fullCm: parseDoubleList(json['fullCm'], const [2.0, 2.0, 2.0]),
      calibrated: parseBoolList(json['calibrated'], const [false, false, false]),
      soilCalibrated: json['soilCalibrated'] == true ||
          json['soilCalibrated'] == 'true' ||
          json['soilCalibrated'] == 1 ||
          json['soilCalibrated'] == '1',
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

  HardwareConfig copyWith({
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
    return HardwareConfig(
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

/// Comprehensive hardware state model parsed defensively from ESP32 state payload
class HardwareStateData {
  final String id;
  final String fw;
  final String build;
  final int uptimeSec;
  final int clients;
  final bool timeSynced;
  final String ssid;
  final String ip;
  final HardwareConfig cfg;
  final double gd;
  final double rd;
  final double cd;
  final int soilRaw;
  final int ds;
  final bool gp;
  final int seq;
  final int dm;
  final int gm;
  final int dt;
  final int dRun;
  final int gRun;
  final int? g;
  final int? r;
  final int? c;
  final String gs;
  final String rs;
  final String cs;
  final int? soil;
  final String soilSt;
  final List<bool> full;
  final bool estop;
  final String alert;
  final String alertCode;
  final int lastEvt;
  final bool online;
  final String connectionState; // 'connected', 'connecting', 'disconnected', 'stale'
  final DateTime? lastMessageTime;
  final bool hasReceivedState;

  const HardwareStateData({
    this.id = '',
    this.fw = '',
    this.build = '',
    this.uptimeSec = 0,
    this.clients = 0,
    this.timeSynced = false,
    this.ssid = '',
    this.ip = '',
    this.cfg = const HardwareConfig(),
    this.gd = -1.0,
    this.rd = -1.0,
    this.cd = -1.0,
    this.soilRaw = -1,
    this.ds = 0,
    this.gp = false,
    this.seq = 0,
    this.dm = 0,
    this.gm = 0,
    this.dt = 0,
    this.dRun = 0,
    this.gRun = 0,
    this.g,
    this.r,
    this.c,
    this.gs = '--',
    this.rs = '--',
    this.cs = '--',
    this.soil,
    this.soilSt = '--',
    this.full = const [false, false, false],
    this.estop = false,
    this.alert = '',
    this.alertCode = '',
    this.lastEvt = 0,
    this.online = false,
    this.connectionState = 'disconnected',
    this.lastMessageTime,
    this.hasReceivedState = false,
  });

  bool get isOffline => !online || connectionState == 'disconnected';
  bool get isStale => connectionState == 'stale';

  /// Calibration is disabled unless dm == 0 and gm == 0 and not offline
  bool get canCalibrate => !isOffline && dm == 0 && gm == 0;

  String? get calibrationDisabledReason {
    if (isOffline) return 'Device offline';
    if (dm != 0 || gm != 0) return 'Turn both channels Off before calibrating';
    return null;
  }

  int? get messageAgeMs {
    final last = lastMessageTime;
    if (last == null) return null;
    final diff = DateTime.now().difference(last).inMilliseconds;
    return diff < 0 ? 0 : diff;
  }

  String get messageAgeText {
    final age = messageAgeMs;
    if (age == null) return '--';
    return '$age ms';
  }

  String get lastUpdatedClockText {
    final last = lastMessageTime;
    if (last == null) return '--:--:--';
    final h = last.hour.toString().padLeft(2, '0');
    final m = last.minute.toString().padLeft(2, '0');
    final s = last.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String get deviceIdText => id.isNotEmpty ? id : '--';
  String get firmwareVersionText => fw.isNotEmpty ? fw : '--';
  String get wifiNetworkText => ssid.isNotEmpty ? ssid : '--';
  String get connectedPhonesText => hasReceivedState ? '$clients' : '--';
  String get timeSyncText => hasReceivedState ? (timeSynced ? 'Yes' : 'No') : '--';

  String get formattedUptime {
    if (!hasReceivedState && uptimeSec == 0) return '--';
    final hours = uptimeSec ~/ 3600;
    final minutes = (uptimeSec % 3600) ~/ 60;
    return '${hours}h ${minutes}m';
  }

  String get lowCutoffText => '${cfg.low}% (Recovers at ${cfg.rec}%)';
  String get fullAlertText => '${cfg.full}% (Re-arms below ${cfg.fullClear}%)';
  String get maxRuntimeText {
    final mins = cfg.maxRun ~/ 60;
    return mins == 1 ? '1 minute' : '$mins minutes';
  }

  String get soilThresholdsText => 'Dry ${cfg.soilDry}% - Wet ${cfg.soilWet}%';

  double distanceForTank(int tankIndex) {
    switch (tankIndex) {
      case 0:
        return gd;
      case 1:
        return rd;
      case 2:
        return cd;
      default:
        return -1.0;
    }
  }

  String get dailyRelayLabel {
    switch (ds) {
      case 1:
        return '1 (Ground ON)';
      case 2:
        return '2 (Rain ON)';
      default:
        return '0 (OFF)';
    }
  }

  String get gardenRelayLabel => gp ? 'true (Recycle ON)' : 'false (OFF)';

  static String channelModeLabel(int mode) {
    switch (mode) {
      case 1:
        return 'Auto';
      case 2:
        return 'Manual';
      default:
        return 'Off';
    }
  }

  /// Defensive JSON parser for WebSocket and HTTP /api/state responses
  factory HardwareStateData.fromJson(
    Map<String, dynamic> json, {
    String? fallbackId,
    String? fallbackFw,
    String? fallbackBuild,
    String? fallbackSsid,
    String? fallbackIp,
    String? connectionState,
    DateTime? lastMessageTime,
  }) {
    int parseInt(dynamic v, int fallback) {
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v) ?? fallback;
      return fallback;
    }

    int? parseNullableInt(dynamic v) {
      if (v == null) return null;
      if (v is num) {
        final i = v.toInt();
        return i < 0 ? null : i;
      }
      if (v is String) {
        final i = int.tryParse(v);
        if (i == null || i < 0) return null;
        return i;
      }
      return null;
    }

    double parseDouble(dynamic v, double fallback) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? fallback;
      return fallback;
    }

    bool parseBool(dynamic v, bool fallback) {
      if (v is bool) return v;
      if (v is String) {
        final lower = v.toLowerCase();
        if (lower == 'true' || lower == '1' || lower == 'yes') return true;
        if (lower == 'false' || lower == '0' || lower == 'no') return false;
      }
      if (v is num) return v != 0;
      return fallback;
    }

    List<bool> parseFullList(dynamic list) {
      if (list is List) {
        final parsed =
            list.map((e) => e == true || e == 'true' || e == 1).toList();
        return List<bool>.generate(
          3,
          (i) => i < parsed.length ? parsed[i] : false,
          growable: false,
        );
      }
      return const [false, false, false];
    }

    final parsedId = json['id']?.toString() ?? '';
    final parsedFw = json['fw']?.toString() ?? '';
    final parsedSsid = json['ssid']?.toString() ?? '';
    final parsedIp = json['ip']?.toString() ?? '';
    final parsedBuild = json['build']?.toString() ?? '';

    return HardwareStateData(
      id: parsedId.isNotEmpty ? parsedId : (fallbackId ?? ''),
      fw: parsedFw.isNotEmpty ? parsedFw : (fallbackFw ?? ''),
      build: parsedBuild.isNotEmpty ? parsedBuild : (fallbackBuild ?? ''),
      uptimeSec: parseInt(json['up'] ?? json['uptimeSec'], 0),
      clients: parseInt(json['clients'], 0),
      timeSynced: parseBool(json['timeSynced'], false),
      ssid: parsedSsid.isNotEmpty ? parsedSsid : (fallbackSsid ?? ''),
      ip: parsedIp.isNotEmpty ? parsedIp : (fallbackIp ?? ''),
      cfg: HardwareConfig.fromJson(json['cfg']),
      gd: parseDouble(json['gd'], -1.0),
      rd: parseDouble(json['rd'], -1.0),
      cd: parseDouble(json['cd'], -1.0),
      soilRaw: parseInt(json['soilRaw'], -1),
      ds: parseInt(json['ds'], 0),
      gp: parseBool(json['gp'], false),
      seq: parseInt(json['seq'], 0),
      dm: parseInt(json['dm'], 0),
      gm: parseInt(json['gm'], 0),
      dt: parseInt(json['dt'], 0),
      dRun: parseInt(json['dRun'], 0),
      gRun: parseInt(json['gRun'], 0),
      g: parseNullableInt(json['g']),
      r: parseNullableInt(json['r']),
      c: parseNullableInt(json['c']),
      gs: json['gs']?.toString() ?? '--',
      rs: json['rs']?.toString() ?? '--',
      cs: json['cs']?.toString() ?? '--',
      soil: parseNullableInt(json['soil']),
      soilSt: json['soilSt']?.toString() ?? '--',
      full: parseFullList(json['full']),
      estop: parseBool(json['estop'], false),
      alert: json['alert']?.toString() ?? '',
      alertCode: json['alertCode']?.toString() ?? '',
      lastEvt: parseInt(json['lastEvt'], 0),
      online: parseBool(json['online'], true),
      connectionState: connectionState ?? 'connected',
      lastMessageTime: lastMessageTime ?? DateTime.now(),
      hasReceivedState: true,
    );
  }

  HardwareStateData copyWith({
    String? id,
    String? fw,
    String? build,
    int? uptimeSec,
    int? clients,
    bool? timeSynced,
    String? ssid,
    String? ip,
    HardwareConfig? cfg,
    double? gd,
    double? rd,
    double? cd,
    int? soilRaw,
    int? ds,
    bool? gp,
    int? seq,
    int? dm,
    int? gm,
    int? dt,
    int? dRun,
    int? gRun,
    int? g,
    int? r,
    int? c,
    String? gs,
    String? rs,
    String? cs,
    int? soil,
    String? soilSt,
    List<bool>? full,
    bool? estop,
    String? alert,
    String? alertCode,
    int? lastEvt,
    bool? online,
    String? connectionState,
    DateTime? lastMessageTime,
    bool? hasReceivedState,
  }) {
    return HardwareStateData(
      id: id ?? this.id,
      fw: fw ?? this.fw,
      build: build ?? this.build,
      uptimeSec: uptimeSec ?? this.uptimeSec,
      clients: clients ?? this.clients,
      timeSynced: timeSynced ?? this.timeSynced,
      ssid: ssid ?? this.ssid,
      ip: ip ?? this.ip,
      cfg: cfg ?? this.cfg,
      gd: gd ?? this.gd,
      rd: rd ?? this.rd,
      cd: cd ?? this.cd,
      soilRaw: soilRaw ?? this.soilRaw,
      ds: ds ?? this.ds,
      gp: gp ?? this.gp,
      seq: seq ?? this.seq,
      dm: dm ?? this.dm,
      gm: gm ?? this.gm,
      dt: dt ?? this.dt,
      dRun: dRun ?? this.dRun,
      gRun: gRun ?? this.gRun,
      g: g ?? this.g,
      r: r ?? this.r,
      c: c ?? this.c,
      gs: gs ?? this.gs,
      rs: rs ?? this.rs,
      cs: cs ?? this.cs,
      soil: soil ?? this.soil,
      soilSt: soilSt ?? this.soilSt,
      full: full ?? this.full,
      estop: estop ?? this.estop,
      alert: alert ?? this.alert,
      alertCode: alertCode ?? this.alertCode,
      lastEvt: lastEvt ?? this.lastEvt,
      online: online ?? this.online,
      connectionState: connectionState ?? this.connectionState,
      lastMessageTime: lastMessageTime ?? this.lastMessageTime,
      hasReceivedState: hasReceivedState ?? this.hasReceivedState,
    );
  }
}
