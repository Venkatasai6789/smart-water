import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../screens/control/control_state_data.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../status_chip.dart';

/// Header for the Control tab showing title, "Running together" chip,
/// Logic v2 channel subtitle, and offline/stale status note if applicable.
class ControlHeader extends StatelessWidget {
  final ControlStateData state;

  const ControlHeader({
    super.key,
    required this.state,
  });

  @override
  Widget build(BuildContext context) {
    final Color subtitleColor;
    if (state.estop) {
      subtitleColor = AppColors.danger;
    } else if (!state.online) {
      subtitleColor = AppColors.warning;
    } else if (state.anyPumpRunning) {
      subtitleColor = AppColors.primary;
    } else {
      subtitleColor = AppColors.inkSoft;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Control Center', style: AppText.display),
            if (state.runningTogether)
              const StatusChip(
                key: ValueKey('running_together_chip'),
                status: StatusChipType.running,
                customLabel: 'Running together',
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          state.subtitle,
          key: const ValueKey('control_subtitle'),
          style: AppText.bodySoft.copyWith(
            color: subtitleColor,
            fontWeight: state.estop || state.anyPumpRunning
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
        if (!state.online || state.isStale) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                !state.online
                    ? Icons.cloud_off_rounded
                    : Icons.schedule_rounded,
                size: 14,
                color: !state.online ? AppColors.danger : AppColors.warning,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  !state.online
                      ? 'Device offline • Controls locked'
                      : 'Last updated ${state.lastSeen != null ? DateFormat('HH:mm:ss').format(state.lastSeen!) : '--:--:--'}',
                  style: AppText.label.copyWith(
                    color: !state.online ? AppColors.danger : AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
