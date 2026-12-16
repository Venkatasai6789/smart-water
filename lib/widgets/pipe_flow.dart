import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

enum PipeDirection {
  straightDown,
  angleLeftToCenter,
  angleRightToCenter,
}

class PipeFlow extends StatefulWidget {
  final Color color;
  final bool active;
  final PipeDirection direction;
  final double height;
  final double strokeWidth;

  const PipeFlow({
    super.key,
    required this.color,
    this.active = false,
    this.direction = PipeDirection.straightDown,
    this.height = 36.0,
    this.strokeWidth = 3.0,
  });

  @override
  State<PipeFlow> createState() => _PipeFlowState();
}

class _PipeFlowState extends State<PipeFlow> with SingleTickerProviderStateMixin {
  late AnimationController _flowController;

  @override
  void initState() {
    super.initState();
    _flowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    if (widget.active) {
      _flowController.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      if (_flowController.isAnimating) {
        _flowController.stop();
      }
    } else if (widget.active && !_flowController.isAnimating) {
      _flowController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant PipeFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (widget.active && !disableAnimations) {
        _flowController.repeat();
      } else {
        _flowController.stop();
        _flowController.reset();
      }
    }
  }

  @override
  void dispose() {
    _flowController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _flowController,
        builder: (context, child) {
          return CustomPaint(
            size: Size(double.infinity, widget.height),
            painter: _PipeFlowPainter(
              color: widget.active ? widget.color : AppColors.hairline,
              active: widget.active,
              direction: widget.direction,
              phase: disableAnimations ? 0.0 : _flowController.value,
              strokeWidth: widget.strokeWidth,
            ),
          );
        },
      ),
    );
  }
}

class _PipeFlowPainter extends CustomPainter {
  final Color color;
  final bool active;
  final PipeDirection direction;
  final double phase;
  final double strokeWidth;

  _PipeFlowPainter({
    required this.color,
    required this.active,
    required this.direction,
    required this.phase,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    final startX = size.width / 2;

    switch (direction) {
      case PipeDirection.straightDown:
        path.moveTo(startX, 0);
        path.lineTo(startX, size.height);
        break;
      case PipeDirection.angleLeftToCenter:
        path.moveTo(startX, 0);
        path.cubicTo(
          startX,
          size.height * 0.6,
          size.width * 0.85,
          size.height * 0.4,
          size.width * 0.85,
          size.height,
        );
        break;
      case PipeDirection.angleRightToCenter:
        path.moveTo(startX, 0);
        path.cubicTo(
          startX,
          size.height * 0.6,
          size.width * 0.15,
          size.height * 0.4,
          size.width * 0.15,
          size.height,
        );
        break;
    }

    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    if (!active) {
      // Inactive: static hairline pipe
      canvas.drawPath(path, paint);
      return;
    }

    // Active: Animated dash flow
    final metrics = path.computeMetrics().first;
    final totalLength = metrics.length;
    const dashLength = 8.0;
    const gapLength = 6.0;
    final cycleLength = dashLength + gapLength;

    final offset = phase * cycleLength;
    double current = offset;

    while (current < totalLength) {
      final start = current;
      final end = (current + dashLength).clamp(0.0, totalLength);
      if (end > start) {
        final dashPath = metrics.extractPath(start, end);
        canvas.drawPath(dashPath, paint);
      }
      current += cycleLength;
    }
  }

  @override
  bool shouldRepaint(covariant _PipeFlowPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.active != active ||
        oldDelegate.phase != phase;
  }
}
