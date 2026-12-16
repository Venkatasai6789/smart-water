import 'enums.dart';
import '../state/event_store.dart' show DeviceEvent;

export '../state/event_store.dart' show DeviceEvent;

int? _parseIntOrNull(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim());
  return null;
}

bool _parseBool(dynamic v, {bool fallback = false}) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final lower = v.trim().toLowerCase();
    if (lower == 'true' || lower == '1') return true;
    if (lower == 'false' || lower == '0') return false;
  }
  return fallback;
}

/// Defensive parser for contract 2.5 / 2.6 event payloads.
DeviceEvent parseDeviceEvent(Map<String, dynamic> json) {
  return DeviceEvent.fromJson(json);
}

extension DeviceEventX on DeviceEvent {
  TankId? get tankId => TankId.fromEventTankIndex(tank);
}

/// Command acknowledgement result per contract 2.5.
class CmdResult {
  final bool ok;
  final String errorCode;

  const CmdResult({
    required this.ok,
    this.errorCode = '',
  });

  const CmdResult.success()
      : ok = true,
        errorCode = '';

  const CmdResult.failure(this.errorCode) : ok = false;

  bool get isOk => ok;
  String get err => errorCode;

  factory CmdResult.fromJson(Map<String, dynamic> json) {
    final ok = _parseBool(json['ok'], fallback: false);
    final err = json['err']?.toString() ?? '';
    return CmdResult(ok: ok, errorCode: err);
  }

  @override
  String toString() => 'CmdResult(ok: $ok, errorCode: $errorCode)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CmdResult &&
          runtimeType == other.runtimeType &&
          ok == other.ok &&
          errorCode == other.errorCode;

  @override
  int get hashCode => Object.hash(ok, errorCode);
}

/// Daily pump usage response per contract 2.7 (`GET /api/usage`).
class Usage {
  final int groundSec;
  final int rainSec;
  final int recycleSec;
  final bool timeSynced;

  const Usage({
    this.groundSec = 0,
    this.rainSec = 0,
    this.recycleSec = 0,
    this.timeSynced = false,
  });

  List<int> get asList => [groundSec, rainSec, recycleSec];

  int forTank(TankId tank) {
    switch (tank) {
      case TankId.ground:
        return groundSec;
      case TankId.rain:
        return rainSec;
      case TankId.recycle:
        return recycleSec;
    }
  }

  factory Usage.fromJson(Map<String, dynamic> json) {
    final rawToday = json['today'];
    final Map<String, dynamic> source =
        rawToday is Map<String, dynamic> ? rawToday : json;

    final g = (_parseIntOrNull(source['g']) ?? 0).clamp(0, 86400);
    final r = (_parseIntOrNull(source['r']) ?? 0).clamp(0, 86400);
    final c = (_parseIntOrNull(source['c']) ?? 0).clamp(0, 86400);
    final synced = _parseBool(json['timeSynced'], fallback: false);

    return Usage(
      groundSec: g,
      rainSec: r,
      recycleSec: c,
      timeSynced: synced,
    );
  }

  Map<String, dynamic> toJson() => {
        'today': {'g': groundSec, 'r': rainSec, 'c': recycleSec},
        'timeSynced': timeSynced,
      };
}

typedef DeviceUsage = Usage;

/// Hardware metadata response per contract 2.7 (`GET /api/info`).
class Info {
  final String id;
  final String fw;
  final String build;
  final String ssid;
  final String ip;

  const Info({
    this.id = '',
    this.fw = '',
    this.build = '',
    this.ssid = '',
    this.ip = '',
  });

  factory Info.fromJson(Map<String, dynamic> json) {
    return Info(
      id: json['id']?.toString() ?? '',
      fw: json['fw']?.toString() ?? '',
      build: json['build']?.toString() ?? '',
      ssid: json['ssid']?.toString() ?? '',
      ip: (json['ip'] != null && json['ip'].toString().isNotEmpty)
          ? json['ip'].toString()
          : '192.168.4.1',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'fw': fw,
        'build': build,
        'ssid': ssid,
        'ip': ip,
      };
}

typedef DeviceInfo = Info;
