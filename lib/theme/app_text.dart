import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_colors.dart';

/// Typography definitions using Plus Jakarta Sans with tabular figures
class AppText {
  AppText._();

  static final TextStyle display = GoogleFonts.plusJakartaSans(
    fontSize: 34,
    fontWeight: FontWeight.w800,
    height: 1.05,
    color: AppColors.ink,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  static final TextStyle bigNumber = GoogleFonts.plusJakartaSans(
    fontSize: 48,
    fontWeight: FontWeight.w800,
    height: 1.1,
    color: AppColors.ink,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  static final TextStyle title = GoogleFonts.plusJakartaSans(
    fontSize: 20,
    fontWeight: FontWeight.w700,
    height: 1.25,
    color: AppColors.ink,
  );

  static final TextStyle body = GoogleFonts.plusJakartaSans(
    fontSize: 15,
    fontWeight: FontWeight.w500,
    height: 1.4,
    color: AppColors.ink,
  );

  static final TextStyle bodySoft = GoogleFonts.plusJakartaSans(
    fontSize: 15,
    fontWeight: FontWeight.w500,
    height: 1.4,
    color: AppColors.inkSoft,
  );

  static final TextStyle label = GoogleFonts.plusJakartaSans(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.2,
    color: AppColors.inkSoft,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  static final TextStyle labelBold = GoogleFonts.plusJakartaSans(
    fontSize: 12,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.2,
    color: AppColors.ink,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}
