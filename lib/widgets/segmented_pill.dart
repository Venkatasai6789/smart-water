import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';

class SegmentedPillOption<T> {
  final T value;
  final String label;
  final IconData? icon;
  final bool enabled;

  const SegmentedPillOption({
    required this.value,
    required this.label,
    this.icon,
    this.enabled = true,
  });
}

class SegmentedPill<T> extends StatelessWidget {
  final List<SegmentedPillOption<T>> options;
  final T value;
  final ValueChanged<T>? onChanged;
  final double height;

  const SegmentedPill({
    super.key,
    required this.options,
    required this.value,
    this.onChanged,
    this.height = 46.0,
  });

  @override
  Widget build(BuildContext context) {
    final selectedIndex = options.indexWhere((opt) => opt.value == value);
    final count = options.length;

    return Container(
      height: height,
      padding: const EdgeInsets.all(4.0),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: AppTokens.pillBorderRadius,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final totalWidth = constraints.maxWidth;
          final itemWidth = totalWidth / count;
          final activeLeft = selectedIndex >= 0 ? selectedIndex * itemWidth : 0.0;

          return Stack(
            children: [
              // Sliding active thumb
              if (selectedIndex >= 0)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 250),
                  curve: AppTokens.curveThumb,
                  left: activeLeft,
                  top: 0,
                  bottom: 0,
                  width: itemWidth,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: AppTokens.pillBorderRadius,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.ink.withValues(alpha: 0.08),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),

              // Labels / Icons row
              Row(
                children: options.map((opt) {
                  final isSelected = opt.value == value;
                  final isEnabled = opt.enabled;

                  return Expanded(
                    child: GestureDetector(
                      onTap: isEnabled
                          ? () {
                              if (!isSelected) {
                                HapticFeedback.selectionClick();
                                onChanged?.call(opt.value);
                              }
                            }
                          : null,
                      behavior: HitTestBehavior.opaque,
                      child: Opacity(
                        opacity: isEnabled ? 1.0 : 0.4,
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (opt.icon != null) ...[
                                Icon(
                                  opt.icon,
                                  size: 16,
                                  color: isSelected ? AppColors.ink : AppColors.inkSoft,
                                ),
                                const SizedBox(width: 6),
                              ],
                              Flexible(
                                child: Text(
                                  opt.label,
                                  style: isSelected
                                      ? AppText.labelBold.copyWith(
                                          color: AppColors.ink,
                                          fontSize: 13,
                                        )
                                      : AppText.label.copyWith(
                                          color: AppColors.inkSoft,
                                          fontSize: 13,
                                        ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          );
        },
      ),
    );
  }
}
