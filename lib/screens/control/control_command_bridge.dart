import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../models/device_state.dart';
import '../../providers/device_provider.dart';

/// Result of a hardware command acknowledgment per Contract 2.5.
class ControlAckResult {
  final bool ok;
  final String errorCode;

  const ControlAckResult({
    required this.ok,
    this.errorCode = '',
  });

  factory ControlAckResult.success() => const ControlAckResult(ok: true);

  factory ControlAckResult.failure([String code = '']) =>
      ControlAckResult(ok: false, errorCode: code);
}

/// Transport interface for Logic v2 control commands.
abstract class ControlTransport {
  /// Sends `cmd: "daily"`, `v: 0|1|2`.
  Future<ControlAckResult> setDailyMode(int mode);

  /// Sends `cmd: "dailytank"`, `v: 0|1|2`.
  Future<ControlAckResult> setDailyTank(int tank);

  /// Sends `cmd: "garden"`, `v: 0|1|2`.
  Future<ControlAckResult> setGardenMode(int mode);

  /// Sends `cmd: "gardenpump"`, `v: 0|1`.
  Future<ControlAckResult> setGardenPump(bool on);

  /// Sends `cmd: "estop"`, `v: 0|1`.
  Future<ControlAckResult> setEstop(bool on);
}

/// Bridges [ControlTransport] to [DeviceProvider] and its underlying Logic v2
/// [DeviceService] (`CmdResult`-returning methods).
class ProviderControlTransport implements ControlTransport {
  final DeviceProvider provider;

  const ProviderControlTransport(this.provider);

  @override
  Future<ControlAckResult> setDailyMode(int mode) async {
    final channelMode = ChannelMode.fromInt(mode);
    final d = provider as dynamic;
    try {
      dynamic res;
      try {
        res = await d.setDailyMode(channelMode);
      } on TypeError {
        res = await d.setDailyMode(mode);
      }
      return _interpretResult(res);
    } on NoSuchMethodError {
      final res = await provider.service.setDailyMode(channelMode);
      return ControlAckResult(ok: res.ok, errorCode: res.errorCode);
    } catch (_) {
      return ControlAckResult.failure(_extractProviderError() ?? '');
    }
  }

  @override
  Future<ControlAckResult> setDailyTank(int tank) async {
    final tankId = tank == 1
        ? TankId.ground
        : (tank == 2 ? TankId.rain : null);
    final d = provider as dynamic;
    try {
      dynamic res;
      try {
        res = await d.setDailyTank(tankId);
      } on TypeError {
        res = await d.setDailyTank(tank);
      }
      return _interpretResult(res);
    } on NoSuchMethodError {
      final res = await provider.service.setDailyTank(tankId);
      return ControlAckResult(ok: res.ok, errorCode: res.errorCode);
    } catch (_) {
      return ControlAckResult.failure(_extractProviderError() ?? '');
    }
  }

  @override
  Future<ControlAckResult> setGardenMode(int mode) async {
    final channelMode = ChannelMode.fromInt(mode);
    final d = provider as dynamic;
    try {
      dynamic res;
      try {
        res = await d.setGardenMode(channelMode);
      } on TypeError {
        res = await d.setGardenMode(mode);
      }
      return _interpretResult(res);
    } on NoSuchMethodError {
      final res = await provider.service.setGardenMode(channelMode);
      return ControlAckResult(ok: res.ok, errorCode: res.errorCode);
    } catch (_) {
      return ControlAckResult.failure(_extractProviderError() ?? '');
    }
  }

  @override
  Future<ControlAckResult> setGardenPump(bool on) async {
    final d = provider as dynamic;
    try {
      final res = await d.setGardenPump(on);
      return _interpretResult(res);
    } on NoSuchMethodError {
      final res = await provider.service.setGardenPump(on);
      return ControlAckResult(ok: res.ok, errorCode: res.errorCode);
    } catch (_) {
      return ControlAckResult.failure(_extractProviderError() ?? '');
    }
  }

  @override
  Future<ControlAckResult> setEstop(bool on) async {
    final res = await provider.service.setEstop(on);
    return ControlAckResult(ok: res.ok, errorCode: res.errorCode);
  }

  ControlAckResult _fromBool(bool ok) {
    if (ok) {
      provider.consumeSnackbarMessage();
      return ControlAckResult.success();
    }
    return ControlAckResult.failure(_extractProviderError() ?? 'TIMEOUT');
  }

  ControlAckResult _interpretResult(dynamic res) {
    if (res is ControlAckResult) return res;
    if (res is bool) return _fromBool(res);
    if (res is String) {
      if (res.isEmpty) return ControlAckResult.success();
      return ControlAckResult.failure(res);
    }
    if (res is Map) {
      final ok = res['ok'] == true;
      final err = res['err']?.toString() ?? '';
      return ControlAckResult(ok: ok, errorCode: err);
    }
    try {
      final d = res as dynamic;
      final ok = d.ok == true;
      String err = '';
      try {
        err = d.errorCode?.toString() ?? '';
      } catch (_) {}
      if (err.isEmpty) {
        try {
          err = d.err?.toString() ?? '';
        } catch (_) {}
      }
      return ControlAckResult(ok: ok, errorCode: err);
    } catch (_) {
      return ControlAckResult.failure(_extractProviderError() ?? '');
    }
  }

  String? _extractProviderError() {
    final d = provider as dynamic;
    try {
      final code = d.lastErrorCode?.toString();
      if (code != null && code.isNotEmpty) return code;
    } catch (_) {}
    try {
      final code = d.lastCommandError?.toString();
      if (code != null && code.isNotEmpty) return code;
    } catch (_) {}
    final snack = provider.consumeSnackbarMessage();
    if (snack != null && snack.isNotEmpty) {
      const known = [
        'DAILY_NOT_MANUAL',
        'GARDEN_NOT_MANUAL',
        'RECYCLE_GARDEN_ONLY',
        'ESTOP_ACTIVE',
        'TANK_LOW',
        'BAD_VALUE',
        'BUSY_CAL',
      ];
      final upper = snack.toUpperCase();
      for (final k in known) {
        if (upper.contains(k)) return k;
      }
      if (upper.contains('RECYCLE') && upper.contains('GARDEN')) {
        return 'RECYCLE_GARDEN_ONLY';
      }
      if (upper.contains('DID NOT RESPOND') || upper.contains('TIMEOUT')) {
        return 'TIMEOUT';
      }
    }
    return null;
  }
}

/// Optional direct HTTP command transport against Contract 2.5 (`POST /api/cmd`),
/// useful for widget/integration testing against a fake server.
class HttpContractControlTransport implements ControlTransport {
  final Uri baseUri;
  final HttpClient? client;
  int _nextId = 1;

  HttpContractControlTransport({
    required this.baseUri,
    this.client,
  });

  Future<ControlAckResult> _sendCmd(String cmd, int v) async {
    final httpClient = client ?? HttpClient();
    httpClient.connectionTimeout = const Duration(seconds: 3);
    try {
      final cmdUri = baseUri.resolve('/api/cmd');
      final req = await httpClient.postUrl(cmdUri).timeout(
            const Duration(seconds: 3),
          );
      final cmdBytes = utf8.encode(
        jsonEncode({'id': _nextId++, 'cmd': cmd, 'v': v}),
      );
      req.headers.contentType = ContentType.json;
      req.contentLength = cmdBytes.length;
      req.add(cmdBytes);
      final resp = await req.close().timeout(const Duration(seconds: 3));
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final ok = decoded['ok'] == true;
        final err = decoded['err']?.toString() ?? '';
        return ControlAckResult(ok: ok, errorCode: err);
      }
      return ControlAckResult.failure('BAD_VALUE');
    } on TimeoutException {
      return ControlAckResult.failure('TIMEOUT');
    } catch (_) {
      return ControlAckResult.failure('OFFLINE');
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  @override
  Future<ControlAckResult> setDailyMode(int mode) => _sendCmd('daily', mode);

  @override
  Future<ControlAckResult> setDailyTank(int tank) =>
      _sendCmd('dailytank', tank);

  @override
  Future<ControlAckResult> setGardenMode(int mode) => _sendCmd('garden', mode);

  @override
  Future<ControlAckResult> setGardenPump(bool on) =>
      _sendCmd('gardenpump', on ? 1 : 0);

  @override
  Future<ControlAckResult> setEstop(bool on) => _sendCmd('estop', on ? 1 : 0);
}
