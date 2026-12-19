import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Official HyperMaps brand pin asset path.
const String kHyperMapsPinAsset = 'assets/images/hypermaps_logo_pin.png';

/// Official HyperMaps brand splash artwork asset path.
const String kHyperMapsSplashBannerAsset =
    'assets/images/hypermaps_splash_banner.jpg';

/// Renders the signature HyperMaps location pin logo using the official brand
/// artwork inside a luminous squircle emblem, with optional neon aura glow.
class HyperMapsLogoPin extends StatelessWidget {
  final double size;
  final bool showGlow;
  final double glowOpacity;
  final bool showBorder;

  const HyperMapsLogoPin({
    super.key,
    this.size = 80,
    this.showGlow = true,
    this.glowOpacity = 0.38,
    this.showBorder = true,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular((size * 0.27).clamp(6.0, 38.0));

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: showBorder
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF00E5FF),
                  Color(0xFF6366F1),
                  Color(0xFFFF4D79),
                ],
              )
            : null,
        boxShadow: showGlow
            ? [
                BoxShadow(
                  color: const Color(0xFF00D2FF)
                      .withValues(alpha: (glowOpacity * 0.55).clamp(0.0, 1.0)),
                  blurRadius: size * 0.42,
                  spreadRadius: -size * 0.08,
                  offset: Offset(-size * 0.10, -size * 0.10),
                ),
                BoxShadow(
                  color: const Color(0xFFFF4D79)
                      .withValues(alpha: (glowOpacity * 0.50).clamp(0.0, 1.0)),
                  blurRadius: size * 0.46,
                  spreadRadius: -size * 0.06,
                  offset: Offset(size * 0.10, size * 0.12),
                ),
                BoxShadow(
                  color: const Color(0xFF7C3AED)
                      .withValues(alpha: (glowOpacity * 0.42).clamp(0.0, 1.0)),
                  blurRadius: size * 0.55,
                  spreadRadius: 0,
                ),
              ]
            : null,
      ),
      padding: showBorder ? EdgeInsets.all((size * 0.028).clamp(1.2, 2.6)) : null,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(
          ((size * 0.27) - (showBorder ? (size * 0.022) : 0)).clamp(5.0, 36.0),
        ),
        child: DecoratedBox(
          decoration: const BoxDecoration(color: Color(0xFFF9FAFC)),
          child: Image.asset(
            kHyperMapsPinAsset,
            width: size,
            height: size,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            semanticLabel: 'HyperMaps Logo',
            errorBuilder: (context, error, stackTrace) {
              return Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF00D2FF),
                      Color(0xFF6366F1),
                      Color(0xFFFF4D79),
                    ],
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.location_on_rounded,
                  color: Colors.white,
                  size: size * 0.58,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Renders the full HyperMaps brand lockup with the pin emblem, "HyperMaps"
/// gradient wordmark, and "BY HYPERLOGICS INFOTECH" badge.
class HyperMapsFullLogo extends StatelessWidget {
  final double logoSize;
  final bool isDarkBackground;
  final bool showTagline;

  const HyperMapsFullLogo({
    super.key,
    this.logoSize = 72,
    this.isDarkBackground = true,
    this.showTagline = true,
  });

  @override
  Widget build(BuildContext context) {
    final fontSize = (logoSize * 0.42).clamp(22.0, 48.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        HyperMapsLogoPin(size: logoSize),
        SizedBox(height: logoSize * 0.22),
        Text.rich(
          textAlign: TextAlign.center,
          TextSpan(
            children: [
              TextSpan(
                text: 'Hyper',
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.6,
                  foreground: Paint()
                    ..shader = const LinearGradient(
                      colors: [Color(0xFF00E5FF), Color(0xFF2563EB)],
                    ).createShader(const Rect.fromLTWH(0, 0, 160, 48)),
                ),
              ),
              TextSpan(
                text: 'Maps',
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.6,
                  color: isDarkBackground
                      ? AppTheme.hudTextWhite
                      : AppTheme.lightInkPrimary,
                ),
              ),
            ],
          ),
        ),
        if (showTagline) ...[
          SizedBox(height: logoSize * 0.10),
          Text(
            'BY HYPERLOGICS INFOTECH',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: (logoSize * 0.13).clamp(9.5, 12.5),
              fontWeight: FontWeight.w700,
              letterSpacing: 3.0,
              color: isDarkBackground
                  ? const Color(0xFF94A3B8)
                  : const Color(0xFF64748B),
            ),
          ),
        ],
      ],
    );
  }
}

/// High-tech Topographic Map Lines, Coordinate Nodes & Animated Route Pulse Painter
class TopographicBackgroundPainter extends CustomPainter {
  final double animationValue;
  final bool isDark;

  TopographicBackgroundPainter({
    this.animationValue = 0.0,
    this.isDark = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Subtle spatial coordinate grid
    final gridColor = isDark
        ? Colors.white.withValues(alpha: 0.035)
        : const Color(0xFF0F172A).withValues(alpha: 0.045);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    const gridSpacing = 44.0;
    for (double x = 0; x < w; x += gridSpacing) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), gridPaint);
    }
    for (double y = 0; y < h; y += gridSpacing) {
      canvas.drawLine(Offset(0, y), Offset(w, y), gridPaint);
    }

    // Flowing topographic contour waves
    final curveColor = isDark
        ? const Color(0xFF38BDF8).withValues(alpha: 0.085)
        : const Color(0xFF0284C7).withValues(alpha: 0.08);

    final contourPaint = Paint()
      ..color = curveColor
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final shift = animationValue * math.pi * 2;

    for (int i = 0; i < 6; i++) {
      final offsetFactor = i * 44.0;

      final path = Path()
        ..moveTo(-40, h * 0.42 + offsetFactor)
        ..cubicTo(
          w * 0.24,
          h * 0.50 + offsetFactor + math.sin(shift + i) * 14,
          w * 0.16,
          h * 0.85 + math.cos(shift + i * 0.5) * 18,
          w * 0.52,
          h + 50,
        );
      canvas.drawPath(path, contourPaint);

      final path2 = Path()
        ..moveTo(w * 0.38, -40)
        ..cubicTo(
          w * 0.74 + math.cos(shift + i) * 16,
          h * 0.20 + offsetFactor,
          w * 0.86,
          h * 0.50 + offsetFactor + math.sin(shift + i) * 12,
          w + 50,
          h * 0.65 + offsetFactor,
        );
      canvas.drawPath(path2, contourPaint);
    }

    // Animated coordinate anchor nodes & vector links
    final pulse = 0.5 + 0.5 * math.sin(shift);
    final nodePaint = Paint()
      ..color = (isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7))
          .withValues(alpha: 0.24 + 0.14 * pulse)
      ..style = PaintingStyle.fill;

    final nodeLinePaint = Paint()
      ..color = (isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7))
          .withValues(alpha: 0.12)
      ..strokeWidth = 1.0;

    final nodes = [
      Offset(w * 0.16, h * 0.22),
      Offset(w * 0.24, h * 0.72),
      Offset(w * 0.76, h * 0.18),
      Offset(w * 0.84, h * 0.76),
      Offset(w * 0.86, h * 0.34),
    ];

    for (final node in nodes) {
      canvas.drawCircle(node, 3.2, nodePaint);
      canvas.drawCircle(
        node,
        6.5 + 3.0 * pulse,
        Paint()
          ..color = nodePaint.color.withValues(alpha: 0.10)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }

    canvas.drawLine(nodes[0], nodes[2], nodeLinePaint);
    canvas.drawLine(nodes[1], nodes[3], nodeLinePaint);
    canvas.drawLine(nodes[2], nodes[4], nodeLinePaint);
  }

  @override
  bool shouldRepaint(covariant TopographicBackgroundPainter oldDelegate) =>
      oldDelegate.animationValue != animationValue || oldDelegate.isDark != isDark;
}
