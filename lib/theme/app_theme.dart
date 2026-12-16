import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_colors.dart';
import 'app_text.dart';
import 'app_tokens.dart';

/// Custom transition: 300ms fade + 8px upward slide
class SlideUpFadePageTransitionsBuilder extends PageTransitionsBuilder {
  const SlideUpFadePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curvedAnimation = CurvedAnimation(
      parent: animation,
      curve: AppTokens.curveDefault,
    );

    return FadeTransition(
      opacity: curvedAnimation,
      child: AnimatedBuilder(
        animation: curvedAnimation,
        builder: (context, child) {
          final dy = (1.0 - curvedAnimation.value) * 8.0;
          return Transform.translate(
            offset: Offset(0, dy),
            child: child,
          );
        },
        child: child,
      ),
    );
  }
}

/// AppTheme light ThemeData wiring all tokens cleanly
class AppTheme {
  AppTheme._();

  static ThemeData get lightTheme {
    final baseTypography = GoogleFonts.plusJakartaSansTextTheme();

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.canvas,
      canvasColor: AppColors.canvas,
      primaryColor: AppColors.primary,
      colorScheme: const ColorScheme(
        brightness: Brightness.light,
        primary: AppColors.primary,
        onPrimary: AppColors.surface,
        secondary: AppColors.live,
        onSecondary: AppColors.ink,
        error: AppColors.danger,
        onError: AppColors.surface,
        surface: AppColors.surface,
        onSurface: AppColors.ink,
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppTokens.cardBorderRadius,
        ),
        margin: EdgeInsets.zero,
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.hairline,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.canvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: AppText.title,
        centerTitle: false,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: SlideUpFadePageTransitionsBuilder(),
          TargetPlatform.iOS: SlideUpFadePageTransitionsBuilder(),
          TargetPlatform.windows: SlideUpFadePageTransitionsBuilder(),
          TargetPlatform.macOS: SlideUpFadePageTransitionsBuilder(),
          TargetPlatform.linux: SlideUpFadePageTransitionsBuilder(),
        },
      ),
      textTheme: baseTypography.copyWith(
        displayLarge: AppText.display,
        headlineMedium: AppText.title,
        bodyLarge: AppText.body,
        bodyMedium: AppText.bodySoft,
        labelSmall: AppText.label,
      ),
    );
  }
}
