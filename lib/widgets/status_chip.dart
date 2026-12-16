import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';

enum StatusChipType {
  running,
  idle,
  low,
  fault,
  uncalibrated,
}

class StatusChip extends StatefulWidget {
  final StatusChipType status;
  final String? customLabel;

  const StatusChip({
    super.key,
    required this.status,
    this.customLabel,
  });

  @override
  State<StatusChip> createState() => _StatusChipState();
}

class _StatusChipState extends State<StatusChip> with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    if (widget.status == StatusChipType.running) {
      _pulseController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant StatusChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.status == StatusChipType.running) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat();
      }
    } else {
      _pulseController.stop();
      _pulseController.reset();
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations && _pulseController.isAnimating) {
      _pulseController.stop();
    }

    Color bgColor;
    Color textColor;
    Border? border;
    String defaultLabel;

    switch (widget.status) {
      case StatusChipType.running:
        bgColor = AppColors.live;
        textColor = AppColors.ink;
        defaultLabel = 'RUNNING';
        break;
      case StatusChipType.idle:
        bgColor = AppColors.surfaceMuted;
        textColor = AppColors.inkSoft;
        defaultLabel = 'IDLE';
        break;
      case StatusChipType.low:
        bgColor = AppColors.warning;
        textColor = AppColors.ink;
        defaultLabel = 'LOW';
        break;
      case StatusChipType.fault:
        bgColor = Colors.transparent;
        textColor = AppColors.inkFaint;
        border = Border.all(color: AppColors.inkFaint, width: 1.5);
        defaultLabel = 'FAULT';
        break;
      case StatusChipType.uncalibrated:
        bgColor = Colors.transparent;
        textColor = AppColors.inkSoft;
        border = Border.all(color: AppColors.hairline, width: 1.5);
        defaultLabel = 'NOT CALIBRATED';
        break;
    }

    final displayText = widget.customLabel ?? defaultLabel;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: AppTokens.pillBorderRadius,
        border: border,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.status == StatusChipType.running) ...[
            _buildPulsingDot(disableAnimations),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              displayText,
              style: AppText.labelBold.copyWith(
                color: textColor,
                fontSize: 11,
                letterSpacing: 0.3,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPulsingDot(bool disableAnimations) {
    if (disableAnimations) {
      return Container(
        width: 8,
        height: 8,
        decoration: const BoxDecoration(
          color: AppColors.ink,
          shape: BoxShape.circle,
        ),
      );
    }

    return AnimatedBuilder(
      animation: _pulseController,
      builder: (context, child) {
        final progress = _pulseController.value;
        final scale = 1.0 + (0.8 * progress);
        final ringOpacity = (1.0 - progress).clamp(0.0, 1.0);

        return SizedBox(
          width: 12,
          height: 12,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Fading expanding ring
              Transform.scale(
                scale: scale,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.ink.withValues(alpha: ringOpacity * 0.6),
                      width: 1.2,
                    ),
                  ),
                ),
              ),
              // Center solid dot
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: AppColors.ink,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
