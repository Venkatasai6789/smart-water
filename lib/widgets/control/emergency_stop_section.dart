import 'package:flutter/material.dart';
import '../../screens/control/control_state_data.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/app_tokens.dart';
import '../slide_to_confirm.dart';

/// Red Emergency Stop latched banner with a "Release emergency stop" button.
class EmergencyStopBanner extends StatelessWidget {
  final bool isSendingEstop;
  final bool online;
  final VoidCallback onRelease;

  const EmergencyStopBanner({
    super.key,
    required this.isSendingEstop,
    required this.online,
    required this.onRelease,
  });

  @override
  Widget build(BuildContext context) {
    final bool canRelease = online && !isSendingEstop;

    return Container(
      key: const ValueKey('estop_red_banner'),
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space16),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.danger.withValues(alpha: 0.45),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: AppColors.danger,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Emergency stop active. All pumps are physically disconnected. Releasing leaves both channels Off.',
                  style: AppText.labelBold.copyWith(
                    color: AppColors.danger,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const ValueKey('release_estop_button'),
              onPressed: canRelease ? onRelease : null,
              icon: isSendingEstop
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : const Icon(Icons.lock_open_rounded, size: 18),
              label: const Text('Release emergency stop'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
                disabledBackgroundColor: AppColors.danger.withValues(alpha: 0.4),
                disabledForegroundColor: Colors.white70,
                shape: RoundedRectangleBorder(
                  borderRadius: AppTokens.pillBorderRadius,
                ),
                minimumSize: const Size(double.infinity, 44),
                elevation: 0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Stop Pump button (for running manual pumps) and bottom Slide to emergency stop.
class ControlBottomActions extends StatelessWidget {
  final ControlStateData state;
  final bool isSendingStopPump;
  final bool isSendingEstop;
  final VoidCallback onStopPump;
  final VoidCallback onEstopConfirmed;

  const ControlBottomActions({
    super.key,
    required this.state,
    required this.isSendingStopPump,
    required this.isSendingEstop,
    required this.onStopPump,
    required this.onEstopConfirmed,
  });

  @override
  Widget build(BuildContext context) {
    final bool canStopManual = state.hasManualPumpRunning && !isSendingStopPump;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Stop Pump button: enabled only when a manual pump runs
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            key: const ValueKey('stop_pump_button'),
            onPressed: canStopManual ? onStopPump : null,
            icon: isSendingStopPump
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : const Icon(Icons.stop_rounded, size: 18),
            label: const Text('Stop Pump'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.ink,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.surfaceMuted,
              disabledForegroundColor: AppColors.inkFaint,
              shape: RoundedRectangleBorder(
                borderRadius: AppTokens.pillBorderRadius,
              ),
              minimumSize: const Size(double.infinity, 48),
              elevation: 0,
            ),
          ),
        ),

        if (!state.estop) ...[
          const SizedBox(height: AppTokens.space20),
          IgnorePointer(
            ignoring: !state.online || isSendingEstop,
            child: Opacity(
              opacity: state.online ? 1.0 : 0.45,
              child: Stack(
                alignment: Alignment.centerRight,
                children: [
                  SlideToConfirm(
                    key: const ValueKey('estop_slide'),
                    label: 'Slide to emergency stop',
                    color: AppColors.danger,
                    thumbIcon: Icons.keyboard_double_arrow_right_rounded,
                    onConfirmed: onEstopConfirmed,
                  ),
                  if (isSendingEstop)
                    const Padding(
                      padding: EdgeInsets.only(right: 18),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(AppColors.danger),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
