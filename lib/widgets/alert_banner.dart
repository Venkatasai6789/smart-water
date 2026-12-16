import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';

enum AlertSeverity {
  info,
  warning,
  danger,
}

class AlertBanner extends StatelessWidget {
  final AlertSeverity severity;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onDismiss;
  final bool visible;

  const AlertBanner({
    super.key,
    required this.severity,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
    this.visible = true,
  });

  @override
  Widget build(BuildContext context) {
    Color bgColor;
    Color borderColor;
    Color iconColor;
    IconData icon;

    switch (severity) {
      case AlertSeverity.info:
        bgColor = AppColors.primaryTint;
        borderColor = AppColors.primary.withValues(alpha: 0.3);
        iconColor = AppColors.primary;
        icon = Icons.info_outline_rounded;
        break;
      case AlertSeverity.warning:
        bgColor = const Color(0xFFFFF4EC);
        borderColor = AppColors.warning.withValues(alpha: 0.4);
        iconColor = AppColors.warning;
        icon = Icons.warning_amber_rounded;
        break;
      case AlertSeverity.danger:
        bgColor = const Color(0xFFFFECEB);
        borderColor = AppColors.danger.withValues(alpha: 0.4);
        iconColor = AppColors.danger;
        icon = Icons.error_outline_rounded;
        break;
    }

    return AnimatedCrossFade(
      firstChild: Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 6.0),
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(16.0),
          border: Border.all(color: borderColor, width: 1.0),
        ),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: AppText.labelBold.copyWith(
                  color: AppColors.ink,
                  fontSize: 13,
                ),
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: onAction,
                child: Text(
                  actionLabel!,
                  style: AppText.labelBold.copyWith(
                    color: iconColor,
                    fontSize: 12,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
            if (onDismiss != null) ...[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: onDismiss,
                child: const Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: AppColors.inkSoft,
                ),
              ),
            ],
          ],
        ),
      ),
      secondChild: const SizedBox.shrink(),
      crossFadeState: visible ? CrossFadeState.showFirst : CrossFadeState.showSecond,
      duration: AppTokens.durationBase,
    );
  }
}
