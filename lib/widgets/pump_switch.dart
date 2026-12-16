import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';

class PumpSwitch extends StatelessWidget {
  final bool value;
  final bool enabled;
  final bool isSending;
  final String? lockedReason;
  final ValueChanged<bool>? onChanged;

  const PumpSwitch({
    super.key,
    required this.value,
    this.enabled = true,
    this.isSending = false,
    this.lockedReason,
    this.onChanged,
  });

  void _handleTap(BuildContext context) {
    HapticFeedback.selectionClick();
    if (!enabled) {
      if (lockedReason != null && lockedReason!.isNotEmpty) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.lock_outline, color: Colors.white, size: 16),
                const SizedBox(width: 8),
                Expanded(child: Text(lockedReason!)),
              ],
            ),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            backgroundColor: AppColors.ink,
          ),
        );
      }
      return;
    }

    if (isSending) return;

    onChanged?.call(!value);
  }

  @override
  Widget build(BuildContext context) {
    const double trackWidth = 64.0;
    const double trackHeight = 36.0;
    const double thumbSize = 28.0;
    const double padding = 4.0;
    final double maxSlide = trackWidth - thumbSize - (padding * 2);

    final trackColor = value ? AppColors.primary : AppColors.surfaceMuted;
    final thumbColor = value ? Colors.white : Colors.white;
    final iconColor = value ? AppColors.primary : AppColors.inkSoft;

    return Semantics(
      toggled: value,
      enabled: enabled,
      label: 'Pump switch, ${value ? "on" : "off"}${enabled ? "" : ", locked: $lockedReason"}',
      child: GestureDetector(
        onTap: () => _handleTap(context),
        behavior: HitTestBehavior.opaque,
        child: Opacity(
          opacity: enabled ? 1.0 : 0.45,
          child: Container(
            width: trackWidth,
            height: trackHeight,
            padding: const EdgeInsets.all(padding),
            decoration: BoxDecoration(
              color: trackColor,
              borderRadius: BorderRadius.circular(trackHeight / 2),
              border: Border.all(
                color: value ? AppColors.primary : AppColors.hairline,
                width: 1,
              ),
            ),
            child: Stack(
              children: [
                AnimatedPositioned(
                  duration: AppTokens.durationFast,
                  curve: AppTokens.curveThumb,
                  left: value ? maxSlide : 0,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    width: thumbSize,
                    height: thumbSize,
                    decoration: BoxDecoration(
                      color: thumbColor,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.ink.withValues(alpha: 0.12),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Center(
                      child: isSending
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                              ),
                            )
                          : !enabled
                              ? const Icon(
                                  Icons.lock_rounded,
                                  size: 14,
                                  color: AppColors.inkFaint,
                                )
                              : Icon(
                                  Icons.power_settings_new_rounded,
                                  size: 16,
                                  color: iconColor,
                                ),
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
