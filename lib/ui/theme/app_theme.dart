import 'package:flutter/material.dart';

class AppTheme {
  // HyperMaps Logo Brand Spectrum (Cyan -> Azure -> Indigo -> Coral)
  static const Color logoCyan = Color(0xFF00D2FF);
  static const Color logoAzure = Color(0xFF0EA5E9);
  static const Color logoRoyalBlue = Color(0xFF2563EB);
  static const Color logoIndigo = Color(0xFF6366F1);
  static const Color logoPurple = Color(0xFF7C3AED);
  static const Color logoCoral = Color(0xFFFF4D79);
  static const Color logoWarmOrange = Color(0xFFFF7A3D);

  // Light Mode Daylight Brand Surfaces (matching HyperMaps splash banner)
  static const Color lightBackground = Color(0xFFF1F5F9);
  static const Color lightSurface = Color(0xFFF8FAFC);
  static const Color lightCard = Color(0xF7FFFFFF);
  static const Color lightBorder = Color(0xFFDCE6F4);
  static const Color lightInkPrimary = Color(0xFF0F172A);
  static const Color lightInkSecondary = Color(0xFF475569);
  static const Color lightInkMuted = Color(0xFF64748B);

  // Dark Mode Brand Surfaces (deep indigo-obsidian harmonized with logo)
  static const Color darkBackground = Color(0xFF070B16);
  static const Color surfaceDark = Color(0xFF0F172A);
  static const Color surfaceElevated = Color(0xFF17223B);
  static const Color surfaceGlass = Color(0xED0E1528);
  static const Color surfaceBorder = Color(0xFF26334D);
  static const Color hairlineBorder = Color(0x1FFFFFFF);

  // Functional Navigation Status Accents
  static const Color neonGreen = Color(0xFF10B981); // Crisp Emerald
  static const Color cyberBlue = Color(0xFF0EA5E9); // Logo Sky-Azure
  static const Color primaryBlue = Color(0xFF2563EB); // Logo Royal Blue
  static const Color neonAmber = Color(0xFFF59E0B); // Refined Amber
  static const Color signalRed = Color(0xFFEF4444); // Alert Coral Red
  static const Color hudTextWhite = Color(0xFFF8FAFC);
  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFFCBD5E1);
  static const Color textMuted = Color(0xFF94A3B8);
  static const Color deepPurpleAccent = Color(0xFF7C3AED); // Logo Indigo-Violet

  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [logoCyan, logoIndigo, logoCoral],
  );

  static const LinearGradient wordmarkGradient = LinearGradient(
    colors: [logoCyan, logoRoyalBlue],
  );

  static const List<String> systemFontFallbacks = [
    'Segoe UI',
    'Roboto',
    'Inter',
    'Noto Sans',
    'sans-serif',
  ];

  static bool isLight(BuildContext? context) {
    if (context == null) return false;
    return Theme.of(context).brightness == Brightness.light;
  }

  static Color inkPrimary(BuildContext context) =>
      isLight(context) ? lightInkPrimary : hudTextWhite;

  static Color inkSecondary(BuildContext context) =>
      isLight(context) ? lightInkSecondary : textSecondary;

  static Color inkMuted(BuildContext context) =>
      isLight(context) ? lightInkMuted : textMuted;

  static Color subtleFill(BuildContext context, {double alpha = 0.05}) =>
      isLight(context)
          ? lightInkPrimary.withValues(alpha: alpha)
          : Colors.white.withValues(alpha: alpha);

  static Color subtleBorder(BuildContext context, {double alpha = 0.12}) =>
      isLight(context)
          ? logoRoyalBlue.withValues(alpha: alpha * 1.15)
          : Colors.white.withValues(alpha: alpha);

  static Color dividerColor(BuildContext context) =>
      isLight(context) ? lightBorder : surfaceBorder;

  static Color canvasBackground(BuildContext context) =>
      isLight(context) ? lightBackground : darkBackground;

  /// Adjusts bright cyan/emerald/purple accents on bright pearl backgrounds so
  /// text and thin icons maintain crisp WCAG contrast in Light Mode.
  static Color crispAccent(BuildContext context, Color accent) {
    if (!isLight(context)) return accent;
    if (accent == neonGreen) return const Color(0xFF047857);
    if (accent == neonAmber) return const Color(0xFFB45309);
    if (accent == cyberBlue || accent == logoCyan) return const Color(0xFF0284C7);
    if (accent == signalRed) return const Color(0xFFDC2626);
    if (accent == deepPurpleAccent || accent == logoIndigo) {
      return const Color(0xFF6D28D9);
    }
    if (accent == Colors.orangeAccent) return const Color(0xFFC2410C);
    if (accent.computeLuminance() > 0.45) {
      return HSLColor.fromColor(accent)
          .withLightness(0.36)
          .withSaturation(0.85)
          .toColor();
    }
    return accent;
  }

  static ThemeData get lightTheme {
    final baseTheme = ThemeData.light(useMaterial3: true);
    return baseTheme.copyWith(
      brightness: Brightness.light,
      scaffoldBackgroundColor: lightBackground,
      primaryColor: logoRoyalBlue,
      colorScheme: const ColorScheme.light(
        primary: logoRoyalBlue,
        secondary: logoIndigo,
        tertiary: logoCoral,
        surface: lightSurface,
        onSurface: lightInkPrimary,
        error: signalRed,
      ),
      textTheme: baseTheme.textTheme.apply(
        bodyColor: lightInkPrimary,
        displayColor: lightInkPrimary,
        fontFamilyFallback: systemFontFallbacks,
      ),
      cardTheme: CardThemeData(
        color: lightCard,
        elevation: 8,
        shadowColor: logoRoyalBlue.withValues(alpha: 0.12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: lightBorder, width: 1.0),
        ),
      ),
      dividerColor: lightBorder,
    );
  }

  static ThemeData get darkTheme {
    final baseTheme = ThemeData.dark(useMaterial3: true);
    return baseTheme.copyWith(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: darkBackground,
      primaryColor: logoRoyalBlue,
      colorScheme: const ColorScheme.dark(
        primary: logoCyan,
        secondary: logoIndigo,
        tertiary: logoCoral,
        surface: surfaceDark,
        onSurface: hudTextWhite,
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
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: surfaceBorder, width: 1.0),
        ),
      ),
      dividerColor: surfaceBorder,
    );
  }

  /// Sleek, authoritative glassmorphic surface harmonized with the active
  /// HyperMaps theme (Pearl Glass in Light Mode, Deep Indigo Glass in Dark Mode).
  static BoxDecoration glassCardDecoration({
    BuildContext? context,
    Color glowColor = cyberBlue,
    double opacity = 0.94,
    double borderRadius = 18.0,
    bool showGlow = false,
  }) {
    final light = isLight(context);
    final baseColor = light
        ? Color.fromRGBO(255, 255, 255, opacity.clamp(0.88, 0.98))
        : const Color(0xFF0E1528).withValues(alpha: opacity);

    return BoxDecoration(
      color: baseColor,
      borderRadius: BorderRadius.circular(borderRadius),
      border: Border.all(
        color: showGlow
            ? glowColor.withValues(alpha: light ? 0.48 : 0.52)
            : (light
                ? logoRoyalBlue.withValues(alpha: 0.14)
                : Colors.white.withValues(alpha: 0.12)),
        width: showGlow ? 1.3 : 1.0,
      ),
      boxShadow: [
        if (showGlow)
          BoxShadow(
            color: glowColor.withValues(alpha: light ? 0.14 : 0.20),
            blurRadius: 18,
            spreadRadius: 0,
          ),
        BoxShadow(
          color: light
              ? const Color(0xFF0F172A).withValues(alpha: 0.11)
              : Colors.black.withValues(alpha: 0.46),
          blurRadius: light ? 22 : 20,
          offset: const Offset(0, 8),
        ),
      ],
    );
  }

  static BoxDecoration subtleTileDecoration({
    BuildContext? context,
    Color? accentColor,
    bool isSelected = false,
    double borderRadius = 12.0,
  }) {
    final light = isLight(context);
    final color = accentColor ?? logoRoyalBlue;
    return BoxDecoration(
      color: isSelected
          ? color.withValues(alpha: light ? 0.11 : 0.15)
          : (light
              ? lightInkPrimary.withValues(alpha: 0.035)
              : Colors.white.withValues(alpha: 0.045)),
      borderRadius: BorderRadius.circular(borderRadius),
      border: Border.all(
        color: isSelected
            ? color.withValues(alpha: light ? 0.55 : 0.65)
            : (light
                ? logoRoyalBlue.withValues(alpha: 0.12)
                : Colors.white.withValues(alpha: 0.09)),
        width: isSelected ? 1.25 : 1.0,
      ),
    );
  }
}
