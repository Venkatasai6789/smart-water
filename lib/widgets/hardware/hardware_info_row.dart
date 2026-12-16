import 'package:flutter/material.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/app_tokens.dart';

class HardwareInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final VoidCallback? onLongPress;
  final String? actionTooltip;
  final bool isGreyed;

  const HardwareInfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.actionIcon,
    this.onAction,
    this.onLongPress,
    this.actionTooltip,
    this.isGreyed = false,
  });

  @override
  Widget build(BuildContext context) {
    final valueStyle = AppText.labelBold.copyWith(
      fontSize: 13,
      color: isGreyed ? AppColors.inkFaint : AppColors.ink,
    );

    return GestureDetector(
      onLongPress: onLongPress,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8.0),
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: AppTokens.rowBorderRadius,
        ),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Row(
                children: [
                  Icon(icon, size: 18, color: AppColors.inkSoft),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      style: AppText.bodySoft.copyWith(fontSize: 14),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 5,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      value,
                      style: valueStyle,
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (actionIcon != null) ...[
                    const SizedBox(width: 6),
                    Tooltip(
                      message: actionTooltip ?? 'Copy',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: onAction,
                        child: Padding(
                          padding: const EdgeInsets.all(6.0),
                          child: Icon(
                            actionIcon,
                            size: 16,
                            color: AppColors.inkSoft,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
