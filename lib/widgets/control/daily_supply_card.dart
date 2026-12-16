import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/device_state.dart';
import '../../screens/control/control_state_data.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/app_tokens.dart';
import '../segmented_pill.dart';
import '../status_chip.dart';

/// DAILY SUPPLY channel card (blue accent) per Logic v2.
class DailySupplyCard extends StatelessWidget {
  final ControlStateData state;
  final bool isSendingMode;
  final bool isSendingTank;
  final int? pendingTank;
  final String? switchingMessage;
  final ValueChanged<int> onModeChanged;
  final ValueChanged<int> onTankSelected;

  const DailySupplyCard({
    super.key,
    required this.state,
    required this.isSendingMode,
    required this.isSendingTank,
    this.pendingTank,
    this.switchingMessage,
    required this.onModeChanged,
    required this.onTankSelected,
  });

  String _helperText() {
    switch (state.dm) {
      case 1:
        return 'Ground first. Rain takes over when Ground drops below ${state.cfg.low}%.';
      case 2:
        return 'Pick Ground or Rain. Only one runs at a time.';
      case 0:
      default:
        return 'Daily supply is off. Ground and Rain pumps are stopped.';
    }
  }

  void _showLockedReason(BuildContext context, String reason) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.lock_outline_rounded, color: Colors.white, size: 16),
            const SizedBox(width: 8),
            Expanded(child: Text(reason)),
          ],
        ),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        backgroundColor: AppColors.ink,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool modeControlsLocked = state.estop || !state.online || isSendingMode;
    final bool isAuto = state.dm == 1;
    final bool isManual = state.dm == 2;
    final bool showSpinner = isSendingMode || isSendingTank;

    return Container(
      key: const ValueKey('daily_supply_card'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        border: Border.all(
          color: AppColors.ground.withValues(alpha: 0.25),
          width: 1.5,
        ),
        boxShadow: AppTokens.softShadow,
      ),
      child: ClipRRect(
        borderRadius: AppTokens.cardBorderRadius,
        child: Container(
          decoration: const BoxDecoration(
            border: Border(
              left: BorderSide(color: AppColors.ground, width: 5.0),
            ),
          ),
          padding: const EdgeInsets.all(AppTokens.space20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header row with blue accent icon, title, running chip / spinner
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.primaryTint,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.water_drop_rounded,
                      color: AppColors.ground,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Daily Supply',
                      style: AppText.title,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (state.ds != 0)
                    Padding(
                      padding: const EdgeInsets.only(right: 8.0),
                      child: StatusChip(
                        status: StatusChipType.running,
                        customLabel: state.ds == 1 ? 'Ground' : 'Rain',
                      ),
                    ),
                  if (showSpinner)
                    const SizedBox(
                      key: ValueKey('daily_spinner'),
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(AppColors.ground),
                      ),
                    ),
                ],
              ),

              const SizedBox(height: AppTokens.space12),

              // Mode segmented pill: Off | Auto | Manual
              SegmentedPill<int>(
                key: const ValueKey('daily_mode_pill'),
                value: state.dm,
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
                  color: AppColors.primaryTint.withValues(alpha: 0.45),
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
                      color: AppColors.ground,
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

              // Auto lock strip: ONLY on Daily Supply card and ONLY when dm == 1
              if (state.dm == 1) ...[
                const SizedBox(height: AppTokens.space12),
                Container(
                  key: const ValueKey('daily_auto_lock_strip'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.lock_rounded, size: 16, color: AppColors.inkSoft),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Auto is ON. Manual switches are locked.',
                          style: AppText.labelBold.copyWith(
                            color: AppColors.inkSoft,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Handover status banner when switching Ground <-> Rain
              if (switchingMessage != null && switchingMessage!.isNotEmpty) ...[
                const SizedBox(height: AppTokens.space12),
                Container(
                  key: const ValueKey('daily_switching_banner'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.primaryTint,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.ground.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(AppColors.ground),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          switchingMessage!,
                          style: AppText.labelBold.copyWith(
                            color: AppColors.ground,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: AppTokens.space12),

              // Radio-style manual tank buttons: Ground | Rain
              Opacity(
                opacity: isManual && !state.estop && state.online ? 1.0 : 0.72,
                child: Column(
                  children: [
                    _buildTankRadioRow(
                      context: context,
                      tank: TankId.ground,
                      tankValue: 1,
                      color: AppColors.ground,
                      icon: Icons.water,
                    ),
                    const SizedBox(height: 10),
                    _buildTankRadioRow(
                      context: context,
                      tank: TankId.rain,
                      tankValue: 2,
                      color: AppColors.rain,
                      icon: Icons.cloud_outlined,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTankRadioRow({
    required BuildContext context,
    required TankId tank,
    required int tankValue,
    required Color color,
    required IconData icon,
  }) {
    final String? lockReason = state.lockReason(tank);
    final bool isLocked = lockReason != null;
    final bool isRunning = state.ds == tankValue;
    final bool isSelectedTarget = state.dt == tankValue;
    final bool isSelected = isRunning || isSelectedTarget;
    final int? level = state.levelForTank(tank);
    final TankHealth health = state.healthForTank(tank);

    final String statusText;
    if (level == null || health == TankHealth.fault) {
      statusText = 'FAULT';
    } else {
      statusText = '$level% • ${health.label}';
    }

    return Semantics(
      button: true,
      selected: isSelected,
      enabled: !isLocked,
      label: '${tank.displayName} tank radio button',
      child: Material(
        color: isSelected
            ? color.withValues(alpha: 0.10)
            : AppColors.surfaceMuted,
        borderRadius: AppTokens.rowBorderRadius,
        child: InkWell(
          key: ValueKey('daily_tank_${tank.name}'),
          borderRadius: AppTokens.rowBorderRadius,
          onTap: () {
            HapticFeedback.selectionClick();
            if (isLocked) {
              _showLockedReason(context, lockReason);
              return;
            }
            if (isSendingTank) return;
            // Tapping an already selected/running tank turns it off (0);
            // tapping the other tank switches to it.
            final nextTarget = isSelected ? 0 : tankValue;
            onTankSelected(nextTarget);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: AppTokens.rowBorderRadius,
              border: Border.all(
                color: isSelected
                    ? color
                    : AppColors.hairline,
                width: isSelected ? 1.5 : 1.0,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Radio indicator
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isLocked
                          ? AppColors.inkFaint
                          : (isSelected ? color : AppColors.inkSoft),
                      width: 2,
                    ),
                    color: Colors.transparent,
                  ),
                  child: isSelected
                      ? Center(
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: color,
                            ),
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 12),

                // Tank icon
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                    child: Icon(icon, color: Colors.white, size: 18),
                  ),
                ),
                const SizedBox(width: 12),

                // Label + level + full wrapped lockReason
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
                            tank.displayName,
                            style: AppText.labelBold.copyWith(fontSize: 14),
                          ),
                          Text(
                            statusText,
                            style: AppText.label.copyWith(
                              fontSize: 12,
                              color: AppColors.inkSoft,
                            ),
                          ),
                        ],
                      ),
                      if (isLocked) ...[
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
                                lockReason,
                                key: ValueKey('daily_lock_reason_${tank.name}'),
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

                // Running / Selected / Spinner indicator
                if (isSendingTank && pendingTank == tankValue)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                    ),
                  )
                else if (isRunning)
                  const StatusChip(
                    status: StatusChipType.running,
                    customLabel: 'ON',
                  )
                else if (isSelectedTarget)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: AppTokens.pillBorderRadius,
                    ),
                    child: Text(
                      'SELECTED',
                      style: AppText.labelBold.copyWith(
                        fontSize: 10,
                        color: color,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
