import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/enums.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/hardware/hardware_ip_dialog.dart';
import '../calibration_wizard_screen.dart';
import '../hardware/hardware_manager.dart';
import '../hardware/hardware_models.dart';

class HardwareDebuggerScreen extends StatefulWidget {
  final HardwareManager? hardwareManager;
  final bool enableAgeTicker;

  const HardwareDebuggerScreen({
    super.key,
    this.hardwareManager,
    this.enableAgeTicker = true,
  });

  @override
  State<HardwareDebuggerScreen> createState() => _HardwareDebuggerScreenState();
}

class _HardwareDebuggerScreenState extends State<HardwareDebuggerScreen> {
  HardwareManager get _manager =>
      widget.hardwareManager ?? HardwareManager.instance;

  final List<TextEditingController> _emptyControllers = [];
  final List<TextEditingController> _fullControllers = [];
  final List<String?> _tankErrors = [null, null, null];
  String? _calBannerError;
  String? _calBannerSuccess;
  bool _isBusyCal = false;
  Timer? _ageTimer;

  @override
  void initState() {
    super.initState();
    _manager.acquire();
    final cfg = _manager.state.cfg;
    for (int i = 0; i < 3; i++) {
      _emptyControllers.add(
        TextEditingController(
          text: i < cfg.emptyCm.length ? cfg.emptyCm[i].toStringAsFixed(1) : '20.0',
        ),
      );
      _fullControllers.add(
        TextEditingController(
          text: i < cfg.fullCm.length ? cfg.fullCm[i].toStringAsFixed(1) : '2.0',
        ),
      );
    }
    if (widget.enableAgeTicker) {
      _ageTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void didUpdateWidget(covariant HardwareDebuggerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hardwareManager != widget.hardwareManager) {
      (oldWidget.hardwareManager ?? HardwareManager.instance).release();
      _manager.acquire();
    }
  }

  @override
  void dispose() {
    _ageTimer?.cancel();
    for (final c in _emptyControllers) {
      c.dispose();
    }
    for (final c in _fullControllers) {
      c.dispose();
    }
    _manager.release();
    super.dispose();
  }

  Future<void> _runCalAction(Future<String?> Function() action, String successMsg) async {
    setState(() {
      _isBusyCal = true;
      _calBannerError = null;
      _calBannerSuccess = null;
    });
    HapticFeedback.selectionClick();
    final err = await action();
    if (!mounted) return;
    setState(() {
      _isBusyCal = false;
      if (err != null) {
        _calBannerError = err;
      } else {
        _calBannerSuccess = successMsg;
      }
    });
  }

  Future<void> _applyManualTankLimits(int tankIndex) async {
    final emptyText = _emptyControllers[tankIndex].text.trim();
    final fullText = _fullControllers[tankIndex].text.trim();
    final emptyVal = double.tryParse(emptyText);
    final fullVal = double.tryParse(fullText);

    if (emptyVal == null || fullVal == null || emptyVal <= 0 || fullVal < 0) {
      setState(() {
        _tankErrors[tankIndex] = 'Enter valid numeric cm values';
      });
      return;
    }

    if (emptyVal - fullVal < 5.0) {
      setState(() {
        _tankErrors[tankIndex] = 'Empty must be at least 5 cm above full';
      });
      return;
    }

    setState(() {
      _tankErrors[tankIndex] = null;
    });

    await _runCalAction(
      () => _manager.setTankLimits(
        tank: tankIndex,
        empty: emptyVal,
        full: fullVal,
      ),
      '${TankId.values[tankIndex].displayName} tank calibration applied',
    );
  }

  Future<void> _openFirmwareUpdate() async {
    HapticFeedback.selectionClick();
    final launched = await _manager.openFirmwareUpdate();
    if (!mounted) return;
    if (!launched) {
      final url = _manager.firmwareUpdateUri.toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Open $url in your browser'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.ink,
          action: SnackBarAction(
            label: 'Copy',
            textColor: AppColors.live,
            onPressed: () {
              Clipboard.setData(ClipboardData(text: url));
            },
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _manager,
      builder: (context, _) {
        final state = _manager.state;
        final canCalibrate = state.canCalibrate && !_isBusyCal;

        return Scaffold(
          backgroundColor: AppColors.canvas,
          appBar: AppBar(
            title: GestureDetector(
              onLongPress: () => HardwareIpDialog.show(context, manager: _manager),
              child: const Text('Hardware Debugger'),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'Refresh from ESP32',
                onPressed: () => _manager.refresh(),
              ),
            ],
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppTokens.screenPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. LIVE TELEMETRY & RAW VALUES
                  _buildLiveTelemetryCard(state),
                  const SizedBox(height: AppTokens.space20),

                  // 2. CALIBRATION SECTION
                  _buildCalibrationSection(state, canCalibrate),
                  const SizedBox(height: AppTokens.space20),

                  // 3. FIRMWARE UPDATE
                  _buildFirmwareCard(),
                  const SizedBox(height: AppTokens.space20),

                  // 4. DEBUG-ONLY MOCK DEVICE & SCENARIOS (Hidden in release builds)
                  if (!kReleaseMode) ...[
                    _buildDebugMockSection(state),
                    const SizedBox(height: AppTokens.space20),
                  ],

                  const SizedBox(height: AppTokens.space24),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLiveTelemetryCard(HardwareStateData state) {
    String fmtDist(double d) => d < 0 ? 'FAULT (-1)' : '${d.toStringAsFixed(1)} cm';

    return GestureDetector(
      key: const ValueKey('debugger_connection_card'),
      onLongPress: () => HardwareIpDialog.show(context, manager: _manager),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppTokens.space16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: AppTokens.cardBorderRadius,
          boxShadow: AppTokens.softShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Live Raw Telemetry', style: AppText.title),
                ),
                _buildConnectionPill(state),
              ],
            ),
            const SizedBox(height: 12),
            _buildRawGrid([
              _RawMetric('gd (Ground)', fmtDist(state.gd)),
              _RawMetric('rd (Rain)', fmtDist(state.rd)),
              _RawMetric('cd (Recycle)', fmtDist(state.cd)),
              _RawMetric(
                'soilRaw',
                state.soilRaw < 0 ? '--' : '${state.soilRaw}',
              ),
              _RawMetric('ds (Daily relay)', state.dailyRelayLabel),
              _RawMetric('gp (Garden relay)', state.gardenRelayLabel),
              _RawMetric('seq', '${state.seq}'),
              _RawMetric('Message age', state.messageAgeText),
              _RawMetric(
                'Channels (dm/gm)',
                '${HardwareStateData.channelModeLabel(state.dm)} / ${HardwareStateData.channelModeLabel(state.gm)}',
              ),
              _RawMetric('Connection state', state.connectionState),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _buildConnectionPill(HardwareStateData state) {
    Color bg;
    if (state.isOffline) {
      bg = AppColors.danger;
    } else if (state.isStale) {
      bg = AppColors.warning;
    } else if (state.connectionState == 'connecting') {
      bg = AppColors.primary;
    } else {
      bg = AppColors.success;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppTokens.pillBorderRadius,
      ),
      child: Text(
        state.connectionState.toUpperCase(),
        style: AppText.labelBold.copyWith(color: Colors.white, fontSize: 10),
      ),
    );
  }

  Widget _buildRawGrid(List<_RawMetric> items) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: items.map((item) {
        return Container(
          width: 152,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.label,
                style: AppText.label.copyWith(fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 3),
              Text(
                item.value,
                style: AppText.labelBold.copyWith(fontSize: 13),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildCalibrationSection(HardwareStateData state, bool canCalibrate) {
    final disabledReason = state.calibrationDisabledReason;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Sensor Calibration', style: AppText.title),
              ),
              if (_isBusyCal)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 8),

          if (disabledReason != null) ...[
            Container(
              key: const ValueKey('calibration_disabled_banner'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.lock_outline_rounded,
                    color: AppColors.warning,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      disabledReason,
                      style: AppText.labelBold.copyWith(
                        color: AppColors.warning,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          if (_calBannerError != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.danger),
              ),
              child: Text(
                _calBannerError!,
                style: AppText.labelBold.copyWith(
                  color: AppColors.danger,
                  fontSize: 12,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          if (_calBannerSuccess != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.success),
              ),
              child: Text(
                _calBannerSuccess!,
                style: AppText.labelBold.copyWith(
                  color: AppColors.success,
                  fontSize: 12,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Per-tank calibration cards
          for (int i = 0; i < 3; i++) ...[
            _buildTankCalibrationCard(state, i, canCalibrate),
            const SizedBox(height: 12),
          ],

          // Soil calibration card
          _buildSoilCalibrationCard(state, canCalibrate),
        ],
      ),
    );
  }

  Widget _buildTankCalibrationCard(
    HardwareStateData state,
    int tankIndex,
    bool canCalibrate,
  ) {
    final tank = TankId.values[tankIndex];
    final isCalibrated = tankIndex < state.cfg.calibrated.length &&
        state.cfg.calibrated[tankIndex];
    final liveDist = state.distanceForTank(tankIndex);
    final savedEmpty = tankIndex < state.cfg.emptyCm.length
        ? state.cfg.emptyCm[tankIndex]
        : 20.0;
    final savedFull = tankIndex < state.cfg.fullCm.length
        ? state.cfg.fullCm[tankIndex]
        : 2.0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: AppTokens.rowBorderRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isCalibrated
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked,
                key: ValueKey('cal_tank_${tankIndex}_checkmark'),
                size: 18,
                color: isCalibrated ? AppColors.success : AppColors.inkSoft,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${tank.displayName} Tank',
                  style: AppText.labelBold.copyWith(fontSize: 14),
                ),
              ),
              TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CalibrationWizardScreen(
                        tankId: tank,
                        hardwareManager: _manager,
                      ),
                    ),
                  );
                },
                child: const Text('Wizard'),
              ),
            ],
          ),
          Text(
            'Live: ${liveDist < 0 ? "FAULT" : "${liveDist.toStringAsFixed(1)} cm"} • Saved empty ${savedEmpty.toStringAsFixed(1)} cm / full ${savedFull.toStringAsFixed(1)} cm',
            style: AppText.label.copyWith(fontSize: 11),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: ValueKey('cal_tank_${tankIndex}_empty_btn'),
                  onPressed: canCalibrate
                      ? () => _runCalAction(
                            () => _manager.captureTank(
                              tank: tankIndex,
                              point: 'empty',
                            ),
                            '${tank.displayName} EMPTY captured',
                          )
                      : null,
                  child: const Text('Capture EMPTY'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  key: ValueKey('cal_tank_${tankIndex}_full_btn'),
                  onPressed: canCalibrate
                      ? () => _runCalAction(
                            () => _manager.captureTank(
                              tank: tankIndex,
                              point: 'full',
                            ),
                            '${tank.displayName} FULL captured',
                          )
                      : null,
                  child: const Text('Capture FULL'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('cal_tank_${tankIndex}_empty_field'),
                  controller: _emptyControllers[tankIndex],
                  enabled: canCalibrate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Empty cm',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: ValueKey('cal_tank_${tankIndex}_full_field'),
                  controller: _fullControllers[tankIndex],
                  enabled: canCalibrate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Full cm',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                key: ValueKey('cal_tank_${tankIndex}_apply_btn'),
                onPressed: canCalibrate
                    ? () => _applyManualTankLimits(tankIndex)
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.ink,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Apply'),
              ),
            ],
          ),
          if (_tankErrors[tankIndex] != null) ...[
            const SizedBox(height: 6),
            Text(
              _tankErrors[tankIndex]!,
              style: AppText.labelBold.copyWith(
                color: AppColors.danger,
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSoilCalibrationCard(HardwareStateData state, bool canCalibrate) {
    final isCalibrated = state.cfg.soilCalibrated;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: AppTokens.rowBorderRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isCalibrated
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked,
                key: const ValueKey('cal_soil_checkmark'),
                size: 18,
                color: isCalibrated ? AppColors.success : AppColors.inkSoft,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Soil Moisture Sensor',
                  style: AppText.labelBold.copyWith(fontSize: 14),
                ),
              ),
              Text(
                state.soilRaw < 0 ? 'ADC: --' : 'ADC: ${state.soilRaw}',
                style: AppText.label.copyWith(fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton(
                key: const ValueKey('cal_soil_dry_btn'),
                onPressed: canCalibrate
                    ? () => _runCalAction(
                          () => _manager.captureSoil(point: 'soilDry'),
                          'Soil DRY captured',
                        )
                    : null,
                child: const Text('Capture DRY (sensor in air)'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: const ValueKey('cal_soil_wet_btn'),
                onPressed: canCalibrate
                    ? () => _runCalAction(
                          () => _manager.captureSoil(point: 'soilWet'),
                          'Soil WET captured',
                        )
                    : null,
                child: const Text('Capture WET (sensor in water)'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFirmwareCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('OTA Firmware', style: AppText.title),
          const SizedBox(height: 6),
          Text(
            'Opens ${_manager.firmwareUpdateUri} in the external browser.',
            style: AppText.bodySoft.copyWith(fontSize: 13),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const ValueKey('firmware_update_btn'),
              onPressed: _openFirmwareUpdate,
              icon: const Icon(Icons.open_in_browser_rounded, size: 18),
              label: const Text('Firmware update'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.ink,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: AppTokens.pillBorderRadius,
                ),
                elevation: 0,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDebugMockSection(HardwareStateData state) {
    final isMock = _manager.useMockDevice;
    final scenarios = <MapEntry<String, String>>[
      const MapEntry('Normal', 'normal'),
      const MapEntry('Channels Off', 'channels_off'),
      const MapEntry('Channels Active', 'channels_active'),
      const MapEntry('Offline', 'offline'),
      const MapEntry('Stale', 'stale'),
      const MapEntry('Ground Low', 'ground_low'),
      const MapEntry('Rain Fault', 'rain_fault'),
      const MapEntry('Soil Dry', 'soil_dry'),
      const MapEntry('E-Stop', 'estop'),
      const MapEntry('Uncalibrated', 'uncalibrated'),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Developer Tools', style: AppText.title),
          const SizedBox(height: 4),
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              key: const ValueKey('use_mock_device_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Use mock device'),
              subtitle: Text(
                isMock
                    ? 'Simulating ESP32 locally for scenario testing'
                    : 'Connected to live ESP32 (${_manager.deviceIp})',
                style: AppText.bodySoft.copyWith(fontSize: 12),
              ),
              value: isMock,
              onChanged: (val) => _manager.setUseMockDevice(val),
            ),
          ),
          const Divider(height: 20),
          Text('Scenario Injector', style: AppText.labelBold.copyWith(fontSize: 14)),
          const SizedBox(height: 4),
          Text(
            isMock
                ? 'Tap a scenario to inject simulated hardware state.'
                : 'Enable "Use mock device" to use scenarios.',
            style: AppText.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: scenarios.map((entry) {
              return ActionChip(
                label: Text(entry.key),
                onPressed: isMock
                    ? () => _manager.injectScenario(entry.value)
                    : null,
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _RawMetric {
  final String label;
  final String value;
  const _RawMetric(this.label, this.value);
}
