import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';

class TickGauge extends StatelessWidget {
  final int value; // 0..100 or -1 for unknown
  final int dryThreshold; // default 35
  final int wetThreshold; // default 55
  final String label;
  final String? statusText;
  final double size;

  const TickGauge({
    super.key,
    required this.value,
    this.dryThreshold = 35,
    this.wetThreshold = 55,
    this.label = 'Soil moisture',
    this.statusText,
    this.size = 220.0,
  });

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final isUnknown = value < 0;
    final targetVal = isUnknown ? 0.0 : value.clamp(0, 100).toDouble();

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: targetVal, end: targetVal),
        duration: disableAnimations ? Duration.zero : AppTokens.durationGauge,
        curve: AppTokens.curveGauge,
        builder: (context, animatedValue, child) {
          return SizedBox(
            width: size,
            height: size * 0.65,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                CustomPaint(
                  size: Size(size, size * 0.65),
                  painter: _TickGaugePainter(
                    percent: isUnknown ? 0.0 : animatedValue / 100.0,
                    dryPercent: dryThreshold / 100.0,
                    wetPercent: wetThreshold / 100.0,
                    isUnknown: isUnknown,
                  ),
                ),
                Positioned(
                  bottom: 0,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isUnknown)
                        Text(
                          '--',
                          style: AppText.bigNumber.copyWith(color: AppColors.inkFaint),
                        )
                      else
                        Text(
                          '${animatedValue.round()}%',
                          style: AppText.bigNumber,
                        ),
                      Text(
                        statusText ?? label,
                        style: AppText.label.copyWith(
                          color: isUnknown ? AppColors.inkFaint : AppColors.inkSoft,
                        ),
                      ),
                    ],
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

class _TickGaugePainter extends CustomPainter {
  final double percent;
  final double dryPercent;
  final double wetPercent;
  final bool isUnknown;

  static const int totalTicks = 48;
  static const double startAngle = math.pi; // 180 degrees (left)
  static const double sweepAngle = math.pi; // 180 degrees sweep to right

  _TickGaugePainter({
    required this.percent,
    required this.dryPercent,
    required this.wetPercent,
    required this.isUnknown,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.95);
    final radius = size.width * 0.44;

    final activePaint = Paint()
      ..color = AppColors.primary
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    final inactivePaint = Paint()
      ..color = AppColors.hairline
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    final thresholdPaint = Paint()
      ..color = AppColors.warning
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    final dryTickIndex = (dryPercent.clamp(0.0, 1.0) * (totalTicks - 1)).round();
    final wetTickIndex = (wetPercent.clamp(0.0, 1.0) * (totalTicks - 1)).round();

    // Draw radial tick marks
    for (int i = 0; i < totalTicks; i++) {
      final t = i / (totalTicks - 1);
      final angle = startAngle + (t * sweepAngle);

      final isActive = !isUnknown && t <= percent;
      final isDryMarker = i == dryTickIndex;
      final isWetMarker = i == wetTickIndex;

      double tickLen = 8.0;
      Paint paintToUse = isActive ? activePaint : inactivePaint;

      if (isDryMarker || isWetMarker) {
        tickLen = 13.0;
        paintToUse = thresholdPaint;
      }

      final innerR = radius - tickLen;
      final outerR = radius;

      final p1 = Offset(
        center.dx + innerR * math.cos(angle),
        center.dy + innerR * math.sin(angle),
      );
      final p2 = Offset(
        center.dx + outerR * math.cos(angle),
        center.dy + outerR * math.sin(angle),
      );

      canvas.drawLine(p1, p2, paintToUse);
    }

    // Draw active needle dot marker if known
    if (!isUnknown && percent > 0.0) {
      final activeAngle = startAngle + (percent * sweepAngle);
      final markerRadius = radius + 6;
      final markerCenter = Offset(
        center.dx + markerRadius * math.cos(activeAngle),
        center.dy + markerRadius * math.sin(activeAngle),
      );

      final dotPaint = Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.fill;

      canvas.drawCircle(markerCenter, 4.0, dotPaint);

      final ringPaint = Paint()
        ..color = AppColors.primaryTint
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;
      canvas.drawCircle(markerCenter, 6.5, ringPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TickGaugePainter oldDelegate) {
    return oldDelegate.percent != percent ||
        oldDelegate.dryPercent != dryPercent ||
        oldDelegate.wetPercent != wetPercent ||
        oldDelegate.isUnknown != isUnknown;
  }
}
