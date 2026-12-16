import '../models/device_state.dart';
import '../models/event.dart';

export '../models/device_state.dart';
export '../models/event.dart';

/// Abstract interface for device communication (ESP32 and Mock implementations).
abstract class DeviceService {
  /// Stream of state updates emitted by the hardware.
  Stream<DeviceState> get state;

  /// Legacy alias for [state] stream.
  Stream<DeviceState> get stream => state;

  /// Current synchronous snapshot.
  DeviceState get currentState;

  /// Stream of live hardware events (`TANK_FULL`, `TANK_LOW`, etc.).
  Stream<DeviceEvent> get events;

  /// Stream of reconnected missed-event batches for summary collapse (>3 events).
  Stream<List<DeviceEvent>> get eventBatches => const Stream.empty();

  /// Triggers a synthetic test event on the controller/fake server.
  Future<CmdResult> sendNotifyTest({
    String code = 'TANK_FULL',
    int tank = 1,
    int? to,
    int? v,
    String? r,
  }) =>
      Future.value(const CmdResult.failure('UNSUPPORTED'));

  /// Stream of connection status transitions per contract 2.8.
  Stream<ConnectionStatus> get connection;

  /// Current synchronous connection status.
  ConnectionStatus get currentConnection;

  /// Set Daily channel operating mode (0 off, 1 auto, 2 manual).
  Future<CmdResult> setDailyMode(ChannelMode mode);

  /// Set Daily manual tank (ground, rain, or null to stop; recycle is rejected).
  Future<CmdResult> setDailyTank(TankId? tank);

  /// Set Garden channel operating mode (0 off, 1 auto, 2 manual).
  Future<CmdResult> setGardenMode(ChannelMode mode);

  /// Set Garden manual Recycle pump on/off.
  Future<CmdResult> setGardenPump(bool on);

  /// Toggle hardware emergency stop latch.
  Future<CmdResult> setEstop(bool on);

  /// Push current phone epoch and timezone offset to the device (POST /api/time).
  Future<void> postTime();

  /// Fetch missed events since [since] event id and [boot] (GET /api/events?since=&boot=).
  Future<List<DeviceEvent>> fetchEvents(int since, {int? boot});

  /// Fetch daily pump runtime usage (GET /api/usage).
  Future<Usage> fetchUsage();

  /// Fetch hardware metadata (GET /api/info).
  Future<Info> fetchInfo();

  /// Fetch complete calibration data (GET /api/cal).
  Future<Calibration> fetchCalibration();

  /// Tare (zero) selected tanks per Contract v1.1 (POST /api/cal or ws cal).
  Future<CalResult> tare(Set<TankId> tanks);

  /// Capture full level for selected tanks per Contract v1.1.
  Future<CalResult> captureFull(Set<TankId> tanks);

  /// Set measurable water height in cm for a tank (fullCm = emptyCm - heightCm).
  Future<CalResult> setHeight(TankId tank, double heightCm);

  /// Save per-tank calibration limits.
  Future<CalResult> setCalibration(TankId tank, double emptyCm, double fullCm);

  /// Reset calibration for selected tanks to UNCAL.
  Future<CalResult> resetCalibration(Set<TankId> tanks);

  /// Save soil sensor calibration point.
  Future<CalResult> captureSoil(bool isDry);

  /// Legacy calibration command (POST /api/cal).
  Future<CmdResult> calibrate({
    int? tank,
    double? empty,
    double? full,
    int? soilDry,
    int? soilWet,
    String? capture,
  });

  /// Stream of raw ultrasonic distance in cm for guided calibration.
  Stream<double?> liveDistance(TankId t) =>
      state.map((s) => s.distanceForTank(t));

  /// Clean up timers, sockets, and stream controllers.
  void dispose();
}
