import 'package:flutter/material.dart';

/// Spatial, depth, shape and motion tokens
class AppTokens {
  AppTokens._();

  // Spacing scale
  static const double space4 = 4.0;
  static const double space8 = 8.0;
  static const double space12 = 12.0;
  static const double space16 = 16.0;
  static const double space20 = 20.0;
  static const double space24 = 24.0;
  static const double space32 = 32.0;

  // Screen layout
  static const double screenPadding = 20.0;
  static const double minTapTarget = 48.0;

  // Radii
  static const double radiusCard = 28.0;
  static const double radiusRow = 20.0;
  static const double radiusPill = 999.0;

  static final BorderRadius cardBorderRadius = BorderRadius.circular(radiusCard);
  static final BorderRadius rowBorderRadius = BorderRadius.circular(radiusRow);
  static final BorderRadius pillBorderRadius = BorderRadius.circular(radiusPill);

  // Soft Ambient Shadow: Ink at 6% opacity, blur 24, offset y 8
  static const List<BoxShadow> softShadow = [
    BoxShadow(
      color: Color(0x0F0F1115), // 6% of #0F1115
      blurRadius: 24.0,
      offset: Offset(0, 8),
      spreadRadius: 0,
    ),
  ];

  // Animation Durations
  static const Duration durationFast = Duration(milliseconds: 150);
  static const Duration durationBase = Duration(milliseconds: 300);
  static const Duration durationSlow = Duration(milliseconds: 600);

  // Extended durations for specific components
  static const Duration durationHero = Duration(milliseconds: 450);
  static const Duration durationGauge = Duration(milliseconds: 800);
  static const Duration durationWaterLevel = Duration(milliseconds: 900);

  // Curves
  static const Curve curveDefault = Curves.easeOutCubic;
  static const Curve curveThumb = Curves.easeOutBack;
  static const Curve curveGauge = Curves.easeOutQuart;
}
