import 'package:flutter/material.dart';

class AppTheme {
  // Professional Dark Slate & Precision Mapping Palette
  static const Color darkBackground = Color(0xFF090D16);
  static const Color surfaceDark = Color(0xFF111827);
  static const Color surfaceElevated = Color(0xFF162033);
  static const Color surfaceGlass = Color(0xE6101726);
  static const Color surfaceBorder = Color(0xFF25324B);
  static const Color hairlineBorder = Color(0x1FFFFFFF);

  static const Color neonGreen = Color(0xFF10B981); // Crisp Emerald
  static const Color cyberBlue = Color(0xFF38BDF8); // Clean Sky Azure
  static const Color primaryBlue = Color(0xFF3B82F6); // Google-grade Action Blue
  static const Color neonAmber = Color(0xFFF59E0B); // Refined Amber
  static const Color signalRed = Color(0xFFEF4444); // Alert Coral Red
  static const Color hudTextWhite = Color(0xFFF8FAFC);
  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFFCBD5E1);
  static const Color textMuted = Color(0xFF94A3B8);
  static const Color deepPurpleAccent = Color(0xFF8B5CF6); // Indigo-Violet AI

  static const List<String> systemFontFallbacks = [
    'Segoe UI',
    'Roboto',
    'Inter',
    'Noto Sans',
    'sans-serif',
  ];

  static ThemeData get darkTheme {
    final baseTheme = ThemeData.dark();
    return baseTheme.copyWith(
      scaffoldBackgroundColor: darkBackground,
      primaryColor: primaryBlue,
      colorScheme: const ColorScheme.dark(
        primary: primaryBlue,
        secondary: neonGreen,
        surface: surfaceDark,
        error: signalRed,
      ),
      textTheme: baseTheme.textTheme.apply(
        bodyColor: hudTextWhite,
        displayColor: hudTextWhite,
        fontFamilyFallback: systemFontFallbacks,
      ),
      cardTheme: CardThemeData(
        color: surfaceGlass,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: surfaceBorder, width: 1.0),
        ),
      ),
    );
  }

  /// Sleek, authoritative glassmorphic surface (no amateur heavy neon borders).
  static BoxDecoration glassCardDecoration({
    Color glowColor = cyberBlue,
    double opacity = 0.92,
    double borderRadius = 16.0,
    bool showGlow = false,
  }) {
    return BoxDecoration(
      color: const Color(0xFF0E1523).withValues(alpha: opacity),
      borderRadius: BorderRadius.circular(borderRadius),
      border: Border.all(
        color: showGlow
            ? glowColor.withValues(alpha: 0.52)
            : Colors.white.withValues(alpha: 0.11),
        width: showGlow ? 1.25 : 1.0,
      ),
      boxShadow: [
        if (showGlow)
          BoxShadow(
            color: glowColor.withValues(alpha: 0.18),
            blurRadius: 18,
            spreadRadius: 0,
          ),
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.45),
          blurRadius: 20,
          offset: const Offset(0, 8),
        ),
      ],
    );
  }

  static BoxDecoration subtleTileDecoration({
    Color? accentColor,
    bool isSelected = false,
    double borderRadius = 12.0,
  }) {
    final color = accentColor ?? primaryBlue;
    return BoxDecoration(
      color: isSelected
          ? color.withValues(alpha: 0.14)
          : Colors.white.withValues(alpha: 0.04),
      borderRadius: BorderRadius.circular(borderRadius),
      border: Border.all(
        color: isSelected
            ? color.withValues(alpha: 0.65)
            : Colors.white.withValues(alpha: 0.08),
        width: isSelected ? 1.25 : 1.0,
      ),
    );
  }
}
