import 'package:flutter/material.dart';

class AppTheme {
  // Brand Color Palette
  static const Color darkBackground = Color(0xFF0A0E17);
  static const Color surfaceDark = Color(0xFF121826);
  static const Color surfaceGlass = Color(0xCC1A233A);
  static const Color surfaceBorder = Color(0xFF2A3650);

  static const Color neonGreen = Color(0xFF00E676);
  static const Color cyberBlue = Color(0xFF00E5FF);
  static const Color neonAmber = Color(0xFFFFD600);
  static const Color signalRed = Color(0xFFFF2D55);
  static const Color hudTextWhite = Color(0xFFFFFFFF);
  static const Color deepPurpleAccent = Color(0xFF7C4DFF);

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
      primaryColor: cyberBlue,
      colorScheme: const ColorScheme.dark(
        primary: cyberBlue,
        secondary: neonGreen,
        surface: surfaceDark,
        error: signalRed,
      ),
      textTheme: baseTheme.textTheme.apply(
        bodyColor: Colors.white,
        displayColor: Colors.white,
        fontFamilyFallback: systemFontFallbacks,
      ),
      cardTheme: CardThemeData(
        color: surfaceGlass,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: surfaceBorder, width: 1.5),
        ),
      ),
    );
  }

  // Glassmorphic Card Decoration
  static BoxDecoration glassCardDecoration({
    Color glowColor = cyberBlue,
    double opacity = 0.88,
    double borderRadius = 18.0,
    bool showGlow = false,
  }) {
    return BoxDecoration(
      color: const Color(0xFF0F1624).withValues(alpha: opacity),
      borderRadius: BorderRadius.circular(borderRadius),
      border: Border.all(
        color: glowColor.withValues(alpha: showGlow ? 0.85 : 0.28),
        width: showGlow ? 1.8 : 1.1,
      ),
      boxShadow: [
        BoxShadow(
          color: glowColor.withValues(alpha: showGlow ? 0.32 : 0.1),
          blurRadius: showGlow ? 20 : 10,
          spreadRadius: showGlow ? 1 : 0,
        ),
        const BoxShadow(
          color: Colors.black54,
          blurRadius: 14,
          offset: Offset(0, 6),
        ),
      ],
    );
  }
}
