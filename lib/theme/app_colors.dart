import 'package:flutter/material.dart';

/// Design tokens: Exact color palette for Smart Water
class AppColors {
  AppColors._();

  // Canvas and surfaces
  static const Color canvas = Color(0xFFF2F3F5); // Mist
  static const Color surface = Color(0xFFFFFFFF); // Pure White
  static const Color surfaceMuted = Color(0xFFEEF0F3); // Cloud
  static const Color hairline = Color(0xFFE4E7EC); // Line

  // Inks (Typography & Icons)
  static const Color ink = Color(0xFF0F1115); // Deep Ink
  static const Color inkSoft = Color(0xFF5A6270); // Slate
  static const Color inkFaint = Color(0xFF9AA1AE); // Fog

  // Brand and interaction
  static const Color primary = Color(0xFF2B6BFF); // Water Blue
  static const Color primaryTint = Color(0xFFE6EDFF); // Blue Mist
  static const Color periwinkle = Color(0xFFA8BEFF); // Scene Tile Active

  // Live indicator (Strictly for things running RIGHT NOW)
  static const Color live = Color(0xFFDDFB3C); // Electric Lime

  // Tank identities
  static const Color ground = Color(0xFF2B6BFF); // Deep Blue
  static const Color rain = Color(0xFF2FB8F2); // Sky
  static const Color recycle = Color(0xFF14B8A0); // Teal

  // Semantic states
  static const Color warning = Color(0xFFFF6B2C); // Ember
  static const Color danger = Color(0xFFE5372E); // Signal Red
  static const Color success = Color(0xFF1FA971); // Green

  // Gradients
  static const Color skyWashTop = Color(0xFFDCE8FF);
  static const Color skyWashBottom = Color(0xFFFFFFFF);

  /// Helper to return specific tank colour by id/name
  static Color forTank(dynamic tankId) {
    if (tankId == null) return ground;
    final key = tankId.toString().toLowerCase();
    if (key.contains('rain') || key == 'r' || key == '1' || key == '2') {
      if (key == '1') return ground;
      if (key == '2') return rain;
      if (key == '3') return recycle;
      return rain;
    }
    if (key.contains('recycle') || key == 'c' || key == '3') {
      return recycle;
    }
    return ground;
  }
}
