import '../../providers/device_provider.dart';
import '../../services/device_service.dart';
import '../status_chip.dart';

/// Live data adapter mapping Contract 2.4–2.9 [DeviceState] and JSON payloads
/// for [TankDetailScreen].
class TankDetailData {
  final TankId tankId;
  final int? level; // 0..100, null on fault
  final String status; // 'OK', 'LOW', 'FULL', 'FAULT', 'UNCALIBRATED'
  final double? distanceCm; // in cm, null on fault or unavailable
  final bool isRunning;
  final bool isLocked;
  final String? lockReason;
  final String caption;
  final StatusChipType chipType;
  final String chipLabel;
  final StatusChipType sensorChipType;
  final String sensorChipLabel;
  final String priorityRuleText;
  final int cfgLow;
  final int cfgRec;
  final int cfgFull;
  final int cfgMaxRun;
  final String protectionLimitsCutoffText;
  final String protectionLimitsMaxRunText;
  final String protectionLimitsText;
  final int dailyMode; // dm: 0=Off, 1=Auto, 2=Manual
  final int gardenMode; // gm: 0=Off, 1=Auto, 2=Manual
  final String modeStripText;
  final bool isStale;
  final bool isOffline;
  final String? lastUpdatedText;
  final int runSec;

  const TankDetailData({
    required this.tankId,
    required this.level,
    required this.status,
    required this.distanceCm,
    required this.isRunning,
    required this.isLocked,
    required this.lockReason,
    required this.caption,
    required this.chipType,
    required this.chipLabel,
    required this.sensorChipType,
    required this.sensorChipLabel,
    required this.priorityRuleText,
    required this.cfgLow,
    required this.cfgRec,
    required this.cfgFull,
    required this.cfgMaxRun,
    required this.protectionLimitsCutoffText,
    required this.protectionLimitsMaxRunText,
    required this.protectionLimitsText,
    required this.dailyMode,
    required this.gardenMode,
    required this.modeStripText,
    required this.isStale,
    required this.isOffline,
    required this.lastUpdatedText,
    required this.runSec,
  });

  /// Display percentage text ("78%" or "--" on fault, "Not calibrated" on uncalibrated).
  String get percentText {
    if (status == 'UNCALIBRATED') return 'Not calibrated';
    if (status == 'FAULT') return '--';
    return level != null ? '$level%' : '--';
  }

  /// Display ultrasonic distance text ("22.4 cm distance" or "No echo" on fault).
  String get distanceText {
    if (status == 'FAULT') return 'No echo';
    if (distanceCm != null) return '${distanceCm!.toStringAsFixed(1)} cm distance';
    return '-- cm';
  }

  /// Tank health mapped for [WaterTank] graphic rendering.
  TankHealth get waterTankHealth {
    switch (status) {
      case 'FAULT':
        return TankHealth.fault;
      case 'LOW':
        return TankHealth.low;
      case 'UNCALIBRATED':
        return TankHealth.uncalibrated;
      default:
        return TankHealth.ok;
    }
  }

  /// Parses directly from a raw Contract 2.4 JSON state map defensively.
  factory TankDetailData.fromJson(
    Map<String, dynamic> json,
    TankId tankId, {
    bool online = true,
    DateTime? lastSeen,
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();

    final cfg = json['cfg'] is Map ? json['cfg'] as Map : null;
    final cfgLow = _parseInt(cfg?['low']) ?? 10;
    final cfgRec = _parseInt(cfg?['rec']) ?? 20;
    final cfgFull = _parseInt(cfg?['full']) ?? 90;
    final cfgMaxRun = _parseInt(cfg?['maxRun']) ?? 600;

    final tanksMap = json['tanks'] is Map ? json['tanks'] as Map : null;
    Map? tankObj;
    if (tanksMap != null) {
      final candidate = tanksMap[tankId.name];
      if (candidate is Map) tankObj = candidate;
    }

    final rawLevel = _parseNum(json[tankId.code] ?? tankObj?['pct']);
    final int? level = (rawLevel == null || rawLevel < 0)
        ? null
        : rawLevel.round().clamp(0, 100);

    final distKey = tankId == TankId.ground
        ? 'gd'
        : (tankId == TankId.rain ? 'rd' : 'cd');
    final rawDist = _parseNum(json[distKey] ?? tankObj?['cm']);
    final double? distanceCm =
        (rawDist == null || rawDist < 0 || rawDist.isNaN || rawDist.isInfinite)
            ? null
            : rawDist.toDouble();

    final statusKey = tankId == TankId.ground
        ? 'gs'
        : (tankId == TankId.rain ? 'rs' : 'cs');
    final rawStatus = _parseStatusString(json[statusKey] ?? tankObj?['status']);

    bool isFullLatch = false;
    final fullRaw = json['full'];
    if (fullRaw is List) {
      final idx = tankId.indexZeroBased;
      if (idx < fullRaw.length) {
        isFullLatch = _parseBool(fullRaw[idx]);
      }
    }

    int dailyMode = 0;
    if (json.containsKey('dm')) {
      dailyMode = _parseChannelMode(json['dm']) ?? 0;
    } else if (json.containsKey('mode')) {
      final m = json['mode']?.toString().toUpperCase();
      if (m == '1' || m == 'DAILY') {
        final ctl = json['ctl']?.toString().toUpperCase();
        dailyMode = (ctl == '1' || ctl == 'MANUAL') ? 2 : 1;
      }
    }

    int gardenMode = 0;
    if (json.containsKey('gm')) {
      gardenMode = _parseChannelMode(json['gm']) ?? 0;
    } else if (json.containsKey('mode')) {
      final m = json['mode']?.toString().toUpperCase();
      if (m == '2' || m == 'GARDEN') {
        final ctl = json['ctl']?.toString().toUpperCase();
        gardenMode = (ctl == '1' || ctl == 'MANUAL') ? 2 : 1;
      }
    }

    bool isRunning = false;
    if (tankId == TankId.recycle) {
      if (json.containsKey('gp')) {
        isRunning = _parseBool(json['gp']);
      } else {
        final src = json['src']?.toString().toUpperCase();
        isRunning = (src == '3' || src == 'RECYCLE') &&
            _parseBool(json['pump'] ?? json['pump_on']);
      }
    } else {
      if (json.containsKey('ds')) {
        final ds = _parseDailySource(json['ds']);
        isRunning = (tankId == TankId.ground && ds == 1) ||
            (tankId == TankId.rain && ds == 2);
      } else {
        final src = json['src']?.toString().toUpperCase();
        final pump = _parseBool(json['pump'] ?? json['pump_on']);
        isRunning = pump &&
            ((tankId == TankId.ground && (src == '1' || src == 'GROUND')) ||
                (tankId == TankId.rain && (src == '2' || src == 'RAIN')));
      }
    }

    final estop = _parseBool(json['estop']);
    final jsonOnline =
        json.containsKey('online') ? _parseBool(json['online']) : online;
    final runSec = tankId == TankId.recycle
        ? (_parseInt(json['gRun'] ?? json['runSec'] ?? json['run_sec']) ?? 0)
        : (_parseInt(json['dRun'] ?? json['runSec'] ?? json['run_sec']) ?? 0);

    return _build(
      tankId: tankId,
      level: level,
      rawStatus: rawStatus,
      legacyHealth: null,
      isFullLatch: isFullLatch,
      distanceCm: distanceCm,
      dailyMode: dailyMode,
      gardenMode: gardenMode,
      isRunning: isRunning,
      estop: estop,
      online: jsonOnline,
      explicitStale: json['isStale'] == true,
      explicitDisconnected: false,
      lastSeen: lastSeen,
      now: currentTime,
      cfgLow: cfgLow,
      cfgRec: cfgRec,
      cfgFull: cfgFull,
      cfgMaxRun: cfgMaxRun,
      runSec: runSec,
      contractLockReason: null,
    );
  }

  /// Extracts Contract 2.4–2.9 fields from a [DeviceState] instance.
  factory TankDetailData.fromState(
    DeviceState state,
    TankId tankId, {
    ConnectionStatus? connectionStatus,
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();

    final cfg = state.cfg;
    final rawLevel = state.levelForTank(tankId);
    final int? level =
        (rawLevel == null || rawLevel < 0) ? null : rawLevel.clamp(0, 100);

    final rawDist = state.distanceForTank(tankId);
    final double? distanceCm =
        (rawDist == null || rawDist < 0 || rawDist.isNaN || rawDist.isInfinite)
            ? null
            : rawDist;

    final int dailyMode = state.dm;
    final int gardenMode = state.gm;

    final bool isRunning = tankId == TankId.recycle
        ? state.gp
        : ((tankId == TankId.ground && state.ds == 1) ||
            (tankId == TankId.rain && state.ds == 2));

    final String rawStatus = state.tankStatus(tankId).label;
    final int idx = tankId.indexZeroBased;
    final bool isFullLatch = idx < state.full.length && state.full[idx];

    final effectiveConn = connectionStatus ?? state.connectionStatus;
    final bool explicitStale =
        state.isStale || effectiveConn == ConnectionStatus.stale;
    final bool explicitDisconnected =
        effectiveConn == ConnectionStatus.disconnected;

    final int runSec = tankId == TankId.recycle ? state.gRun : state.dRun;

    return _build(
      tankId: tankId,
      level: level,
      rawStatus: rawStatus,
      legacyHealth: state.healthForTank(tankId),
      isFullLatch: isFullLatch,
      distanceCm: distanceCm,
      dailyMode: dailyMode,
      gardenMode: gardenMode,
      isRunning: isRunning,
      estop: state.estop,
      online: state.online,
      explicitStale: explicitStale,
      explicitDisconnected: explicitDisconnected,
      lastSeen: state.lastSeen,
      now: currentTime,
      cfgLow: cfg.low,
      cfgRec: cfg.rec,
      cfgFull: cfg.full,
      cfgMaxRun: cfg.maxRun,
      runSec: runSec,
      contractLockReason: state.lockReason(tankId),
    );
  }

  static TankDetailData _build({
    required TankId tankId,
    required int? level,
    required String rawStatus,
    required TankHealth? legacyHealth,
    required bool isFullLatch,
    required double? distanceCm,
    required int dailyMode,
    required int gardenMode,
    required bool isRunning,
    required bool estop,
    required bool online,
    required bool explicitStale,
    required bool explicitDisconnected,
    required DateTime? lastSeen,
    required DateTime now,
    required int cfgLow,
    required int cfgRec,
    required int cfgFull,
    required int cfgMaxRun,
    required int runSec,
    required String? contractLockReason,
  }) {
    // 1. Resolve status
    String status = 'OK';
    if (rawStatus == 'UNCALIBRATED' ||
        rawStatus == 'UNCAL' ||
        legacyHealth == TankHealth.uncalibrated) {
      status = 'UNCALIBRATED';
    } else if (rawStatus == 'FAULT' ||
        legacyHealth == TankHealth.fault ||
        level == null) {
      status = 'FAULT';
    } else if (rawStatus == 'LOW' ||
        legacyHealth == TankHealth.low ||
        level <= cfgLow) {
      status = 'LOW';
    } else if (rawStatus == 'FULL' || isFullLatch || level >= cfgFull) {
      status = 'FULL';
    } else {
      status = 'OK';
    }

    // 2. Sensor chip (reflects gs/rs/cs)
    StatusChipType sensorChipType;
    String sensorChipLabel;
    switch (status) {
      case 'FAULT':
        sensorChipType = StatusChipType.fault;
        sensorChipLabel = 'FAULT';
        break;
      case 'LOW':
        sensorChipType = StatusChipType.low;
        sensorChipLabel = 'LOW';
        break;
      case 'FULL':
        sensorChipType = StatusChipType.idle;
        sensorChipLabel = 'FULL';
        break;
      case 'UNCALIBRATED':
        sensorChipType = StatusChipType.uncalibrated;
        sensorChipLabel = 'NOT CALIBRATED';
        break;
      default:
        sensorChipType = StatusChipType.idle;
        sensorChipLabel = 'OK';
        break;
    }

    // 3. Hero chip & caption
    StatusChipType chipType;
    String chipLabel;
    String caption;

    if (status == 'FAULT') {
      chipType = StatusChipType.fault;
      chipLabel = 'FAULT';
      caption = 'No sensor reading';
    } else if (isRunning) {
      chipType = StatusChipType.running;
      chipLabel = 'RUNNING';
      caption = tankId == TankId.recycle
          ? 'Watering the garden • Active flow'
          : 'Supplying the house • Active flow';
    } else if (status == 'LOW') {
      chipType = StatusChipType.low;
      chipLabel = 'LOW';
      caption = 'Below $cfgLow% - Protected against dry-run';
    } else if (status == 'FULL') {
      chipType = StatusChipType.idle;
      chipLabel = 'FULL';
      caption = 'Tank full. Stop filling.';
    } else if (status == 'UNCALIBRATED') {
      chipType = StatusChipType.uncalibrated;
      chipLabel = 'NOT CALIBRATED';
      caption = 'Needs calibration before use';
    } else {
      chipType = StatusChipType.idle;
      chipLabel = 'OK';
      caption = 'Level normal';
    }

    // 4. Stale / offline timing per Contract 2.8
    final int? ageSeconds =
        lastSeen != null ? now.difference(lastSeen).inSeconds : null;
    final bool isOffline =
        !online || explicitDisconnected || (ageSeconds != null && ageSeconds >= 15);
    final bool isStale = !isOffline &&
        (explicitStale || (ageSeconds != null && ageSeconds >= 5));

    String? lastUpdatedText;
    if (isStale || isOffline) {
      if (lastSeen != null) {
        final h = lastSeen.hour.toString().padLeft(2, '0');
        final m = lastSeen.minute.toString().padLeft(2, '0');
        final sec = lastSeen.second.toString().padLeft(2, '0');
        lastUpdatedText = 'Last updated $h:$m:$sec';
      } else if (isStale) {
        lastUpdatedText = 'Last updated --:--:--';
      }
    }

    // 5. Lock reason per Contract 2.9 (priority order)
    String? lockReason;
    if (estop) {
      lockReason = 'Emergency stop is active';
    } else if (isOffline) {
      lockReason = 'Device offline';
    } else if (tankId == TankId.ground || tankId == TankId.rain) {
      if (dailyMode == 0) {
        lockReason = 'Set Daily to Manual first';
      } else if (dailyMode == 1) {
        lockReason = 'Auto is ON';
      } else if (status == 'FAULT') {
        lockReason = 'Tank sensor fault';
      } else if (status == 'UNCALIBRATED') {
        lockReason = 'Tank not calibrated';
      } else if (status == 'LOW') {
        lockReason = 'Tank low';
      }
    } else {
      if (gardenMode == 0) {
        lockReason = 'Set Garden to Manual first';
      } else if (gardenMode == 1) {
        lockReason = 'Auto is ON';
      } else if (status == 'FAULT') {
        lockReason = 'Tank sensor fault';
      } else if (status == 'UNCALIBRATED') {
        lockReason = 'Tank not calibrated';
      } else if (status == 'LOW') {
        lockReason = 'Tank low';
      }
    }

    lockReason ??= contractLockReason;
    final bool isLocked = lockReason != null;

    // 6. Priority rule text
    final String priorityRuleText;
    switch (tankId) {
      case TankId.ground:
        priorityRuleText = 'Daily priority 1';
        break;
      case TankId.rain:
        priorityRuleText = 'Daily backup';
        break;
      case TankId.recycle:
        priorityRuleText = 'Garden only. Never used for daily';
        break;
    }

    // 7. Protection limits text
    final String maxRunStr = (cfgMaxRun % 60 == 0)
        ? '${cfgMaxRun ~/ 60}'
        : (cfgMaxRun / 60).toStringAsFixed(1);
    final String protectionLimitsCutoffText =
        'Cutoff $cfgLow% - Recovers $cfgRec%';
    final String protectionLimitsMaxRunText = 'Max run $maxRunStr min';
    final String protectionLimitsText =
        '$protectionLimitsCutoffText\n$protectionLimitsMaxRunText';

    // 8. Bottom mode strip text
    String modeName(int m) {
      if (m == 1) return 'Auto';
      if (m == 2) return 'Manual';
      return 'Off';
    }

    final String modeStripText = tankId == TankId.recycle
        ? 'Mode: Garden - ${modeName(gardenMode)}'
        : 'Mode: Daily - ${modeName(dailyMode)}';

    return TankDetailData(
      tankId: tankId,
      level: level,
      status: status,
      distanceCm: distanceCm,
      isRunning: isRunning && status != 'FAULT',
      isLocked: isLocked,
      lockReason: lockReason,
      caption: caption,
      chipType: chipType,
      chipLabel: chipLabel,
      sensorChipType: sensorChipType,
      sensorChipLabel: sensorChipLabel,
      priorityRuleText: priorityRuleText,
      cfgLow: cfgLow,
      cfgRec: cfgRec,
      cfgFull: cfgFull,
      cfgMaxRun: cfgMaxRun,
      protectionLimitsCutoffText: protectionLimitsCutoffText,
      protectionLimitsMaxRunText: protectionLimitsMaxRunText,
      protectionLimitsText: protectionLimitsText,
      dailyMode: dailyMode,
      gardenMode: gardenMode,
      modeStripText: modeStripText,
      isStale: isStale,
      isOffline: isOffline,
      lastUpdatedText: lastUpdatedText,
      runSec: runSec,
    );
  }

  /// Sends `setDailyTank` (Ground/Rain) or `setGardenPump` (Recycle) via [DeviceProvider].
  static Future<bool> sendPumpCommand(
    DeviceProvider provider,
    TankId tankId,
    bool turnOn,
  ) {
    if (tankId == TankId.recycle) {
      return provider.setGardenPump(turnOn);
    }
    return provider.setDailyTank(turnOn ? tankId : null);
  }

  /// Returns true while a pump command is in-flight for [tankId].
  static bool isSendingPump(DeviceProvider provider, TankId tankId) =>
      provider.isSendingForTank(tankId);

  static num? _parseNum(dynamic v) {
    if (v == null) return null;
    if (v is num) return v;
    if (v is String) return num.tryParse(v.trim());
    return null;
  }

  static int? _parseInt(dynamic v) {
    final n = _parseNum(v);
    return n?.round();
  }

  static bool _parseBool(dynamic v) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) {
      final s = v.trim().toLowerCase();
      return s == 'true' || s == '1';
    }
    return false;
  }

  static int? _parseChannelMode(dynamic v) {
    if (v == null) return null;
    if (v is ChannelMode) return v.value;
    if (v is num) return v.toInt().clamp(0, 2);
    final s = v.toString().trim().toLowerCase();
    if (s == '1' || s == 'auto') return 1;
    if (s == '2' || s == 'manual') return 2;
    if (s == '0' || s == 'off') return 0;
    return null;
  }

  static int _parseDailySource(dynamic v) {
    if (v == null) return 0;
    if (v is TankId) {
      if (v == TankId.ground) return 1;
      if (v == TankId.rain) return 2;
      return 0;
    }
    if (v is num) return v.toInt();
    final s = v.toString().trim().toUpperCase();
    if (s == '1' || s == 'GROUND') return 1;
    if (s == '2' || s == 'RAIN') return 2;
    return 0;
  }

  static String _parseStatusString(dynamic v) {
    if (v == null) return '';
    if (v is TankStatus) return v.label;
    if (v is TankHealth) return v.label;
    return v.toString().trim().toUpperCase();
  }
}
