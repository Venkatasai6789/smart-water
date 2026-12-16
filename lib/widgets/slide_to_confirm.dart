import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';

class SlideToConfirm extends StatefulWidget {
  final String label;
  final VoidCallback onConfirmed;
  final Color color;
  final double height;
  final IconData thumbIcon;

  const SlideToConfirm({
    super.key,
    required this.label,
    required this.onConfirmed,
    this.color = AppColors.danger,
    this.height = 56.0,
    this.thumbIcon = Icons.keyboard_double_arrow_right_rounded,
  });

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm> with SingleTickerProviderStateMixin {
  double _dragPosition = 0.0;
  late AnimationController _springController;
  late Animation<double> _springAnimation;

  @override
  void initState() {
    super.initState();
    _springController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
  }

  @override
  void dispose() {
    _springController.dispose();
    super.dispose();
  }

  void _springBack(double from) {
    _springAnimation = Tween<double>(begin: from, end: 0.0).animate(
      CurvedAnimation(parent: _springController, curve: AppTokens.curveThumb),
    )..addListener(() {
        setState(() {
          _dragPosition = _springAnimation.value;
        });
      });
    _springController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    const double padding = 4.0;
    final thumbSize = widget.height - (padding * 2);

    return Semantics(
      label: widget.label,
      slider: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        final maxDrag = totalWidth - thumbSize - (padding * 2);

        return Container(
          width: totalWidth,
          height: widget.height,
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(widget.height / 2),
            border: Border.all(color: AppColors.hairline, width: 1.0),
            boxShadow: AppTokens.softShadow,
          ),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              // Colored drag fill
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: _dragPosition + thumbSize + padding,
                child: Container(
                  decoration: BoxDecoration(
                    color: widget.color.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(widget.height / 2),
                  ),
                ),
              ),

              // Center text & subtle arrows
              Center(
                child: Opacity(
                  opacity: (1.0 - (_dragPosition / maxDrag * 1.5)).clamp(0.0, 1.0),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 48.0),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.label,
                            style: AppText.labelBold.copyWith(
                              color: AppColors.ink,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: widget.color,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Draggable circular thumb
              Positioned(
                left: padding + _dragPosition,
                top: padding,
                child: GestureDetector(
                  onHorizontalDragUpdate: (details) {
                    if (_springController.isAnimating) _springController.stop();
                    setState(() {
                      _dragPosition = (_dragPosition + details.primaryDelta!).clamp(0.0, maxDrag);
                    });
                  },
                  onHorizontalDragEnd: (details) {
                    final progress = _dragPosition / maxDrag;
                    if (progress >= 0.88) {
                      // Confirmed!
                      HapticFeedback.heavyImpact();
                      setState(() => _dragPosition = 0.0);
                      widget.onConfirmed();
                    } else {
                      // Spring back
                      _springBack(_dragPosition);
                    }
                  },
                  child: Container(
                    width: thumbSize,
                    height: thumbSize,
                    decoration: BoxDecoration(
                      color: widget.color,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: widget.color.withValues(alpha: 0.4),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Icon(
                        widget.thumbIcon,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
    );
  }
}
