import 'package:flutter/material.dart';
import '../../models/device_state.dart';
import '../../screens/control/control_state_data.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/app_tokens.dart';
import '../pump_switch.dart';
import '../segmented_pill.dart';
import '../status_chip.dart';

/// GARDEN WATERING channel card (teal accent) per Logic v2.
class GardenWateringCard extends StatelessWidget {
  final ControlStateData state;
  final bool isSendingMode;
  final bool isSendingPump;
  final ValueChanged<int> onModeChanged;
  final ValueChanged<bool> onPumpToggled;

  const GardenWateringCard({
    super.key,
    required this.state,
    required this.isSendingMode,
    required this.isSendingPump,
    required this.onModeChanged,
    required this.onPumpToggled,
  });

  String _helperText() {
    switch (state.gm) {
      case 1:
        return 'Waters when soil is ${state.cfg.soilDry}% or drier, stops at ${state.cfg.soilWet}%. Recycle only.';
      case 2:
        return 'Runs the Recycle pump now, regardless of soil. Stops after 10 minutes.';
      case 0:
      default:
        return 'Garden watering is off. Recycle pump is stopped.';
    }
  }

  String _soilLabel() {
    final upper = state.soilStatus.toUpperCase().trim();
    if (state.soil == null || upper == 'FAULT' || upper == 'UNKNOWN') {
      return 'Soil: Sensor fault';
    }
    return 'Soil: ${state.soil}% • $upper';
  }

  @override
  Widget build(BuildContext context) {
    final bool modeControlsLocked = state.estop || !state.online || isSendingMode;
    final bool isAuto = state.gm == 1;
    final bool isManual = state.gm == 2;
    final bool showSpinner = isSendingMode || isSendingPump;

    final String? recycleLockReason = state.lockReason(TankId.recycle);
    final bool isRecycleLocked = recycleLockReason != null;

    final int? recycleLevel = state.recycle;
    final TankHealth recycleHealth = state.recycleHealth;
    final String recycleLevelText =
        (recycleLevel == null || recycleHealth == TankHealth.fault)
            ? 'FAULT'
            : '$recycleLevel% • ${recycleHealth.label}';

    final String runMmSs = ControlStateData.formatMmSs(state.gRun);
    final String maxMmSs = ControlStateData.formatMmSs(state.cfg.maxRun);

    return Container(
      key: const ValueKey('garden_watering_card'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        border: Border.all(
          color: AppColors.recycle.withValues(alpha: 0.3),
          width: 1.5,
        ),
        boxShadow: AppTokens.softShadow,
      ),
      child: ClipRRect(
        borderRadius: AppTokens.cardBorderRadius,
        child: Container(
          decoration: const BoxDecoration(
            border: Border(
              left: BorderSide(color: AppColors.recycle, width: 5.0),
            ),
          ),
          padding: const EdgeInsets.all(AppTokens.space20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header row with teal accent icon, title, running chip, spinner
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.recycle.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.eco_outlined,
                      color: AppColors.recycle,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Garden Watering',
                      style: AppText.title,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (state.gp)
                    const Padding(
                      padding: EdgeInsets.only(right: 8.0),
                      child: StatusChip(
                        status: StatusChipType.running,
                        customLabel: 'Recycle',
                      ),
                    ),
                  if (showSpinner)
                    const SizedBox(
                      key: ValueKey('garden_spinner'),
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(AppColors.recycle),
                      ),
                    ),
                ],
              ),

              const SizedBox(height: AppTokens.space12),

              // Mode segmented pill: Off | Auto | Manual
              SegmentedPill<int>(
                key: const ValueKey('garden_mode_pill'),
                value: state.gm,
                options: [
                  SegmentedPillOption(
                    value: 0,
                    label: 'Off',
                    enabled: !modeControlsLocked,
                  ),
                  SegmentedPillOption(
                    value: 1,
                    label: 'Auto',
                    enabled: !modeControlsLocked,
                  ),
                  SegmentedPillOption(
                    value: 2,
                    label: 'Manual',
                    enabled: !modeControlsLocked,
                  ),
                ],
                onChanged: modeControlsLocked ? null : onModeChanged,
              ),

              const SizedBox(height: AppTokens.space12),

              // Helper text box
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppTokens.space12),
                decoration: BoxDecoration(
                  color: AppColors.recycle.withValues(alpha: 0.10),
                  borderRadius: AppTokens.rowBorderRadius,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      isAuto
                          ? Icons.auto_awesome_rounded
                          : (isManual
                              ? Icons.touch_app_rounded
                              : Icons.power_settings_new_rounded),
                      size: 16,
                      color: AppColors.recycle,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _helperText(),
                        style: AppText.body.copyWith(fontSize: 13, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),

              // Live soil percent & waiting state when Garden is Auto
              if (isAuto) ...[
                const SizedBox(height: AppTokens.space12),
                Container(
                  key: const ValueKey('garden_auto_soil_box'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.grass_rounded,
                            size: 16,
                            color: AppColors.recycle,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _soilLabel(),
                            style: AppText.labelBold.copyWith(fontSize: 12),
                          ),
                        ],
                      ),
                      if (state.isGardenRecycleWaiting)
                        Container(
                          key: const ValueKey('garden_waiting_recycle_low'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.16),
                            borderRadius: AppTokens.pillBorderRadius,
                            border: Border.all(
                              color: AppColors.warning.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Text(
                            'waiting: Recycle low',
                            style: AppText.labelBold.copyWith(
                              color: AppColors.warning,
                              fontSize: 11,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],

              // Garden Auto timeout banner when alertCode == GARDEN_TIMEOUT
              if (state.isGardenTimeout) ...[
                const SizedBox(height: AppTokens.space12),
                Container(
                  key: const ValueKey('garden_timeout_banner'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.warning.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1.0),
                        child: Icon(
                          Icons.timer_off_outlined,
                          size: 16,
                          color: AppColors.warning,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Garden timeout - locked until soil is wet',
                          style: AppText.labelBold.copyWith(
                            color: AppColors.warning,
                            fontSize: 12,
                            height: 1.35,
                          ),
                          softWrap: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: AppTokens.space12),

              // Recycle PumpSwitch row with Garden only label and mm:ss run timer
              Opacity(
                opacity: isRecycleLocked ? 0.72 : 1.0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: state.gp
                        ? AppColors.recycle.withValues(alpha: 0.10)
                        : AppColors.surfaceMuted,
                    borderRadius: AppTokens.rowBorderRadius,
                    border: Border.all(
                      color: state.gp ? AppColors.recycle : AppColors.hairline,
                      width: state.gp ? 1.5 : 1.0,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.recycle,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.eco_outlined,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Recycle',
                                  style: AppText.labelBold.copyWith(fontSize: 14),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.recycle.withValues(alpha: 0.15),
                                    borderRadius: AppTokens.pillBorderRadius,
                                  ),
                                  child: Text(
                                    'Garden only',
                                    style: AppText.labelBold.copyWith(
                                      fontSize: 10,
                                      color: AppColors.recycle,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 8,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  recycleLevelText,
                                  style: AppText.label.copyWith(
                                    fontSize: 12,
                                    color: AppColors.inkSoft,
                                  ),
                                ),
                                Text(
                                  '$runMmSs / $maxMmSs',
                                  key: const ValueKey('garden_run_timer'),
                                  style: AppText.labelBold.copyWith(
                                    fontSize: 12,
                                    color: state.gp
                                        ? AppColors.recycle
                                        : AppColors.inkSoft,
                                  ),
                                ),
                              ],
                            ),
                            if (isRecycleLocked) ...[
                              const SizedBox(height: 4),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Padding(
                                    padding: EdgeInsets.only(top: 1.5),
                                    child: Icon(
                                      Icons.lock_rounded,
                                      size: 12,
                                      color: AppColors.warning,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      recycleLockReason,
                                      key: const ValueKey('garden_lock_reason_recycle'),
                                      style: AppText.label.copyWith(
                                        fontSize: 12,
                                        color: AppColors.warning,
                                        height: 1.3,
                                      ),
                                      softWrap: true,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      PumpSwitch(
                        key: const ValueKey('garden_recycle_switch'),
                        value: state.gp,
                        enabled: !isRecycleLocked,
                        isSending: isSendingPump,
                        lockedReason: recycleLockReason,
                        onChanged: onPumpToggled,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
