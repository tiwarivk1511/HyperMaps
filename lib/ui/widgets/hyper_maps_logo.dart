import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Renders the signature HyperMaps location pin logo, text branding,
/// and optional topographic background map lines.
class HyperMapsLogoPin extends StatelessWidget {
  final double size;
  final bool showGlow;
  final double glowOpacity;

  const HyperMapsLogoPin({
    super.key,
    this.size = 80,
    this.showGlow = true,
    this.glowOpacity = 0.35,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size * 1.15,
      decoration: showGlow
          ? BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF00D2FF).withValues(alpha: glowOpacity * 0.6),
                  blurRadius: size * 0.4,
                  spreadRadius: -size * 0.1,
                  offset: Offset(-size * 0.15, -size * 0.15),
                ),
                BoxShadow(
                  color: const Color(0xFFFF4D79).withValues(alpha: glowOpacity * 0.6),
                  blurRadius: size * 0.45,
                  spreadRadius: -size * 0.08,
                  offset: Offset(size * 0.15, size * 0.15),
                ),
                BoxShadow(
                  color: const Color(0xFF7C3AED).withValues(alpha: glowOpacity * 0.5),
                  blurRadius: size * 0.5,
                  spreadRadius: size * 0.05,
                  offset: Offset(0, size * 0.1),
                ),
              ],
            )
          : null,
      child: CustomPaint(
        size: Size(size, size * 1.15),
        painter: _HyperMapsPinPainter(),
      ),
    );
  }
}

/// Custom painter for the HyperMaps gradient swoosh pin icon
class _HyperMapsPinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final centerHole = Offset(w * 0.5, h * 0.36);
    final holeRadius = w * 0.19;

    // 1. Base Pin Outer Contour Shadow
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.25)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    final baseShadowPath = Path()
      ..moveTo(w * 0.5, h * 0.96)
      ..cubicTo(w * 0.12, h * 0.70, w * 0.02, h * 0.44, w * 0.02, h * 0.36)
      ..cubicTo(w * 0.02, h * 0.16, w * 0.23, 0, w * 0.5, 0)
      ..cubicTo(w * 0.77, 0, w * 0.98, h * 0.16, w * 0.98, h * 0.36)
      ..cubicTo(w * 0.98, h * 0.44, w * 0.88, h * 0.70, w * 0.5, h * 0.96)
      ..close();
    canvas.drawPath(baseShadowPath.shift(const Offset(0, 4)), shadowPaint);

    // --- Ribbon 1: Top-Left Cyan to Azure Swoosh ---
    final pathCyan = Path()
      ..moveTo(w * 0.5, h * 0.95)
      ..cubicTo(w * 0.14, h * 0.70, w * 0.04, h * 0.46, w * 0.04, h * 0.36)
      ..cubicTo(w * 0.04, h * 0.16, w * 0.24, w * 0.04, w * 0.5, w * 0.04)
      ..cubicTo(w * 0.74, w * 0.04, w * 0.92, h * 0.18, w * 0.94, h * 0.35)
      ..cubicTo(w * 0.78, h * 0.14, w * 0.52, h * 0.16, w * 0.38, h * 0.30)
      ..cubicTo(w * 0.26, h * 0.42, w * 0.30, h * 0.62, w * 0.5, h * 0.95)
      ..close();

    final cyanGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: const [
        Color(0xFF00F0FF), // Neon Cyan
        Color(0xFF00BCFF), // Vivid Sky
        Color(0xFF0077FF), // Electric Azure
        Color(0xFF4F46E5), // Deep Indigo
      ],
      stops: const [0.0, 0.35, 0.7, 1.0],
    );

    final paintCyan = Paint()
      ..shader = cyanGradient.createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;
    canvas.drawPath(pathCyan, paintCyan);

    // --- Ribbon 2: Center/Purple to Deep Violet Loop ---
    final pathPurple = Path()
      ..moveTo(w * 0.5, h * 0.96)
      ..cubicTo(w * 0.28, h * 0.68, w * 0.22, h * 0.46, w * 0.32, h * 0.30)
      ..cubicTo(w * 0.44, h * 0.14, w * 0.70, h * 0.12, w * 0.88, h * 0.28)
      ..cubicTo(w * 0.97, h * 0.36, w * 0.98, h * 0.48, w * 0.92, h * 0.60)
      ..cubicTo(w * 0.82, h * 0.74, w * 0.64, h * 0.86, w * 0.5, h * 0.96)
      ..close();

    final purpleGradient = LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: const [
        Color(0xFF6366F1), // Royal Indigo
        Color(0xFF8B5CF6), // Bright Violet
        Color(0xFFA855F7), // Magenta Purple
        Color(0xFF6B21A8), // Deep Violet Accent
      ],
      stops: const [0.0, 0.3, 0.7, 1.0],
    );

    final paintPurple = Paint()
      ..shader = purpleGradient.createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;
    canvas.drawPath(pathPurple, paintPurple);

    // --- Ribbon 3: Right Vibrant Orange to Coral-Pink Wave ---
    final pathOrange = Path()
      ..moveTo(w * 0.5, h * 0.96)
      ..cubicTo(w * 0.62, h * 0.86, w * 0.96, h * 0.64, w * 0.96, h * 0.36)
      ..cubicTo(w * 0.96, h * 0.20, w * 0.82, h * 0.06, w * 0.64, h * 0.08)
      ..cubicTo(w * 0.80, h * 0.18, w * 0.84, h * 0.38, w * 0.74, h * 0.54)
      ..cubicTo(w * 0.64, h * 0.70, w * 0.54, h * 0.84, w * 0.5, h * 0.96)
      ..close();

    final orangeGradient = LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: const [
        Color(0xFFFF9E2C), // Bright Amber-Orange
        Color(0xFFFF5252), // Coral Flame
        Color(0xFFFF2A75), // Vibrant Magenta-Pink
        Color(0xFFD946EF), // Fuchsia
      ],
      stops: const [0.0, 0.35, 0.75, 1.0],
    );

    final paintOrange = Paint()
      ..shader = orangeGradient.createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;
    canvas.drawPath(pathOrange, paintOrange);

    // Inner Hole Cutout (White or Background filled)
    final holePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    // Draw clean inner circular cutout
    canvas.drawCircle(centerHole, holeRadius, holePaint);

    // Inner hole soft subtle inner shadow
    final holeShadowPaint = Paint()
      ..color = const Color(0xFF0F172A).withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawCircle(centerHole, holeRadius, holeShadowPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Renders the "HyperMaps" text with "BY HYPERLOGICS INFOTECH" tagline.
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        HyperMapsLogoPin(size: logoSize),
        SizedBox(height: logoSize * 0.22),
        // "HyperMaps" styled text matching exact brand colors
        RichText(
          textAlign: TextAlign.center,
          text: TextSpan(
            children: [
              TextSpan(
                text: 'Hyper',
                style: TextStyle(
                  fontSize: logoSize * 0.42,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.5,
                  foreground: Paint()
                    ..shader = const LinearGradient(
                      colors: [Color(0xFF00D2FF), Color(0xFF00A3FF)],
                    ).createShader(const Rect.fromLTWH(0, 0, 140, 40)),
                ),
              ),
              TextSpan(
                text: 'Maps',
                style: TextStyle(
                  fontSize: logoSize * 0.42,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.5,
                  color: isDarkBackground
                      ? AppTheme.hudTextWhite
                      : const Color(0xFF0F172A),
                ),
              ),
            ],
          ),
        ),
        if (showTagline) ...[
          SizedBox(height: logoSize * 0.08),
          Text(
            'BY HYPERLOGICS INFOTECH',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: (logoSize * 0.13).clamp(9.0, 13.0),
              fontWeight: FontWeight.w700,
              letterSpacing: 2.8,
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

/// High-tech Topographic Map Lines & Subtle Grid Background Painter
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

    // Background base
    final bgPaint = Paint()
      ..color = isDark ? const Color(0xFF090D16) : const Color(0xFFF8FAFC);
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), bgPaint);

    // Grid Lines Paint
    final gridColor = isDark
        ? Colors.white.withValues(alpha: 0.04)
        : const Color(0xFF0F172A).withValues(alpha: 0.05);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    const gridSpacing = 42.0;

    for (double x = 0; x < w; x += gridSpacing) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), gridPaint);
    }
    for (double y = 0; y < h; y += gridSpacing) {
      canvas.drawLine(Offset(0, y), Offset(w, y), gridPaint);
    }

    // Topographic Contour Curves
    final curveColor = isDark
        ? const Color(0xFF38BDF8).withValues(alpha: 0.09)
        : const Color(0xFF0284C7).withValues(alpha: 0.08);

    final contourPaint = Paint()
      ..color = curveColor
      ..strokeWidth = 1.25
      ..style = PaintingStyle.stroke;

    final shift = animationValue * math.pi * 2;

    // Draw several flowing topographic curves (bottom-left & top-right)
    for (int i = 0; i < 6; i++) {
      final path = Path();
      final offsetFactor = i * 45.0;

      // Bottom-left concentric curves
      path.moveTo(-40, h * 0.4 + offsetFactor);
      path.cubicTo(
        w * 0.25,
        h * 0.5 + offsetFactor + math.sin(shift + i) * 15,
        w * 0.15,
        h * 0.85 + math.cos(shift + i * 0.5) * 20,
        w * 0.5,
        h + 50,
      );
      canvas.drawPath(path, contourPaint);

      // Top-right concentric curves
      final path2 = Path();
      path2.moveTo(w * 0.4, -40);
      path2.cubicTo(
        w * 0.75 + math.cos(shift + i) * 18,
        h * 0.2 + offsetFactor,
        w * 0.85,
        h * 0.5 + offsetFactor + math.sin(shift + i) * 12,
        w + 50,
        h * 0.65 + offsetFactor,
      );
      canvas.drawPath(path2, contourPaint);
    }

    // Draw small node dots & subtle route vectors like in Image 1
    final nodePaint = Paint()
      ..color = isDark
          ? const Color(0xFF38BDF8).withValues(alpha: 0.25)
          : const Color(0xFF0284C7).withValues(alpha: 0.25)
      ..style = PaintingStyle.fill;

    final nodeLinePaint = Paint()
      ..color = isDark
          ? const Color(0xFF38BDF8).withValues(alpha: 0.15)
          : const Color(0xFF0284C7).withValues(alpha: 0.15)
      ..strokeWidth = 1.0;

    final nodes = [
      Offset(w * 0.18, h * 0.22),
      Offset(w * 0.28, h * 0.65),
      Offset(w * 0.72, h * 0.18),
      Offset(w * 0.84, h * 0.76),
      Offset(w * 0.82, h * 0.32),
    ];

    for (final node in nodes) {
      canvas.drawCircle(node, 3.5, nodePaint);
      canvas.drawCircle(
        node,
        7.0,
        Paint()
          ..color = nodePaint.color.withValues(alpha: 0.10)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }

    // Connect some nodes with subtle vector lines
    canvas.drawLine(nodes[0], nodes[2], nodeLinePaint);
    canvas.drawLine(nodes[1], nodes[3], nodeLinePaint);
  }

  @override
  bool shouldRepaint(covariant TopographicBackgroundPainter oldDelegate) =>
      oldDelegate.animationValue != animationValue || oldDelegate.isDark != isDark;
}
