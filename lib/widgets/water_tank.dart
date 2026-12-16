import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/enums.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';

enum WaterTankSize {
  compact, // Hero overview
  large, // Tank detail
}

class WaterTank extends StatefulWidget {
  final double? level; // 0.0 to 1.0, or null
  final Color color;
  final TankHealth state;
  final bool isRunning;
  final WaterTankSize size;
  final String? heroTag;
  final VoidCallback? onCalibrateTap;

  const WaterTank({
    super.key,
    required this.level,
    required this.color,
    this.state = TankHealth.ok,
    this.isRunning = false,
    this.size = WaterTankSize.compact,
    this.heroTag,
    this.onCalibrateTap,
  });

  @override
  State<WaterTank> createState() => _WaterTankState();
}

class _WaterTankState extends State<WaterTank> with SingleTickerProviderStateMixin {
  late AnimationController _waveController;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6000),
    )..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      if (_waveController.isAnimating) {
        _waveController.stop();
      }
    } else if (!_waveController.isAnimating) {
      _waveController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant WaterTank oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRunning != oldWidget.isRunning) {
      final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      final targetDuration = widget.isRunning
          ? const Duration(milliseconds: 4280) // 1.4x faster
          : const Duration(milliseconds: 6000);
      _waveController.duration = targetDuration;
      if (!disableAnimations && !_waveController.isAnimating) {
        _waveController.repeat();
      }
    }
  }

  @override
  void dispose() {
    _waveController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final isCompact = widget.size == WaterTankSize.compact;
    final width = isCompact ? 80.0 : 200.0;
    final height = isCompact ? 134.0 : 240.0;

    final isFault = widget.state == TankHealth.fault ||
        (widget.level == null && widget.state != TankHealth.uncalibrated);
    final isUncalibrated = widget.state == TankHealth.uncalibrated;

    final targetLevel = isFault || isUncalibrated
        ? 0.0
        : (widget.level ?? 0.0).clamp(0.0, 1.0);

    final waterColor = widget.state == TankHealth.low ? AppColors.warning : widget.color;

    Widget tankBody = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24.0),
        border: isUncalibrated
            ? null
            : Border.all(color: AppColors.hairline, width: 1.5),
        boxShadow: AppTokens.softShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22.5),
        child: Stack(
          children: [
            // Glass background subtle gradient
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.9),
                    AppColors.canvas.withValues(alpha: 0.6),
                  ],
                ),
              ),
            ),

            // Water Sine Waves & Bubbles
            if (!isFault && !isUncalibrated)
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: targetLevel, end: targetLevel),
                duration: disableAnimations ? Duration.zero : AppTokens.durationWaterLevel,
                curve: AppTokens.curveDefault,
                builder: (context, animatedLevel, child) {
                  return RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _waveController,
                      builder: (context, child) {
                        return CustomPaint(
                          size: Size(width, height),
                          painter: _WaterWavePainter(
                            level: animatedLevel,
                            color: waterColor,
                            wavePhase: disableAnimations ? 0.0 : _waveController.value,
                            isRunning: widget.isRunning && !disableAnimations,
                          ),
                        );
                      },
                    ),
                  );
                },
              ),

            // Fault State (null level / fault shows "--")
            if (isFault)
              Center(
                child: Text(
                  '--',
                  style: AppText.bigNumber.copyWith(
                    color: AppColors.inkFaint,
                    fontSize: isCompact ? 28 : 48,
                  ),
                ),
              ),

            // Uncalibrated State (dashed look & action)
            if (isUncalibrated)
              CustomPaint(
                size: Size(width, height),
                painter: _DashedBorderPainter(
                  color: AppColors.hairline,
                  radius: 22.0,
                ),
                child: Center(
                  child: GestureDetector(
                    onTap: widget.onCalibrateTap,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.tune_rounded, color: AppColors.inkSoft, size: 24),
                        const SizedBox(height: 4),
                        Text('Calibrate', style: AppText.labelBold.copyWith(color: AppColors.primary)),
                      ],
                    ),
                  ),
                ),
              ),

            // Glass specular reflection on the left
            Positioned(
              left: 4,
              top: 12,
              bottom: 12,
              child: Container(
                width: 3,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white.withValues(alpha: 0.8),
                      Colors.white.withValues(alpha: 0.1),
                    ],
                  ),
                ),
              ),
            ),

            // Numeric percentage label (compact shows inside/overlay, large shows big)
            if (!isFault && !isUncalibrated)
              Positioned(
                bottom: isCompact ? 8 : 16,
                left: 0,
                right: 0,
                child: Center(
                  child: _AnimatedPercentageCounter(
                    targetPercent: (targetLevel * 100).round(),
                    disableAnimations: disableAnimations,
                    style: isCompact
                        ? AppText.title.copyWith(
                            color: targetLevel > 0.35 ? Colors.white : AppColors.ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          )
                        : AppText.bigNumber.copyWith(
                            color: targetLevel > 0.4 ? Colors.white : AppColors.ink,
                          ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    final pctString = widget.level != null ? '${(widget.level! * 100).round()} percent' : 'Sensor fault';
    final stateString = widget.state == TankHealth.ok ? (widget.isRunning ? 'running' : 'idle') : widget.state.label.toLowerCase();
    final semanticLabel = 'Water tank, $pctString, $stateString';

    Widget result = Semantics(
      label: semanticLabel,
      readOnly: true,
      child: tankBody,
    );

    if (widget.heroTag != null) {
      return Hero(
        tag: widget.heroTag!,
        child: result,
      );
    }

    return result;
  }
}

/// CustomPainter rendering two sine waves and rising bubbles
class _WaterWavePainter extends CustomPainter {
  final double level;
  final Color color;
  final double wavePhase;
  final bool isRunning;

  _WaterWavePainter({
    required this.level,
    required this.color,
    required this.wavePhase,
    required this.isRunning,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (level <= 0.001) return;

    final baseWaterHeight = size.height * level;
    final surfaceY = size.height - baseWaterHeight;

    // Amplitude rules: running 6px, low 2px, idle 3px
    final double amplitude = level < 0.2 ? 2.0 : (isRunning ? 6.0 : 3.0);

    // Layer 1: Back Wave (45% opacity, offset speed 0.7x)
    final backPaint = Paint()
      ..color = color.withValues(alpha: 0.45)
      ..style = PaintingStyle.fill;

    final backPath = Path();
    backPath.moveTo(0, size.height);
    backPath.lineTo(0, surfaceY);

    final backPhase = wavePhase * 2 * math.pi * 0.7;
    for (double x = 0; x <= size.width; x += 2) {
      final y = surfaceY + math.sin((x / size.width * 2 * math.pi) + backPhase) * amplitude;
      backPath.lineTo(x, y);
    }
    backPath.lineTo(size.width, size.height);
    backPath.close();
    canvas.drawPath(backPath, backPaint);

    // Layer 2: Front Wave (90% opacity, speed 1.0x)
    final frontPaint = Paint()
      ..color = color.withValues(alpha: 0.90)
      ..style = PaintingStyle.fill;

    final frontPath = Path();
    frontPath.moveTo(0, size.height);
    frontPath.lineTo(0, surfaceY);

    final frontPhase = wavePhase * 2 * math.pi;
    for (double x = 0; x <= size.width; x += 2) {
      final y = surfaceY + math.sin((x / size.width * 2 * math.pi) + frontPhase + math.pi / 2) * amplitude;
      frontPath.lineTo(x, y);
    }
    frontPath.lineTo(size.width, size.height);
    frontPath.close();
    canvas.drawPath(frontPath, frontPaint);

    // Rising Bubbles when running
    if (isRunning) {
      final bubblePaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.65)
        ..style = PaintingStyle.fill;

      // 4 procedural rising bubbles
      final bubbleOffsets = [0.25, 0.45, 0.65, 0.80];
      final bubbleSizes = [2.5, 3.5, 2.0, 3.0];
      final bubblePhaseOffsets = [0.0, 0.35, 0.7, 0.5];

      for (int i = 0; i < 4; i++) {
        final t = (wavePhase * 2.0 + bubblePhaseOffsets[i]) % 1.0;
        final bubbleY = size.height - (t * baseWaterHeight);
        final bubbleX = size.width * bubbleOffsets[i] + math.sin(t * math.pi * 4) * 2;
        final alpha = (1.0 - t).clamp(0.0, 0.8);

        if (bubbleY > surfaceY) {
          bubblePaint.color = Colors.white.withValues(alpha: alpha);
          canvas.drawCircle(Offset(bubbleX, bubbleY), bubbleSizes[i], bubblePaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WaterWavePainter oldDelegate) {
    return oldDelegate.level != level ||
        oldDelegate.color != color ||
        oldDelegate.wavePhase != wavePhase ||
        oldDelegate.isRunning != isRunning;
  }
}

/// Dashed border painter for uncalibrated tank
class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  _DashedBorderPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(1, 1, size.width - 2, size.height - 2),
      Radius.circular(radius),
    );

    // Simplified dashed RRect drawing
    final path = Path()..addRRect(rrect);
    final metrics = path.computeMetrics().first;
    final totalLength = metrics.length;
    const dashLength = 6.0;
    const gapLength = 4.0;

    double distance = 0.0;
    while (distance < totalLength) {
      final extractLength = math.min(dashLength, totalLength - distance);
      final segment = metrics.extractPath(distance, distance + extractLength);
      canvas.drawPath(segment, paint);
      distance += dashLength + gapLength;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) => false;
}

/// Smooth numeric percentage counter interpolating over 600ms
class _AnimatedPercentageCounter extends StatelessWidget {
  final int targetPercent;
  final TextStyle style;
  final bool disableAnimations;

  const _AnimatedPercentageCounter({
    required this.targetPercent,
    required this.style,
    this.disableAnimations = false,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: targetPercent.toDouble(), end: targetPercent.toDouble()),
      duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 600),
      curve: AppTokens.curveDefault,
      builder: (context, value, child) {
        return Text('${value.round()}%', style: style);
      },
    );
  }
}
