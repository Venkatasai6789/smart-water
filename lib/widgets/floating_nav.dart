import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';

class FloatingNavItem {
  final IconData icon;
  final String label;

  const FloatingNavItem({
    required this.icon,
    required this.label,
  });
}

class FloatingNav extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<FloatingNavItem> items;

  const FloatingNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    const double barHeight = 64.0;
    const double activeCircleSize = 50.0;
    const double padding = 7.0;

    return Container(
      height: barHeight,
      margin: const EdgeInsets.symmetric(horizontal: 24.0),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(barHeight / 2),
        boxShadow: [
          BoxShadow(
            color: AppColors.ink.withValues(alpha: 0.25),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final totalWidth = constraints.maxWidth;
          final tabWidth = totalWidth / items.length;
          final activeOffset = (currentIndex * tabWidth) + ((tabWidth - activeCircleSize) / 2);

          return Stack(
            alignment: Alignment.centerLeft,
            children: [
              // Sliding detached circular active indicator
              AnimatedPositioned(
                duration: const Duration(milliseconds: 350),
                curve: AppTokens.curveDefault,
                left: activeOffset,
                top: padding,
                child: Container(
                  width: activeCircleSize,
                  height: activeCircleSize,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.45),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                ),
              ),

              // Tab touch targets and icons
              Row(
                children: List.generate(items.length, (index) {
                  final isSelected = index == currentIndex;
                  final item = items[index];

                  return Expanded(
                    child: GestureDetector(
                      onTap: () {
                        if (index != currentIndex) {
                          HapticFeedback.selectionClick();
                          onTap(index);
                        }
                      },
                      behavior: HitTestBehavior.opaque,
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: isSelected
                              ? Row(
                                  key: ValueKey('active_$index'),
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(item.icon, color: Colors.white, size: 20),
                                  ],
                                )
                              : Icon(
                                  item.icon,
                                  key: ValueKey('inactive_$index'),
                                  color: AppColors.inkFaint,
                                  size: 20,
                                ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }
}
