import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Pure-Dart ESP32 SoftAP simulator implementing Contract v1.1.
///
/// Run standalone:
///   dart run tools/fake_esp32_server.dart
///   dart run tools/fake_esp32_server.dart --port 8080
///
/// Admin HTTP control:
///   GET /admin/set?g=95&r=50&c=37&soil=30
///   GET /admin/set?g=-1
///   GET /admin/reboot
///   GET /admin/inject?code=TANK_FULL&tank=1&v=91
///   GET /admin/reset
class FakeEsp32Server {
  HttpServer? _server;
  Timer? _tickTimer;
  final Set<WebSocket> _clients = <WebSocket>{};

  int boot = 17;

  // Tank raw float levels (-1.0 = sensor fault / uncal)
  double gFloat = 78.4;
  double rFloat = 82.1;
  double cFloat = 45.0;
  int soil = 48;

  // Zero-snapped display levels
  int get g => _snap(gFloat);
  int get r => _snap(rFloat);
  int get c => _snap(cFloat);

  static int _snap(double raw) {
    if (raw < 0) return -1;
    if (raw <= 3.0) return 0;
    if (raw >= 97.0) return 100;
    return raw.round().clamp(0, 100);
  }

  // Calibration settings per Contract v1.1
  final List<double> emptyCm = <double>[11.82, 11.40, 12.44];
  final List<double> fullCm = <double>[3.80, 3.80, 4.20];
  final List<bool> calibrated = <bool>[true, true, true];
  final List<int> calAt = <int>[1764000000, 1764000000, 1764000000];
  final List<double> spreadCm = <double>[0.12, 0.10, 0.14];

  int soilDryRaw = 3000;
  int soilWetRaw = 1500;
  bool soilCalibrated = true;

  // Latches per Contract v1.1
  final List<bool> full = <bool>[false, false, false]; // on >= 90%, off < 85%
  final List<bool> lowf = <bool>[false, false, false]; // on <= 10%, off >= 20%
  final List<int> _faultSeconds = <int>[0, 0, 0, 0]; // 0..2 tanks, 3 soil
  final List<bool> _faultEventSent = <bool>[false, false, false, false];

  // Logic v2 control state
  int dm = 1; // 0 off, 1 auto, 2 manual
  int gm = 1; // 0 off, 1 auto, 2 manual
  int dt = 0; // 0 none, 1 Ground, 2 Rain
  int ds = 1; // 0 none, 1 Ground, 2 Rain
  bool gp = false;
  bool estop = false;
  bool _estopEventSent = false;
  bool _noSourceEventSent = false;
  bool _recycleLowWaitSent = false;

  int dRun = 0;
  int gRun = 0;
  bool _gardenLockedByTimeout = false;
  int _gardenCooldownRemaining = 0;
  bool _gardenTimeoutEventSent = false;

  final List<int> use = <int>[780, 240, 1080];
  int uptimeSec = 8040;
  int seq = 1042;
  bool timeSynced = true;
  int _epochOffsetSec = 0;

  // Heartbeat tracking for 30 s manual link-loss safety
  DateTime? _lastHeartbeatAt;
  DateTime? _manualEnteredAt;

  // Fault/testing toggles
  bool dropAck = false;
  bool pausePush = false;
  bool simulateUnstable = false;

  // Event ring buffer (last 30)
  int _nextEventId = 1;
  final List<Map<String, dynamic>> _events = <Map<String, dynamic>>[];

  int get port => _server?.port ?? 0;

  int get _nowEpochSec =>
      DateTime.now().millisecondsSinceEpoch ~/ 1000 + _epochOffsetSec;

  Future<void> start({int port = 8080, InternetAddress? address}) async {
    _server = await HttpServer.bind(
      address ?? InternetAddress.anyIPv4,
      port,
    );
    _recomputeLogic(tick: false);
    _server!.listen(_handleHttpRequest);
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  Future<void> stop() async {
    _tickTimer?.cancel();
    _tickTimer = null;
    for (final ws in _clients.toList()) {
      try {
        await ws.close();
      } catch (_) {}
    }
    _clients.clear();
    await _server?.close(force: true);
    _server = null;
  }

  void reboot() {
    boot++;
    _nextEventId = 1; // IDs restart at 1 on reboot! Tests dedupe with boot:id.
    _lastHeartbeatAt = null;
    _manualEnteredAt = null;
    uptimeSec = 0;
    _recomputeLogic(tick: false);
    _pushStateIfAllowed();
  }

  void reset() {
    gFloat = 78.4;
    rFloat = 82.1;
    cFloat = 45.0;
    soil = 48;
    emptyCm
      ..[0] = 11.82
      ..[1] = 11.40
      ..[2] = 12.44;
    fullCm
      ..[0] = 3.80
      ..[1] = 3.80
      ..[2] = 4.20;
    calibrated
      ..[0] = true
      ..[1] = true
      ..[2] = true;
    spreadCm
      ..[0] = 0.12
      ..[1] = 0.10
      ..[2] = 0.14;
    calAt
      ..[0] = 1764000000
      ..[1] = 1764000000
      ..[2] = 1764000000;
    soilDryRaw = 3000;
    soilWetRaw = 1500;
    soilCalibrated = true;
    full
      ..[0] = false
      ..[1] = false
      ..[2] = false;
    lowf
      ..[0] = false
      ..[1] = false
      ..[2] = false;
    for (var i = 0; i < 4; i++) {
      _faultSeconds[i] = 0;
      _faultEventSent[i] = false;
    }
    dm = 1;
    gm = 1;
    dt = 0;
    ds = 1;
    gp = false;
    estop = false;
    _estopEventSent = false;
    _noSourceEventSent = false;
    _recycleLowWaitSent = false;
    dRun = 0;
    gRun = 0;
    _gardenLockedByTimeout = false;
    _gardenCooldownRemaining = 0;
    _gardenTimeoutEventSent = false;
    use
      ..[0] = 780
      ..[1] = 240
      ..[2] = 1080;
    dropAck = false;
    pausePush = false;
    simulateUnstable = false;
    _lastHeartbeatAt = null;
    _manualEnteredAt = null;
    _recomputeLogic(tick: false);
    _pushStateIfAllowed();
  }

  void _onTick() {
    uptimeSec++;
    _recomputeLogic(tick: true);
    _pushStateIfAllowed();
  }

  double _tankFloatLevel(int index) {
    switch (index) {
      case 0:
        return gFloat;
      case 1:
        return rFloat;
      case 2:
        return cFloat;
      default:
        return -1.0;
    }
  }

  String _tankStatus(int index) {
    if (!calibrated[index]) return 'UNCAL';
    final lvl = _tankFloatLevel(index);
    if (lvl < 0) return 'FAULT';
    if (lowf[index]) return 'LOW';
    if (full[index]) return 'FULL';
    return 'OK';
  }

  double _tankDistanceCm(int index) {
    if (!calibrated[index]) return -1.0;
    final lvl = _tankFloatLevel(index);
    if (lvl < 0) return -1.0;
    final empty = emptyCm[index];
    final fullD = fullCm[index];
    final clamped = lvl.clamp(0.0, 100.0);
    final dist = empty - (clamped / 100.0) * (empty - fullD);
    return double.parse(dist.toStringAsFixed(2));
  }

  int _soilRawValue() {
    if (soil < 0) return -1;
    final clamped = soil.clamp(0, 100);
    return (soilDryRaw - (clamped / 100.0) * (soilDryRaw - soilWetRaw)).round();
  }

  String _soilStatusString() {
    if (soil < 0 || !soilCalibrated) return 'FAULT';
    if (soil <= 35) return 'DRY';
    if (soil >= 55) return 'WET';
    return 'OK';
  }

  void _emitEvent(String code, {int? tank, int? to, int? v, String r = ''}) {
    final evt = <String, dynamic>{
      't': 'event',
      'id': _nextEventId++,
      'boot': boot,
      'ts': _nowEpochSec,
      'up': uptimeSec,
      'code': code,
      'tank': tank ?? -1,
      'to': to ?? -1,
      'v': v ?? -1,
      'r': r,
    };
    _events.add(evt);
    if (_events.length > 30) {
      _events.removeAt(0);
    }
    final encoded = jsonEncode(evt);
    for (final ws in _clients.toList()) {
      try {
        ws.add(encoded);
      } catch (_) {}
    }
  }

  bool _isUsableWithHysteresis(int index, {required bool currentlyActive}) {
    if (!calibrated[index]) return false;
    final lvl = _tankFloatLevel(index);
    if (lvl < 0) return false;
    return currentlyActive ? lvl > 10.0 : lvl >= 20.0;
  }

  void _recomputeLogic({required bool tick}) {
    // 1. Update full and low latches per Contract v1.1.
    for (var i = 0; i < 3; i++) {
      if (!calibrated[i]) {
        full[i] = false;
        lowf[i] = false;
        continue;
      }
      final lvl = _tankFloatLevel(i);
      if (lvl < 0) {
        full[i] = false;
        if (tick) _faultSeconds[i]++;
        if (_faultSeconds[i] >= 10 && !_faultEventSent[i]) {
          _faultEventSent[i] = true;
          _emitEvent('SENSOR_FAULT', tank: i, v: -1);
        }
      } else {
        _faultSeconds[i] = 0;
        _faultEventSent[i] = false;

        // FULL latch: >= 90%, clears < 85%
        if (lvl >= 90.0 && !full[i]) {
          full[i] = true;
          _emitEvent('TANK_FULL', tank: i, v: lvl.round());
        } else if (lvl < 85.0 && full[i]) {
          full[i] = false;
        }

        // LOW latch: <= 10%, clears >= 20%
        if (lvl <= 10.0 && !lowf[i]) {
          lowf[i] = true;
          _emitEvent('TANK_LOW', tank: i, v: lvl.round());
        } else if (lvl >= 20.0 && lowf[i]) {
          lowf[i] = false;
        }
      }
    }

    if (soil < 0) {
      if (tick) _faultSeconds[3]++;
      if (_faultSeconds[3] >= 10 && !_faultEventSent[3]) {
        _faultEventSent[3] = true;
        _emitEvent('SENSOR_FAULT', tank: 3, v: -1);
      }
    } else {
      _faultSeconds[3] = 0;
      _faultEventSent[3] = false;
    }

    // 2. Heartbeat link-loss timeout for MANUAL channels (30 s).
    if (tick && (dm == 2 || gm == 2)) {
      final ref = _lastHeartbeatAt ?? _manualEnteredAt;
      if (ref != null && DateTime.now().difference(ref).inSeconds >= 30) {
        var lost = false;
        if (dm == 2) {
          dm = 0;
          dt = 0;
          ds = 0;
          lost = true;
        }
        if (gm == 2) {
          gm = 0;
          gp = false;
          lost = true;
        }
        if (lost) {
          _emitEvent('LINK_LOST_MANUAL');
        }
      }
    }

    // 3. Emergency stop overrides everything.
    if (estop) {
      ds = 0;
      gp = false;
      dRun = 0;
      gRun = 0;
      if (!_estopEventSent) {
        _estopEventSent = true;
        _emitEvent('ESTOP', v: 1);
      }
      return;
    } else {
      _estopEventSent = false;
    }

    // 4. Daily channel logic with DAILY_SWITCH, DAILY_NO_SOURCE, DAILY_MANUAL_STOPPED.
    final prevDs = ds;
    if (dm == 0) {
      ds = 0;
      dt = 0;
      _noSourceEventSent = false;
    } else if (dm == 1) {
      // Auto: Ground first, Rain second.
      final groundUsable = _isUsableWithHysteresis(0, currentlyActive: prevDs == 1);
      final rainUsable = _isUsableWithHysteresis(1, currentlyActive: prevDs == 2);

      if (groundUsable) {
        ds = 1;
        if (prevDs == 2) {
          _emitEvent('DAILY_SWITCH', tank: 0, to: 0, v: gFloat.round(), r: 'RECOVERED');
        }
        _noSourceEventSent = false;
      } else if (rainUsable) {
        ds = 2;
        if (prevDs == 1) {
          final rCode = _tankFloatLevel(0) < 0 ? 'FAULT' : 'LOW';
          _emitEvent('DAILY_SWITCH', tank: 0, to: 1, v: gFloat.round(), r: rCode);
        }
        _noSourceEventSent = false;
      } else {
        ds = 0;
        if (!_noSourceEventSent) {
          _noSourceEventSent = true;
          _emitEvent('DAILY_NO_SOURCE', tank: -1, to: -1);
        }
      }
    } else if (dm == 2) {
      // Manual mode: selected tank only. If low, stops and emits DAILY_MANUAL_STOPPED.
      if (dt == 1) {
        if (_tankFloatLevel(0) > 10.0 && calibrated[0]) {
          ds = 1;
        } else {
          ds = 0;
          if (prevDs == 1) {
            _emitEvent('DAILY_MANUAL_STOPPED', tank: 0, v: gFloat.round());
          }
        }
      } else if (dt == 2) {
        if (_tankFloatLevel(1) > 10.0 && calibrated[1]) {
          ds = 2;
        } else {
          ds = 0;
          if (prevDs == 2) {
            _emitEvent('DAILY_MANUAL_STOPPED', tank: 1, v: rFloat.round());
          }
        }
      } else {
        ds = 0;
      }
    }

    if (ds == 0) {
      dRun = 0;
    } else if (tick) {
      dRun++;
      if (ds == 1) use[0]++;
      if (ds == 2) use[1]++;
    }

    // 5. Garden channel logic with RECYCLE_LOW_WAIT.
    if (_gardenLockedByTimeout) {
      if (soil >= 55) {
        _gardenLockedByTimeout = false;
        _gardenCooldownRemaining = 0;
        _gardenTimeoutEventSent = false;
      } else if (tick && _gardenCooldownRemaining > 0) {
        _gardenCooldownRemaining--;
        if (_gardenCooldownRemaining <= 0) {
          _gardenLockedByTimeout = false;
          _gardenTimeoutEventSent = false;
        }
      }
    }

    final recycleUsable = _isUsableWithHysteresis(2, currentlyActive: gp);
    if (_gardenLockedByTimeout || gm == 0) {
      gp = false;
      _recycleLowWaitSent = false;
    } else if (gm == 1) {
      if (soil < 0 || !soilCalibrated) {
        gp = false;
      } else if (soil <= 35) {
        if (recycleUsable) {
          gp = true;
          _recycleLowWaitSent = false;
        } else {
          gp = false;
          if (!_recycleLowWaitSent) {
            _recycleLowWaitSent = true;
            _emitEvent('RECYCLE_LOW_WAIT', tank: 2, v: cFloat.round());
          }
        }
      } else if (soil >= 55) {
        gp = false;
      }
    }

    if (gp && tick) {
      gRun++;
      use[2]++;
      if (gRun >= 600) {
        gp = false;
        _gardenLockedByTimeout = true;
        _gardenCooldownRemaining = 1800;
        if (!_gardenTimeoutEventSent) {
          _gardenTimeoutEventSent = true;
          _emitEvent('GARDEN_TIMEOUT', tank: 2, v: gRun);
        }
      }
    } else if (!gp) {
      gRun = 0;
    }
  }

  (String alert, String alertCode) _computeAlert() {
    if (estop) {
      return ('EMERGENCY STOP ACTIVE', 'ESTOP_ACTIVE');
    }
    if (_gardenLockedByTimeout) {
      return ('GARDEN RUN TIMEOUT (LOCKED)', 'GARDEN_TIMEOUT');
    }
    if (gFloat < 0 || rFloat < 0 || cFloat < 0 || soil < 0) {
      return ('SENSOR FAULT DETECTED', 'SENSOR_FAULT');
    }
    if (!calibrated[0] || !calibrated[1] || !calibrated[2]) {
      return ('TANK NOT CALIBRATED', 'UNCALIBRATED');
    }
    if (dm == 1 && ds == 0) {
      return ('NO WATER FOR DAILY SUPPLY', 'DAILY_NO_SOURCE');
    }
    if (gm == 1 && soil >= 0 && soil <= 35 && !gp) {
      return ('RECYCLE TANK LOW - GARDEN WAITING', 'RECYCLE_LOW_WAIT');
    }
    if (ds != 0 && gp) {
      return ('DAILY & GARDEN RUNNING', 'BOTH_ACTIVE');
    }
    if (ds != 0) {
      return ('DAILY SUPPLY ACTIVE', 'DAILY_ACTIVE');
    }
    if (gp) {
      return ('GARDEN IRRIGATION ACTIVE', 'GARDEN_ACTIVE');
    }
    return ('SYSTEM READY / IDLE', 'SYSTEM_IDLE');
  }

  Map<String, dynamic> buildCalJson() {
    final heightList = List<double>.generate(
      3,
      (i) => double.parse((emptyCm[i] - fullCm[i]).toStringAsFixed(2)),
    );
    final resPctList = List<double>.generate(
      3,
      (i) => heightList[i] > 0
          ? double.parse((0.3 / heightList[i] * 100.0).toStringAsFixed(1))
          : 0.0,
    );
    return <String, dynamic>{
      'emptyCm': List<double>.from(emptyCm),
      'fullCm': List<double>.from(fullCm),
      'heightCm': heightList,
      'ok': List<bool>.from(calibrated),
      'at': List<int>.from(calAt),
      'spreadCm': List<double>.from(spreadCm),
      'resPct': resPctList,
    };
  }

  Map<String, dynamic> buildSoilCalJson() {
    return <String, dynamic>{
      'dry': soilDryRaw,
      'wet': soilWetRaw,
      'ok': soilCalibrated,
    };
  }

  Map<String, dynamic> buildStateJson() {
    seq++;
    final (alert, alertCode) = _computeAlert();
    final calJson = buildCalJson();
    return <String, dynamic>{
      't': 'state',
      'seq': seq,
      'boot': boot,
      'g': g,
      'r': r,
      'c': c,
      'lv': <double?>[
        calibrated[0] && gFloat >= 0 ? double.parse(gFloat.toStringAsFixed(1)) : null,
        calibrated[1] && rFloat >= 0 ? double.parse(rFloat.toStringAsFixed(1)) : null,
        calibrated[2] && cFloat >= 0 ? double.parse(cFloat.toStringAsFixed(1)) : null,
      ],
      'lowf': List<bool>.from(lowf),
      'gs': _tankStatus(0),
      'rs': _tankStatus(1),
      'cs': _tankStatus(2),
      'gd': _tankDistanceCm(0),
      'rd': _tankDistanceCm(1),
      'cd': _tankDistanceCm(2),
      'full': List<bool>.from(full),
      'soil': soil,
      'soilRaw': _soilRawValue(),
      'soilSt': _soilStatusString(),
      'dm': dm,
      'gm': gm,
      'dt': dt,
      'ds': ds,
      'gp': gp,
      'estop': estop,
      'alert': alert,
      'alertCode': alertCode,
      'dRun': dRun,
      'gRun': gRun,
      'use': <String, int>{
        'g': use[0],
        'r': use[1],
        'c': use[2],
      },
      'up': uptimeSec,
      'clients': _clients.length,
      'timeSynced': timeSynced,
      'lastEvt': _events.isEmpty ? 0 : _events.last['id'],
      'cal': calJson,
      'soilCal': buildSoilCalJson(),
      'cfg': <String, dynamic>{
        'low': 10,
        'rec': 20,
        'full': 90,
        'fullClear': 85,
        'maxRun': 600,
        'soilDry': 35,
        'soilWet': 55,
        'emptyCm': List<double>.from(emptyCm),
        'fullCm': List<double>.from(fullCm),
        'calibrated': List<bool>.from(calibrated),
        'soilCalibrated': soilCalibrated,
      },
      'fw': '2.0.1',
      'id': 'ESP32_SWM_01',
    };
  }

  void _pushStateIfAllowed() {
    if (pausePush || _clients.isEmpty) return;
    final payload = jsonEncode(buildStateJson());
    for (final ws in _clients.toList()) {
      try {
        ws.add(payload);
      } catch (_) {}
    }
  }

  Map<String, dynamic> _handleCommand(Map<String, dynamic> msg) {
    final id = (msg['id'] as num?)?.toInt() ?? 0;
    final cmd = msg['cmd']?.toString() ?? '';
    final vRaw = msg['v'];
    final v = vRaw is num
        ? vRaw.toInt()
        : (vRaw is bool ? (vRaw ? 1 : 0) : int.tryParse('$vRaw'));

    Map<String, dynamic> ack(bool ok, [String err = '']) => <String, dynamic>{
          't': 'ack',
          'id': id,
          'ok': ok,
          'err': err,
        };

    if (cmd == 'hb') {
      _lastHeartbeatAt = DateTime.now();
      return ack(true);
    }

    if (cmd == 'notifytest') {
      if (vRaw is Map) {
        final code = vRaw['code']?.toString() ?? 'TEST_ALERT';
        final tank = (vRaw['tank'] as num?)?.toInt() ?? 0;
        _emitEvent(code, tank: tank, v: 91, r: 'TEST');
        return ack(true);
      }
      return ack(false, 'BAD_VALUE');
    }

    if (cmd == 'estop') {
      if (v != 0 && v != 1) return ack(false, 'BAD_VALUE');
      if (v == 1) {
        estop = true;
      } else {
        estop = false;
        dm = 0;
        gm = 0;
        dt = 0;
        ds = 0;
        gp = false;
        dRun = 0;
        gRun = 0;
      }
      _recomputeLogic(tick: false);
      _pushStateIfAllowed();
      return ack(true);
    }

    if (estop) {
      return ack(false, 'ESTOP_ACTIVE');
    }

    switch (cmd) {
      case 'daily':
        if (v == null || v < 0 || v > 2) return ack(false, 'BAD_VALUE');
        dm = v;
        if (v != 2) {
          dt = 0;
        } else {
          _manualEnteredAt = DateTime.now();
        }
        _recomputeLogic(tick: false);
        _pushStateIfAllowed();
        return ack(true);

      case 'dailytank':
        if (dm != 2) return ack(false, 'DAILY_NOT_MANUAL');
        if (v == 3) return ack(false, 'RECYCLE_GARDEN_ONLY');
        if (v != 0 && v != 1 && v != 2) return ack(false, 'BAD_VALUE');
        dt = v!;
        _recomputeLogic(tick: false);
        _pushStateIfAllowed();
        return ack(true);

      case 'garden':
        if (v == null || v < 0 || v > 2) return ack(false, 'BAD_VALUE');
        gm = v;
        if (v != 2) {
          gp = false;
        }
        _recomputeLogic(tick: false);
        _pushStateIfAllowed();
        return ack(true);

      case 'gardenpump':
        if (gm != 2) return ack(false, 'GARDEN_NOT_MANUAL');
        if (v != 0 && v != 1) return ack(false, 'BAD_VALUE');
        gp = v == 1;
        _recomputeLogic(tick: false);
        _pushStateIfAllowed();
        return ack(true);

      case 'cal':
        if (vRaw is Map<String, dynamic>) {
          return _handleCalOp(vRaw, id);
        }
        return ack(false, 'BAD_VALUE');

      default:
        return ack(false, 'UNKNOWN_CMD');
    }
  }

  Map<String, dynamic> _handleCalOp(Map<String, dynamic> opData, int cmdId) {
    Map<String, dynamic> ack(bool ok, [String err = '', List<dynamic>? res]) =>
        <String, dynamic>{
          't': 'ack',
          'id': cmdId,
          'ok': ok,
          'err': err,
          'res': ?res,
        };

    if (dm != 0 || gm != 0 || ds != 0 || gp) {
      return ack(false, 'BUSY_CAL');
    }

    final op = opData['op']?.toString();
    if (op == 'tare') {
      if (simulateUnstable) {
        return ack(false, 'UNSTABLE');
      }
      final mask = (opData['mask'] as num?)?.toInt() ?? 0;
      if (mask <= 0 || mask > 7) return ack(false, 'BAD_MASK');
      final resList = <Map<String, dynamic>>[];
      for (var t = 0; t < 3; t++) {
        if ((mask & (1 << t)) != 0) {
          emptyCm[t] = t == 0 ? 11.82 : (t == 1 ? 11.40 : 12.44);
          spreadCm[t] = 0.12;
          calAt[t] = _nowEpochSec;
          if (emptyCm[t] - fullCm[t] >= 3.0) {
            calibrated[t] = true;
          }
          if (t == 0) gFloat = 0.0;
          if (t == 1) rFloat = 0.0;
          if (t == 2) cFloat = 0.0;
          resList.add({
            'tank': t,
            'emptyCm': emptyCm[t],
            'fullCm': fullCm[t],
            'spreadCm': spreadCm[t],
            'samples': 21,
            'levelNow': 0.0,
          });
          _emitEvent('CAL_DONE', tank: t);
        }
      }
      _recomputeLogic(tick: false);
      _pushStateIfAllowed();
      return ack(true, '', resList);
    }

    if (op == 'setHeight') {
      final tank = (opData['tank'] as num?)?.toInt();
      final heightCm = (opData['heightCm'] as num?)?.toDouble();
      if (tank == null || tank < 0 || tank > 2 || heightCm == null) {
        return ack(false, 'BAD_VALUE');
      }
      if (heightCm < 3.0) {
        return ack(false, 'HEIGHT_TOO_SMALL');
      }
      fullCm[tank] = emptyCm[tank] - heightCm;
      if (fullCm[tank] < 2.5) {
        return ack(false, 'FULL_TOO_CLOSE');
      }
      calibrated[tank] = true;
      calAt[tank] = _nowEpochSec;
      _recomputeLogic(tick: false);
      _pushStateIfAllowed();
      return ack(true);
    }

    if (op == 'captureFull') {
      final mask = (opData['mask'] as num?)?.toInt() ?? 0;
      if (mask <= 0 || mask > 7) return ack(false, 'BAD_MASK');
      for (var t = 0; t < 3; t++) {
        if ((mask & (1 << t)) != 0) {
          fullCm[t] = emptyCm[t] - 8.0;
          if (fullCm[t] < 2.5) fullCm[t] = 2.5;
          calibrated[t] = true;
          calAt[t] = _nowEpochSec;
          _emitEvent('CAL_DONE', tank: t);
        }
      }
      _recomputeLogic(tick: false);
      _pushStateIfAllowed();
      return ack(true);
    }

    if (op == null || op == 'set') {
      final tank = (opData['tank'] as num?)?.toInt();
      final empty = (opData['emptyCm'] ?? opData['empty'] as num?)?.toDouble();
      final fullD = (opData['fullCm'] ?? opData['full'] as num?)?.toDouble();
      if (tank != null && empty != null && fullD != null) {
        if (tank < 0 || tank > 2) return ack(false, 'BAD_VALUE');
        if (empty - fullD < 3.0) return ack(false, 'HEIGHT_TOO_SMALL');
        if (fullD < 2.5) return ack(false, 'FULL_TOO_CLOSE');
        emptyCm[tank] = empty;
        fullCm[tank] = fullD;
        calibrated[tank] = true;
        calAt[tank] = _nowEpochSec;
        _recomputeLogic(tick: false);
        _pushStateIfAllowed();
        return ack(true);
      }
      final sDry = (opData['soilDry'] as num?)?.toInt();
      final sWet = (opData['soilWet'] as num?)?.toInt();
      if (sDry != null || sWet != null) {
        if (sDry != null) soilDryRaw = sDry;
        if (sWet != null) soilWetRaw = sWet;
        soilCalibrated = true;
        _pushStateIfAllowed();
        return ack(true);
      }
    }

    if (op == 'reset') {
      final mask = (opData['mask'] as num?)?.toInt() ?? 7;
      for (var t = 0; t < 3; t++) {
        if ((mask & (1 << t)) != 0) {
          calibrated[t] = false;
        }
      }
      _recomputeLogic(tick: false);
      _pushStateIfAllowed();
      return ack(true);
    }

    if (op == 'soilDry') {
      soilDryRaw = _soilRawValue() > 0 ? _soilRawValue() : 3000;
      soilCalibrated = true;
      _pushStateIfAllowed();
      return ack(true);
    }

    if (op == 'soilWet') {
      soilWetRaw = _soilRawValue() > 0 ? _soilRawValue() : 1500;
      soilCalibrated = true;
      _pushStateIfAllowed();
      return ack(true);
    }

    return ack(false, 'BAD_VALUE');
  }

  Future<void> _handleHttpRequest(HttpRequest req) async {
    final path = req.uri.path;

    // Captive portal checks per Contract 2.1
    if (path == '/generate_204' || path == '/gen_204') {
      req.response.statusCode = HttpStatus.noContent;
      await req.response.close();
      return;
    }

    // WebSocket upgrade per Contract 2.4 / 2.5
    if (path == '/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
      final ws = await WebSocketTransformer.upgrade(req);
      _clients.add(ws);
      _lastHeartbeatAt = DateTime.now();
      if (!pausePush) {
        ws.add(jsonEncode(buildStateJson()));
      }
      ws.listen(
        (raw) {
          try {
            final decoded = jsonDecode(raw.toString());
            if (decoded is Map<String, dynamic>) {
              if (dropAck) {
                return;
              }
              final ack = _handleCommand(decoded);
              ws.add(jsonEncode(ack));
            }
          } catch (_) {}
        },
        onDone: () => _clients.remove(ws),
        onError: (_) => _clients.remove(ws),
        cancelOnError: true,
      );
      return;
    }

    Future<void> writeJson(int status, Object body) async {
      req.response.statusCode = status;
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(body));
      await req.response.close();
    }

    if (req.method == 'GET' && path == '/api/state') {
      await writeJson(HttpStatus.ok, buildStateJson());
      return;
    }

    if (req.method == 'GET' && path == '/api/cal') {
      await writeJson(HttpStatus.ok, {
        'cal': buildCalJson(),
        'soilCal': buildSoilCalJson(),
      });
      return;
    }

    if (req.method == 'POST' && path == '/api/cmd') {
      final rawBody = await utf8.decoder.bind(req).join();
      try {
        final decoded = jsonDecode(rawBody);
        if (decoded is! Map<String, dynamic>) {
          await writeJson(
              HttpStatus.badRequest, {'t': 'ack', 'id': 0, 'ok': false, 'err': 'BAD_VALUE'});
          return;
        }
        final ack = _handleCommand(decoded);
        if (dropAck) {
          await Future<void>.delayed(const Duration(seconds: 4));
          await writeJson(HttpStatus.gatewayTimeout,
              {'t': 'ack', 'id': ack['id'], 'ok': false, 'err': 'TIMEOUT'});
          return;
        }
        await writeJson(HttpStatus.ok, ack);
      } catch (_) {
        await writeJson(
            HttpStatus.badRequest, {'t': 'ack', 'id': 0, 'ok': false, 'err': 'BAD_VALUE'});
      }
      return;
    }

    if (req.method == 'GET' && path == '/api/events') {
      final since = int.tryParse(req.uri.queryParameters['since'] ?? '0') ?? 0;
      final reqBoot = int.tryParse(req.uri.queryParameters['boot'] ?? '');

      // Contract 2.5: If B differs from current boot, return whole ring
      List<Map<String, dynamic>> list;
      if (reqBoot != null && reqBoot != boot) {
        list = List<Map<String, dynamic>>.from(_events);
      } else {
        list = _events
            .where((e) => ((e['id'] as int?) ?? 0) > since)
            .toList(growable: false);
      }
      await writeJson(HttpStatus.ok, {'events': list});
      return;
    }

    if (req.method == 'GET' && path == '/api/info') {
      await writeJson(HttpStatus.ok, {
        'id': 'ESP32_SWM_01',
        'fw': '2.0.1',
        'build': 'fake-esp32-v1.1',
        'ssid': 'SmartWater_ESP32',
        'ip': '${_server?.address.address ?? '127.0.0.1'}:$port',
      });
      return;
    }

    if (req.method == 'GET' && path == '/api/usage') {
      await writeJson(HttpStatus.ok, {
        'today': {
          'g': use[0],
          'r': use[1],
          'c': use[2],
        },
        'timeSynced': timeSynced,
      });
      return;
    }

    if (req.method == 'POST' && path == '/api/time') {
      final rawBody = await utf8.decoder.bind(req).join();
      try {
        final decoded = jsonDecode(rawBody);
        if (decoded is Map<String, dynamic>) {
          final epoch = (decoded['epoch'] as num?)?.toInt();
          if (epoch != null && epoch > 0) {
            final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
            _epochOffsetSec = epoch - nowSec;
            timeSynced = true;
            _pushStateIfAllowed();
            await writeJson(HttpStatus.ok, {'ok': true, 'timeSynced': true});
            return;
          }
        }
      } catch (_) {}
      await writeJson(HttpStatus.badRequest, {'ok': false, 'err': 'BAD_VALUE'});
      return;
    }

    if (req.method == 'POST' && path == '/api/cal') {
      final rawBody = await utf8.decoder.bind(req).join();
      try {
        final decoded = jsonDecode(rawBody);
        if (decoded is! Map<String, dynamic>) {
          await writeJson(
              HttpStatus.badRequest, {'ok': false, 'err': 'BAD_VALUE'});
          return;
        }
        final ack = _handleCalOp(decoded, 0);
        final statusCode = ack['ok'] == true
            ? HttpStatus.ok
            : (ack['err'] == 'BUSY_CAL' ? HttpStatus.conflict : HttpStatus.badRequest);
        await writeJson(statusCode, ack);
      } catch (e) {
        await writeJson(HttpStatus.badRequest, {'ok': false, 'err': 'BAD_VALUE'});
      }
      return;
    }

    if (req.method == 'POST' && path == '/update') {
      if (ds != 0 || gp) {
        await writeJson(
            HttpStatus.conflict, {'ok': false, 'err': 'PUMP_RUNNING'});
        return;
      }
      await writeJson(HttpStatus.ok, {'ok': true});
      return;
    }

    // Admin HTTP endpoints for testing & dev
    if (path == '/admin/reboot') {
      reboot();
      await writeJson(HttpStatus.ok, {'ok': true, 'boot': boot, 'state': buildStateJson()});
      return;
    }

    if (path == '/admin/inject') {
      final q = req.uri.queryParameters;
      final code = q['code'] ?? 'TEST_EVENT';
      final tank = int.tryParse(q['tank'] ?? '-1');
      final to = int.tryParse(q['to'] ?? '-1');
      final v = int.tryParse(q['v'] ?? '50');
      final r = q['r'] ?? '';
      _emitEvent(code, tank: tank, to: to, v: v, r: r);
      await writeJson(HttpStatus.ok, {'ok': true, 'injected': code});
      return;
    }

    if (path == '/admin/set') {
      final q = req.uri.queryParameters;
      double? parseDouble(String key) =>
          q.containsKey(key) ? double.tryParse(q[key]!) : null;
      int? parseInt(String key) =>
          q.containsKey(key) ? int.tryParse(q[key]!) : null;
      bool? parseBool(String key) {
        if (!q.containsKey(key)) return null;
        final raw = q[key]!.toLowerCase();
        return raw == '1' || raw == 'true';
      }

      if (parseDouble('g') case final v?) gFloat = v;
      if (parseDouble('r') case final v?) rFloat = v;
      if (parseDouble('c') case final v?) cFloat = v;
      if (parseInt('soil') case final v?) soil = v;
      if (parseInt('dm') case final v?) dm = v.clamp(0, 2);
      if (parseInt('gm') case final v?) gm = v.clamp(0, 2);
      if (parseInt('dt') case final v?) dt = v.clamp(0, 2);
      if (parseInt('gRun') case final v?) gRun = v;
      if (parseBool('gp') case final v?) gp = v;
      if (parseBool('estop') case final v?) estop = v;
      if (parseBool('dropAck') case final v?) dropAck = v;
      if (parseBool('pausePush') case final v?) pausePush = v;
      if (parseBool('unstable') case final v?) simulateUnstable = v;

      _recomputeLogic(tick: false);
      _pushStateIfAllowed();
      await writeJson(HttpStatus.ok, {'ok': true, 'state': buildStateJson()});
      return;
    }

    if (path == '/admin/reset') {
      reset();
      await writeJson(HttpStatus.ok, {'ok': true, 'state': buildStateJson()});
      return;
    }

    req.response.statusCode = HttpStatus.notFound;
    await req.response.close();
  }

  String statusSummary() {
    return 'boot=$boot g=$g% (${gFloat.toStringAsFixed(1)}) r=$r% c=$c% soil=$soil% | '
        'dm=$dm dt=$dt ds=$ds | gm=$gm gp=$gp | estop=$estop | '
        'clients=${_clients.length} dropAck=$dropAck pausePush=$pausePush';
  }
}

Future<void> main(List<String> args) async {
  var port = 8080;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--port' && i + 1 < args.length) {
      port = int.tryParse(args[i + 1]) ?? port;
    } else if (args[i].startsWith('--port=')) {
      port = int.tryParse(args[i].substring('--port='.length)) ?? port;
    }
  }

  final server = FakeEsp32Server();
  await server.start(port: port);

  stdout.writeln('Fake ESP32 server listening on http://0.0.0.0:${server.port}');
  stdout.writeln('WebSocket: ws://127.0.0.1:${server.port}/ws');
  stdout.writeln('Admin URL: http://127.0.0.1:${server.port}/admin/set?g=95');
  stdout.writeln(
    'Stdin commands: g <pct>, r <pct>, c <pct>, soil <pct>, estop <0|1>, '
    'dropack <0|1>, pause <0|1>, reboot, reset, status, quit',
  );

  StreamSubscription<String>? stdinSub;
  try {
    stdinSub = stdin
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) async {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.isEmpty || parts[0].isEmpty) return;
      final cmd = parts[0].toLowerCase();
      final arg = parts.length > 1 ? double.tryParse(parts[1]) : null;
      switch (cmd) {
        case 'g':
          if (arg != null) server.gFloat = arg;
          break;
        case 'r':
          if (arg != null) server.rFloat = arg;
          break;
        case 'c':
          if (arg != null) server.cFloat = arg;
          break;
        case 'soil':
          if (arg != null) server.soil = arg.round();
          break;
        case 'estop':
          if (arg != null) server.estop = arg == 1;
          break;
        case 'dropack':
          if (arg != null) server.dropAck = arg == 1;
          break;
        case 'pause':
          if (arg != null) server.pausePush = arg == 1;
          break;
        case 'reboot':
          server.reboot();
          break;
        case 'reset':
          server.reset();
          break;
        case 'status':
          stdout.writeln(server.statusSummary());
          return;
        case 'quit':
        case 'exit':
          await stdinSub?.cancel();
          await server.stop();
          exit(0);
        default:
          stdout.writeln('Unknown command: $cmd');
          return;
        }
      server._recomputeLogic(tick: false);
      server._pushStateIfAllowed();
      stdout.writeln(server.statusSummary());
    }, onError: (_) {});
  } catch (_) {
    // Non-interactive stdin environments simply stay running via HTTP/WS.
  }
}
