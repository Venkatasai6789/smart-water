import 'dart:convert';
import 'package:http/http.dart' as http;

/// Pushes the phone's local epoch and timezone offset to the ESP32 (`POST /api/time`).
class TimeSync {
  final http.Client _client;
  final DateTime Function() _clock;
  final bool _ownsClient;

  TimeSync({
    http.Client? client,
    DateTime Function()? clock,
  })  : _client = client ?? http.Client(),
        _clock = clock ?? DateTime.now,
        _ownsClient = client == null;

  /// Sends `{"epoch": <sec>, "tzMin": <offsetMinutes>}` to `http://<host>/api/time`.
  Future<bool> sync(String host) async {
    final now = _clock();
    final body = jsonEncode({
      'epoch': now.millisecondsSinceEpoch ~/ 1000,
      'tzMin': now.timeZoneOffset.inMinutes,
    });

    try {
      final response = await _client
          .post(
            Uri.parse('http://$host/api/time'),
            headers: const {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 3));
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
