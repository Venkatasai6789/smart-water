import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/enums.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';
import '../widgets/hardware/hardware_info_row.dart';
import '../widgets/hardware/hardware_ip_dialog.dart';
import 'calibration/calibration_screen.dart';
import 'calibration_wizard_screen.dart';
import 'debugger/hardware_debugger_screen.dart';
import 'hardware/hardware_manager.dart';
import 'hardware/hardware_models.dart';

class DeviceScreen extends StatefulWidget {
  final HardwareManager? hardwareManager;

  const DeviceScreen({super.key, this.hardwareManager});

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  HardwareManager get _manager =>
      widget.hardwareManager ?? HardwareManager.instance;

  @override
  void initState() {
    super.initState();
    _manager.acquire();
  }

  @override
  void didUpdateWidget(covariant DeviceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hardwareManager != widget.hardwareManager) {
      (oldWidget.hardwareManager ?? HardwareManager.instance).release();
      _manager.acquire();
    }
  }

  @override
  void dispose() {
    _manager.release();
    super.dispose();
  }

  void _openDebugger() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HardwareDebuggerScreen(hardwareManager: _manager),
      ),
    );
  }

  void _openCalibration() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const CalibrationScreen(),
      ),
    );
  }

  void _showTankWizardPicker() {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28.0)),
          ),
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenPadding,
            16.0,
            AppTokens.screenPadding,
            32.0,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.hairline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text('Guided Calibration Wizard', style: AppText.title),
                const SizedBox(height: 6),
                Text(
                  'Select a tank to calibrate empty and full levels, or open the full Hardware Debugger.',
                  style: AppText.bodySoft.copyWith(fontSize: 13),
                ),
                const SizedBox(height: 16),
                ...TankId.values.map((id) {
                  final color = AppColors.forTank(id);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10.0),
                    child: Material(
                      color: AppColors.surfaceMuted,
                      borderRadius: AppTokens.cardBorderRadius,
                      child: InkWell(
                        borderRadius: AppTokens.cardBorderRadius,
                        onTap: () {
                          Navigator.pop(ctx);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => CalibrationWizardScreen(
                                tankId: id,
                                hardwareManager: _manager,
                              ),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16.0,
                            vertical: 14.0,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.15),
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Icon(
                                    Icons.water_drop_rounded,
                                    color: color,
                                    size: 20,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${id.displayName} Tank',
                                      style: AppText.labelBold.copyWith(fontSize: 14),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'HC-SR04 ultrasonic sensor',
                                      style: AppText.bodySoft.copyWith(fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: AppColors.inkSoft,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _openDebugger();
                    },
                    icon: const Icon(Icons.bug_report_outlined, size: 18),
                    label: const Text('Open Hardware Debugger'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: AppTokens.pillBorderRadius,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _copyToClipboard(String label, String text) {
    if (text.isEmpty || text == '--') return;
    Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied $label: $text'),
        duration: const Duration(seconds: 1),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.ink,
      ),
    );
  }

  Color _statusBadgeColor(HardwareStateData state) {
    if (!state.online || state.connectionState == 'disconnected') {
      return AppColors.inkSoft;
    }
    if (state.connectionState == 'stale') {
      return AppColors.warning;
    }
    if (state.connectionState == 'connecting') {
      return AppColors.primary;
    }
    return AppColors.success;
  }

  String _statusBadgeLabel(HardwareStateData state) {
    if (_manager.useMockDevice) {
      return state.online ? 'Mock Connected' : 'Mock Offline';
    }
    switch (state.connectionState) {
      case 'connected':
        return 'Connected';
      case 'stale':
        return 'Stale';
      case 'connecting':
        return 'Connecting';
      default:
        return 'Offline';
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _manager,
      builder: (context, _) {
        final state = _manager.state;
        final isGreyed = state.isStale || state.isOffline;

        return Scaffold(
          backgroundColor: AppColors.canvas,
          body: SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.screenPadding,
                12.0,
                AppTokens.screenPadding,
                110.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1) TOP BAR: Title "Device" with hidden debug long-press
                  GestureDetector(
                    onLongPress: _openDebugger,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Device', style: AppText.display),
                              const SizedBox(height: 2),
                              Text(
                                'ESP32 Hardware & Telemetry',
                                style: AppText.bodySoft.copyWith(fontSize: 13),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.bug_report_outlined,
                            color: AppColors.inkSoft,
                            size: 22,
                          ),
                          tooltip: 'Hardware Debugger',
                          onPressed: _openDebugger,
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: AppTokens.space20),

                  // 2) HEADER CARD
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppTokens.space24),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          AppColors.skyWashTop,
                          AppColors.skyWashBottom,
                        ],
                      ),
                      borderRadius: AppTokens.cardBorderRadius,
                      boxShadow: AppTokens.softShadow,
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: AppTokens.softShadow,
                          ),
                          child: const Center(
                            child: Icon(
                              Icons.memory_rounded,
                              color: AppColors.primary,
                              size: 28,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text('Smart Water - ESP32', style: AppText.title),
                        const SizedBox(height: 8),

                        // Connection status & Wi-Fi SSID badges
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: _statusBadgeColor(state),
                                borderRadius: AppTokens.pillBorderRadius,
                              ),
                              child: Text(
                                _statusBadgeLabel(state),
                                style: AppText.labelBold.copyWith(
                                  color: Colors.white,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: AppTokens.pillBorderRadius,
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.ink.withValues(alpha: 0.05),
                                    blurRadius: 4,
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.wifi_rounded,
                                    size: 14,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    state.wifiNetworkText,
                                    style: AppText.label.copyWith(
                                      color: AppColors.inkSoft,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        if (state.isStale) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Last updated ${state.lastUpdatedClockText}',
                            style: AppText.label.copyWith(
                              color: AppColors.warning,
                              fontSize: 11,
                            ),
                          ),
                        ],

                        const SizedBox(height: 12),
                        Text(
                          'SoftAP direct link • 3 tanks + 1 soil sensor',
                          style: AppText.bodySoft.copyWith(fontSize: 13),
                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 20),

                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            ElevatedButton.icon(
                              onPressed: _openDebugger,
                              icon: const Icon(Icons.tune_rounded, size: 18),
                              label: const Text('Hardware Debugger'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.ink,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: AppTokens.pillBorderRadius,
                                ),
                                elevation: 0,
                              ),
                            ),
                            Container(
                              width: 44,
                              height: 44,
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                boxShadow: AppTokens.softShadow,
                              ),
                              child: IconButton(
                                icon: const Icon(
                                  Icons.refresh_rounded,
                                  color: AppColors.ink,
                                  size: 20,
                                ),
                                tooltip: 'Refresh from ESP32',
                                onPressed: () async {
                                  HapticFeedback.selectionClick();
                                  await _manager.refresh();
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Refreshed ESP32 device state'),
                                      duration: Duration(seconds: 1),
                                      behavior: SnackBarBehavior.floating,
                                      backgroundColor: AppColors.ink,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: AppTokens.space24),

                  // 3) SENSOR CALIBRATION CARD
                  _buildSensorCalibrationCard(state),

                  const SizedBox(height: AppTokens.space24),
                  Text('Hardware & Telemetry Specs', style: AppText.title),
                  const SizedBox(height: AppTokens.space12),

                  // 4) HARDWARE TAB DATA MAP ROWS
                  HardwareInfoRow(
                    icon: Icons.fingerprint_rounded,
                    label: 'Device ID',
                    value: state.deviceIdText,
                    actionIcon: Icons.copy_rounded,
                    actionTooltip: 'Copy Device ID',
                    isGreyed: isGreyed,
                    onAction: () => _copyToClipboard('Device ID', state.deviceIdText),
                  ),
                  HardwareInfoRow(
                    icon: Icons.cable_rounded,
                    label: 'Connection',
                    value: _manager.wsUrl,
                    actionIcon: Icons.copy_rounded,
                    actionTooltip: 'Copy WebSocket URL',
                    onAction: () => _copyToClipboard('Connection', _manager.wsUrl),
                    onLongPress: () => HardwareIpDialog.show(
                      context,
                      manager: _manager,
                    ),
                  ),
                  HardwareInfoRow(
                    icon: Icons.wifi_rounded,
                    label: 'Wi-Fi network',
                    value: state.wifiNetworkText,
                    isGreyed: isGreyed,
                  ),
                  HardwareInfoRow(
                    icon: Icons.smartphone_rounded,
                    label: 'Connected phones',
                    value: state.connectedPhonesText,
                    isGreyed: isGreyed,
                  ),
                  HardwareInfoRow(
                    icon: Icons.schedule_rounded,
                    label: 'Time sync',
                    value: state.timeSyncText,
                    isGreyed: isGreyed,
                  ),
                  HardwareInfoRow(
                    icon: Icons.system_update_rounded,
                    label: 'Firmware Version',
                    value: state.firmwareVersionText,
                    isGreyed: isGreyed,
                  ),
                  HardwareInfoRow(
                    icon: Icons.access_time_rounded,
                    label: 'Uptime',
                    value: state.formattedUptime,
                    isGreyed: isGreyed,
                  ),
                  HardwareInfoRow(
                    icon: Icons.shield_outlined,
                    label: 'Low-level Cutoff',
                    value: state.lowCutoffText,
                    isGreyed: isGreyed,
                  ),
                  HardwareInfoRow(
                    icon: Icons.water_damage_outlined,
                    label: 'Full alert',
                    value: state.fullAlertText,
                    isGreyed: isGreyed,
                  ),
                  HardwareInfoRow(
                    icon: Icons.timer_outlined,
                    label: 'Max Runtime Safeguard',
                    value: state.maxRuntimeText,
                    isGreyed: isGreyed,
                  ),
                  HardwareInfoRow(
                    icon: Icons.grass_rounded,
                    label: 'Soil Thresholds',
                    value: state.soilThresholdsText,
                    isGreyed: isGreyed,
                  ),

                  const SizedBox(height: AppTokens.space32),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSensorCalibrationCard(HardwareStateData state) {
    final cal = state.cfg.calibrated;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space20),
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
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(
                  color: AppColors.primaryTint,
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: Icon(
                    Icons.straighten_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Sensor Calibration', style: AppText.title.copyWith(fontSize: 17)),
                    const SizedBox(height: 2),
                    Text(
                      'Ultrasonic tank limits & soil ADC points',
                      style: AppText.bodySoft.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _buildCalChip('Ground', cal.isNotEmpty && cal[0]),
              _buildCalChip('Rain', cal.length > 1 && cal[1]),
              _buildCalChip('Recycle', cal.length > 2 && cal[2]),
              _buildCalChip('Soil', state.cfg.soilCalibrated),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _openCalibration,
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Calibrate Tanks'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: AppTokens.pillBorderRadius,
                    ),
                    elevation: 0,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _showTankWizardPicker,
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                  label: const Text('Wizard'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.ink,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: AppTokens.pillBorderRadius,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCalChip(String label, bool isCalibrated) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: isCalibrated
            ? AppColors.success.withValues(alpha: 0.12)
            : AppColors.surfaceMuted,
        borderRadius: AppTokens.pillBorderRadius,
        border: Border.all(
          color: isCalibrated
              ? AppColors.success.withValues(alpha: 0.4)
              : AppColors.hairline,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isCalibrated ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 14,
            color: isCalibrated ? AppColors.success : AppColors.inkSoft,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: AppText.labelBold.copyWith(
              fontSize: 11,
              color: isCalibrated ? AppColors.success : AppColors.inkSoft,
            ),
          ),
        ],
      ),
    );
  }
}
