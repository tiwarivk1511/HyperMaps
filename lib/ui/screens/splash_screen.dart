import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/hyper_maps_logo.dart';
import 'main_navigation_screen.dart';

/// Next-Generation Animated Splash Screen harmonized with the HyperMaps logo
/// & topographic daylight identity.
class SplashScreen extends StatefulWidget {
  final Duration displayDuration;
  final VoidCallback? onCompleted;

  const SplashScreen({
    super.key,
    this.displayDuration = const Duration(milliseconds: 2800),
    this.onCompleted,
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _ambientController;
  late final AnimationController _entranceController;
  late final AnimationController _radarController;

  late final Animation<double> _logoScale;
  late final Animation<double> _contentFade;
  late final Animation<double> _slideUp;

  Timer? _navigationTimer;
  Timer? _statusUpdateTimer;
  bool _hasCompleted = false;

  int _statusIndex = 0;
  static const List<String> _statusMessages = [
    'Initializing 3D Spatial Map Engine...',
    'Syncing Live GeoJSON Traffic Signals...',
    'Connecting Metro & Transit Feeds...',
    'HyperMaps Navigation Ready',
  ];

  static const List<({String label, IconData icon, Color accent})>
      _capabilities = [
    (
      label: '3D City Grid',
      icon: Icons.location_city_rounded,
      accent: AppTheme.logoAzure,
    ),
    (
      label: 'Live Signals',
      icon: Icons.traffic_rounded,
      accent: AppTheme.logoIndigo,
    ),
    (
      label: 'Transit & AI',
      icon: Icons.directions_transit_rounded,
      accent: AppTheme.logoCoral,
    ),
  ];

  @override
  void initState() {
    super.initState();

    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    )..repeat();

    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..repeat();

    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    _logoScale = CurvedAnimation(
      parent: _entranceController,
      curve: Curves.easeOutBack,
    );

    _contentFade = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.05, 0.72, curve: Curves.easeOut),
    );

    _slideUp = Tween<double>(begin: 24.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.22, 0.92, curve: Curves.easeOutCubic),
      ),
    );

    _entranceController.forward();

    final stepIntervalMs =
        (widget.displayDuration.inMilliseconds ~/ _statusMessages.length)
            .clamp(120, 800);
    _statusUpdateTimer = Timer.periodic(
      Duration(milliseconds: stepIntervalMs),
      (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        if (_statusIndex < _statusMessages.length - 1) {
          setState(() {
            _statusIndex++;
          });
        } else {
          timer.cancel();
        }
      },
    );

    _navigationTimer = Timer(widget.displayDuration, _proceedToMainScreen);
  }

  void _proceedToMainScreen() {
    if (!mounted || _hasCompleted) return;
    _hasCompleted = true;
    _navigationTimer?.cancel();
    _statusUpdateTimer?.cancel();

    if (widget.onCompleted != null) {
      widget.onCompleted!();
      return;
    }

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            const MainNavigationScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
            child: child,
          );
        },
        transitionDuration: const Duration(milliseconds: 520),
      ),
    );
  }

  @override
  void dispose() {
    _navigationTimer?.cancel();
    _statusUpdateTimer?.cancel();
    _ambientController.dispose();
    _radarController.dispose();
    _entranceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.lightSurface,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final isCompactH = h < 660;
          final logoSize = math.min(w * 0.24, h * 0.18).clamp(76.0, 130.0);
          final wordmarkSize = (logoSize * 0.42).clamp(28.0, 48.0);
          final progressFraction = (_statusIndex + 1) / _statusMessages.length;

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. Clean Luminous Logo-Matched Pearl Backdrop
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0.0, -0.20),
                    radius: 1.2,
                    colors: [
                      Color(0xFFFFFFFF),
                      Color(0xFFF3F7FD),
                      Color(0xFFEAF1FB),
                    ],
                  ),
                ),
              ),

              // 2. Official Brand Banner Topographic Layer
              IgnorePointer(
                child: Opacity(
                  opacity: 0.26,
                  child: Image.asset(
                    kHyperMapsSplashBannerAsset,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),

              // 3. Animated Topographic Contours & Soft Logo-Tinted Aurora Orbs
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _ambientController,
                  builder: (context, _) {
                    final phase = _ambientController.value * math.pi * 2;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        CustomPaint(
                          size: Size.infinite,
                          painter: TopographicBackgroundPainter(
                            animationValue: _ambientController.value,
                            isDark: false,
                          ),
                        ),
                      Positioned(
                        left: -70 + math.sin(phase) * 20,
                        top: -50 + math.cos(phase) * 16,
                        child: _AuroraOrb(
                          diameter: (w * 0.44).clamp(200.0, 360.0),
                          color: AppTheme.logoCyan.withValues(alpha: 0.16),
                        ),
                      ),
                      Positioned(
                        right: -60 + math.cos(phase) * 18,
                        bottom: -60 + math.sin(phase) * 20,
                        child: _AuroraOrb(
                          diameter: (w * 0.46).clamp(210.0, 380.0),
                          color: AppTheme.logoCoral.withValues(alpha: 0.14),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),

              // 4. Center Hero Brand Lockup & Boot Telemetry
              SafeArea(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: isCompactH ? 12 : 20,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Spacer(flex: 2),

                          // Orbital Radar Rings + Levitating Pin Emblem
                          AnimatedBuilder(
                            animation: Listenable.merge([
                              _radarController,
                              _entranceController,
                            ]),
                            builder: (context, child) {
                              final hoverY = math.sin(
                                    _radarController.value * math.pi * 2,
                                  ) *
                                  4.0;
                              return Transform.translate(
                                offset: Offset(0, hoverY),
                                child: SizedBox(
                                  width: logoSize * 1.82,
                                  height: logoSize * 1.82,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      CustomPaint(
                                        size: Size.square(logoSize * 1.82),
                                        painter: _OrbitalTelemetryPainter(
                                          progress: _radarController.value,
                                          fade: _contentFade.value,
                                        ),
                                      ),
                                      ScaleTransition(
                                        scale: _logoScale,
                                        child: FadeTransition(
                                          opacity: _contentFade,
                                          child: Container(
                                            padding: EdgeInsets.all(
                                              (logoSize * 0.10).clamp(8.0, 14.0),
                                            ),
                                            decoration: BoxDecoration(
                                              borderRadius: BorderRadius.circular(
                                                (logoSize * 0.34).clamp(18.0, 44.0),
                                              ),
                                              color: Colors.white
                                                  .withValues(alpha: 0.90),
                                              border: Border.all(
                                                color: AppTheme.logoRoyalBlue
                                                    .withValues(alpha: 0.18),
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: AppTheme.logoCyan
                                                      .withValues(alpha: 0.22),
                                                  blurRadius: 28,
                                                  offset: const Offset(-6, -4),
                                                ),
                                                BoxShadow(
                                                  color: AppTheme.logoCoral
                                                      .withValues(alpha: 0.18),
                                                  blurRadius: 30,
                                                  offset: const Offset(6, 8),
                                                ),
                                              ],
                                            ),
                                            child: HyperMapsLogoPin(
                                              size: logoSize,
                                              showGlow: true,
                                              glowOpacity: 0.42,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),

                          SizedBox(height: isCompactH ? 8 : 16),

                          // Wordmark & Company Pill Badge
                          AnimatedBuilder(
                            animation: _entranceController,
                            builder: (context, child) {
                              return Transform.translate(
                                offset: Offset(0, _slideUp.value),
                                child: Opacity(
                                  opacity: _contentFade.value,
                                  child: child,
                                ),
                              );
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text.rich(
                                  textAlign: TextAlign.center,
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: 'Hyper',
                                        style: TextStyle(
                                          fontSize: wordmarkSize,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -0.8,
                                          foreground: Paint()
                                            ..shader = const LinearGradient(
                                              colors: [
                                                Color(0xFF00C8FF),
                                                Color(0xFF2563EB),
                                                Color(0xFF6366F1),
                                              ],
                                            ).createShader(
                                              const Rect.fromLTWH(0, 0, 210, 56),
                                            ),
                                        ),
                                      ),
                                      TextSpan(
                                        text: 'Maps',
                                        style: TextStyle(
                                          fontSize: wordmarkSize,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -0.8,
                                          color: AppTheme.lightInkPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.92),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: AppTheme.logoRoyalBlue
                                          .withValues(alpha: 0.16),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: AppTheme.lightInkPrimary
                                            .withValues(alpha: 0.05),
                                        blurRadius: 10,
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: const BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: AppTheme.brandGradient,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      const Text(
                                        'BY HYPERLOGICS INFOTECH',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 2.6,
                                          color: AppTheme.lightInkSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),

                          SizedBox(height: isCompactH ? 14 : 22),

                          // Capability Telemetry Pills
                          FadeTransition(
                            opacity: _contentFade,
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 8,
                              runSpacing: 8,
                              children: List.generate(_capabilities.length, (i) {
                                final item = _capabilities[i];
                                final isLit = _statusIndex >= i;
                                return AnimatedContainer(
                                  duration: const Duration(milliseconds: 280),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    color: isLit
                                        ? Colors.white.withValues(alpha: 0.94)
                                        : Colors.white.withValues(alpha: 0.56),
                                    border: Border.all(
                                      color: isLit
                                          ? item.accent.withValues(alpha: 0.55)
                                          : AppTheme.lightBorder,
                                    ),
                                    boxShadow: isLit
                                        ? [
                                            BoxShadow(
                                              color: item.accent
                                                  .withValues(alpha: 0.14),
                                              blurRadius: 10,
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        item.icon,
                                        size: 13.5,
                                        color: isLit
                                            ? item.accent
                                            : AppTheme.lightInkMuted,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        item.label,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: isLit
                                              ? AppTheme.lightInkPrimary
                                              : AppTheme.lightInkMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ),
                          ),

                          const Spacer(flex: 2),

                          // Gradient Progress Bar + Status + Action CTA
                          FadeTransition(
                            opacity: _contentFade,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _GradientBootProgressBar(
                                  width: (w * 0.56).clamp(180.0, 260.0),
                                  progress: progressFraction,
                                ),
                                const SizedBox(height: 12),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 260),
                                  child: Text(
                                    _statusMessages[_statusIndex],
                                    key: ValueKey<int>(_statusIndex),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: AppTheme.lightInkSecondary,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                ),
                                SizedBox(height: isCompactH ? 14 : 20),
                                OutlinedButton.icon(
                                  onPressed: _proceedToMainScreen,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppTheme.lightInkPrimary,
                                    backgroundColor:
                                        Colors.white.withValues(alpha: 0.92),
                                    side: BorderSide(
                                      color: AppTheme.logoRoyalBlue
                                          .withValues(alpha: 0.36),
                                      width: 1.2,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 22,
                                      vertical: 12,
                                    ),
                                    shape: const StadiumBorder(),
                                    elevation: 2,
                                    shadowColor: AppTheme.logoRoyalBlue
                                        .withValues(alpha: 0.16),
                                  ),
                                  icon: const Text(
                                    'Explore App',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                  label: const Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 16,
                                    color: AppTheme.logoRoyalBlue,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AuroraOrb extends StatelessWidget {
  final double diameter;
  final Color color;

  const _AuroraOrb({required this.diameter, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color,
              color.withValues(alpha: 0.0),
            ],
          ),
        ),
      ),
    );
  }
}

class _GradientBootProgressBar extends StatelessWidget {
  final double width;
  final double progress;

  const _GradientBootProgressBar({
    required this.width,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.08, 1.0);
    return Container(
      width: width,
      height: 5.5,
      decoration: BoxDecoration(
        color: AppTheme.lightInkPrimary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
      ),
      alignment: Alignment.centerLeft,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
        width: width * clamped,
        height: 5.5,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: AppTheme.brandGradient,
          boxShadow: [
            BoxShadow(
              color: AppTheme.logoRoyalBlue.withValues(alpha: 0.32),
              blurRadius: 10,
            ),
          ],
        ),
      ),
    );
  }
}

class _OrbitalTelemetryPainter extends CustomPainter {
  final double progress;
  final double fade;

  const _OrbitalTelemetryPainter({
    required this.progress,
    required this.fade,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (fade <= 0.01) return;
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = size.width * 0.46;
    final innerRadius = size.width * 0.37;

    // Expanding subtle sonar pulse ring
    final pulseRadius =
        innerRadius + (outerRadius - innerRadius * 0.72) * progress;
    final pulseAlpha = (1.0 - progress).clamp(0.0, 1.0) * 0.32 * fade;
    canvas.drawCircle(
      center,
      pulseRadius,
      Paint()
        ..color = AppTheme.logoAzure.withValues(alpha: pulseAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Inner hairline orbital ring
    canvas.drawCircle(
      center,
      innerRadius,
      Paint()
        ..color = AppTheme.logoRoyalBlue.withValues(alpha: 0.14 * fade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Rotating dual logo-palette telemetry arcs
    final sweepStart = progress * math.pi * 2;
    final arcRect = Rect.fromCircle(center: center, radius: outerRadius * 0.90);
    canvas.drawArc(
      arcRect,
      sweepStart,
      math.pi * 0.42,
      false,
      Paint()
        ..color = AppTheme.logoCyan.withValues(alpha: 0.72 * fade)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.4,
    );
    canvas.drawArc(
      arcRect,
      sweepStart + math.pi,
      math.pi * 0.34,
      false,
      Paint()
        ..color = AppTheme.logoCoral.withValues(alpha: 0.65 * fade)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.4,
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitalTelemetryPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.fade != fade;
}
