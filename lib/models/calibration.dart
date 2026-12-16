import '../models/enums.dart';

/// Single tank calibration values per Contract v1.1.
class TankCalibration {
  final double emptyCm;
  final double fullCm;
  final double heightCm;
  final bool ok;
  final int at; // epoch seconds
  final double spreadCm;
  final double resPct;

  const TankCalibration({
    this.emptyCm = 0.0,
    this.fullCm = 0.0,
    this.heightCm = 0.0,
    this.ok = false,
    this.at = 0,
    this.spreadCm = 0.0,
    this.resPct = 0.0,
  });

  bool get isCalibrated => ok;
  bool get isLowResolution => resPct > 5.0;

  DateTime? get calibrationDate =>
      at > 0 ? DateTime.fromMillisecondsSinceEpoch(at * 1000) : null;

  Map<String, dynamic> toJson() => {
        'emptyCm': emptyCm,
        'fullCm': fullCm,
        'heightCm': heightCm,
        'ok': ok,
        'at': at,
        'spreadCm': spreadCm,
        'resPct': resPct,
      };
}

/// Multi-tank calibration object as represented in state message.
class Calibration {
  final List<double> emptyCm;
  final List<double> fullCm;
  final List<double> heightCm;
  final List<bool> ok;
  final List<int> at;
  final List<double> spreadCm;
  final List<double> resPct;

  const Calibration({
    this.emptyCm = const [0.0, 0.0, 0.0],
    this.fullCm = const [0.0, 0.0, 0.0],
    this.heightCm = const [0.0, 0.0, 0.0],
    this.ok = const [false, false, false],
    this.at = const [0, 0, 0],
    this.spreadCm = const [0.0, 0.0, 0.0],
    this.resPct = const [0.0, 0.0, 0.0],
  });

  TankCalibration forTank(int index) {
    if (index < 0 || index >= 3) return const TankCalibration();
    return TankCalibration(
      emptyCm: emptyCm.length > index ? emptyCm[index] : 0.0,
      fullCm: fullCm.length > index ? fullCm[index] : 0.0,
      heightCm: heightCm.length > index ? heightCm[index] : 0.0,
      ok: ok.length > index ? ok[index] : false,
      at: at.length > index ? at[index] : 0,
      spreadCm: spreadCm.length > index ? spreadCm[index] : 0.0,
      resPct: resPct.length > index ? resPct[index] : 0.0,
    );
  }

  TankCalibration forTankId(TankId tank) => forTank(tank.indexZeroBased);

  factory Calibration.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const Calibration();

    List<double> parseDoubleList(dynamic val, double fallback) {
      if (val is List) {
        return List<double>.generate(3, (i) {
          if (i < val.length && val[i] is num) return (val[i] as num).toDouble();
          return fallback;
        });
      }
      return [fallback, fallback, fallback];
    }

    List<bool> parseBoolList(dynamic val, bool fallback) {
      if (val is List) {
        return List<bool>.generate(3, (i) {
          if (i < val.length) {
            final item = val[i];
            if (item is bool) return item;
            if (item is num) return item != 0;
            if (item is String) return item.toLowerCase() == 'true' || item == '1';
          }
          return fallback;
        });
      }
      return [fallback, fallback, fallback];
    }

    List<int> parseIntList(dynamic val, int fallback) {
      if (val is List) {
        return List<int>.generate(3, (i) {
          if (i < val.length && val[i] is num) return (val[i] as num).toInt();
          return fallback;
        });
      }
      return [fallback, fallback, fallback];
    }

    return Calibration(
      emptyCm: parseDoubleList(json['emptyCm'], 0.0),
      fullCm: parseDoubleList(json['fullCm'], 0.0),
      heightCm: parseDoubleList(json['heightCm'], 0.0),
      ok: parseBoolList(json['ok'], false),
      at: parseIntList(json['at'], 0),
      spreadCm: parseDoubleList(json['spreadCm'], 0.0),
      resPct: parseDoubleList(json['resPct'], 0.0),
    );
  }

  Map<String, dynamic> toJson() => {
        'emptyCm': emptyCm,
        'fullCm': fullCm,
        'heightCm': heightCm,
        'ok': ok,
        'at': at,
        'spreadCm': spreadCm,
        'resPct': resPct,
      };
}

/// Soil calibration status per Contract v1.1.
class SoilCal {
  final int dry;
  final int wet;
  final bool ok;

  const SoilCal({
    this.dry = 3000,
    this.wet = 1500,
    this.ok = false,
  });

  factory SoilCal.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const SoilCal();
    return SoilCal(
      dry: (json['dry'] as num?)?.toInt() ?? 3000,
      wet: (json['wet'] as num?)?.toInt() ?? 1500,
      ok: json['ok'] == true || json['ok'] == 1,
    );
  }

  Map<String, dynamic> toJson() => {
        'dry': dry,
        'wet': wet,
        'ok': ok,
      };
}

/// Per-tank result inside CalResult response.
class CalTankResult {
  final int tank;
  final double emptyCm;
  final double fullCm;
  final double spreadCm;
  final int samples;
  final double levelNow;

  const CalTankResult({
    required this.tank,
    this.emptyCm = 0.0,
    this.fullCm = 0.0,
    this.spreadCm = 0.0,
    this.samples = 0,
    this.levelNow = 0.0,
  });

  TankId? get tankId => TankId.fromEventTankIndex(tank);

  factory CalTankResult.fromJson(Map<String, dynamic> json) {
    return CalTankResult(
      tank: (json['tank'] as num?)?.toInt() ?? 0,
      emptyCm: (json['emptyCm'] as num?)?.toDouble() ?? 0.0,
      fullCm: (json['fullCm'] as num?)?.toDouble() ?? 0.0,
      spreadCm: (json['spreadCm'] as num?)?.toDouble() ?? 0.0,
      samples: (json['samples'] as num?)?.toInt() ?? 0,
      levelNow: (json['levelNow'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

/// Response from calibration operation (`POST /api/cal` or ws `cal`).
class CalResult {
  final bool ok;
  final String err;
  final List<CalTankResult> res;

  const CalResult({
    required this.ok,
    this.err = '',
    this.res = const [],
  });

  bool get isOk => ok;

  factory CalResult.fromJson(Map<String, dynamic> json) {
    final ok = json['ok'] == true || json['ok'] == 1;
    final err = json['err']?.toString() ?? '';
    final rawRes = json['res'];
    final List<CalTankResult> list = [];
    if (rawRes is List) {
      for (final item in rawRes) {
        if (item is Map<String, dynamic>) {
          list.add(CalTankResult.fromJson(item));
        } else if (item is Map) {
          list.add(CalTankResult.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return CalResult(ok: ok, err: err, res: list);
  }

  const CalResult.failure(String error)
      : ok = false,
        err = error,
        res = const [];

  const CalResult.success([this.res = const []])
      : ok = true,
        err = '';
}
