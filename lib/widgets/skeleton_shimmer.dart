import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';

class SkeletonShimmer extends StatefulWidget {
  final double width;
  final double height;
  final BorderRadius? borderRadius;

  const SkeletonShimmer({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius,
  });

  @override
  State<SkeletonShimmer> createState() => _SkeletonShimmerState();
}

class _SkeletonShimmerState extends State<SkeletonShimmer>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    if (disableAnimations) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: widget.borderRadius ?? BorderRadius.circular(16),
        ),
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: widget.borderRadius ?? BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment(-1.0 + (_controller.value * 2.0), -0.3),
              end: Alignment(1.0 + (_controller.value * 2.0), 0.3),
              colors: [
                AppColors.surfaceMuted,
                Colors.white.withValues(alpha: 0.8),
                AppColors.surfaceMuted,
              ],
              stops: const [0.1, 0.5, 0.9],
            ),
          ),
        );
      },
    );
  }
}

class SkeletonHeroTankCard extends StatelessWidget {
  const SkeletonHeroTankCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 240,
      padding: const EdgeInsets.all(AppTokens.space20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SkeletonShimmer(width: 120, height: 20, borderRadius: BorderRadius.circular(8)),
              SkeletonShimmer(width: 80, height: 20, borderRadius: BorderRadius.circular(8)),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: List.generate(
                3,
                (_) => SkeletonShimmer(
                  width: 76,
                  height: double.infinity,
                  borderRadius: AppTokens.cardBorderRadius,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SkeletonSoilCard extends StatelessWidget {
  const SkeletonSoilCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 140,
      padding: const EdgeInsets.all(AppTokens.space20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Row(
        children: [
          SkeletonShimmer(width: 100, height: 100, borderRadius: BorderRadius.circular(50)),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SkeletonShimmer(width: 130, height: 20, borderRadius: BorderRadius.circular(6)),
                const SizedBox(height: 10),
                SkeletonShimmer(width: 80, height: 14, borderRadius: BorderRadius.circular(6)),
                const SizedBox(height: 10),
                SkeletonShimmer(width: 160, height: 14, borderRadius: BorderRadius.circular(6)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SkeletonListRows extends StatelessWidget {
  const SkeletonListRows({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(
        3,
        (_) => Padding(
          padding: const EdgeInsets.only(bottom: 12.0),
          child: SkeletonShimmer(
            width: double.infinity,
            height: 72,
            borderRadius: AppTokens.rowBorderRadius,
          ),
        ),
      ),
    );
  }
}
