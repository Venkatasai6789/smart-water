import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';

class QuickActionTile extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool active;
  final bool isSending;
  final bool enabled;
  final String? disabledReason;
  final VoidCallback? onTap;

  const QuickActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.active = false,
    this.isSending = false,
    this.enabled = true,
    this.disabledReason,
    this.onTap,
  });

  @override
  State<QuickActionTile> createState() => _QuickActionTileState();
}

class _QuickActionTileState extends State<QuickActionTile> {
  bool _isPressed = false;

  void _showDisabledReason(BuildContext context) {
    final reason = widget.disabledReason;
    if (reason == null || reason.isEmpty) return;
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.lock_outline, color: Colors.white, size: 16),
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.enabled && !widget.isSending
          ? (_) => setState(() => _isPressed = true)
          : null,
      onTapUp: widget.enabled && !widget.isSending
          ? (_) {
              setState(() => _isPressed = false);
              HapticFeedback.selectionClick();
              widget.onTap?.call();
            }
          : (!widget.enabled && !widget.isSending
              ? (_) => _showDisabledReason(context)
              : null),
      onTapCancel: () => setState(() => _isPressed = false),
      child: AnimatedScale(
        scale: _isPressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOutCubic,
        child: Opacity(
          opacity: widget.enabled ? 1.0 : 0.45,
          child: Container(
            width: 140.0,
            height: 140.0,
            padding: const EdgeInsets.all(AppTokens.space16),
            decoration: BoxDecoration(
              color: widget.active ? AppColors.periwinkle : AppColors.surface,
              borderRadius: BorderRadius.circular(24.0),
              border: Border.all(
                color: widget.active ? AppColors.primary.withValues(alpha: 0.3) : AppColors.hairline,
                width: 1.0,
              ),
              boxShadow: AppTokens.softShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Top row: badge + 2 dots
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: widget.active ? Colors.white : AppColors.surfaceMuted,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: widget.isSending
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                                ),
                              )
                            : Icon(
                                widget.icon,
                                size: 18,
                                color: widget.active ? AppColors.primary : AppColors.ink,
                              ),
                      ),
                    ),
                    Row(
                      children: [
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            color: widget.active ? AppColors.ink : AppColors.inkFaint,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            color: widget.active ? AppColors.ink : AppColors.inkFaint,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                // Bottom row: Title + Subtitle
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: AppText.labelBold.copyWith(
                        fontSize: 14,
                        color: AppColors.ink,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      style: AppText.label.copyWith(
                        fontSize: 11,
                        color: widget.active ? AppColors.ink.withValues(alpha: 0.7) : AppColors.inkSoft,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
