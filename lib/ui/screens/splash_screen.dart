import 'dart:async';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/hyper_maps_logo.dart';
import 'main_navigation_screen.dart';

/// Next-Generation Animated Splash Screen for HyperMaps
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late AnimationController _bgAnimController;
  late AnimationController _entranceController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _fadeAnimation;
  late Animation<double> _slideAnimation;

  Timer? _navigationTimer;
  Timer? _statusUpdateTimer;

  int _statusIndex = 0;
  final List<String> _statusMessages = [
    'Initializing Map Engine & Spatial Index...',
    'Connecting Live Traffic & Metro Feed...',
    'Loading AI Route Optimization Engine...',
    'HyperMaps Navigation System Ready',
  ];

  @override
  void initState() {
    super.initState();

    // 1. Continuous topographic wave background animation
    _bgAnimController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();

    // 2. Entrance scale & fade animation for logo
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    _scaleAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: Curves.elasticOut,
    );

    _fadeAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.0, 0.6, curve: Curves.easeIn),
    );

    _slideAnimation = Tween<double>(begin: 30.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.3, 0.9, curve: Curves.easeOutCubic),
      ),
    );

    _entranceController.forward();

    // Cycle status messages
    _statusUpdateTimer = Timer.periodic(const Duration(milliseconds: 700), (timer) {
      if (_statusIndex < _statusMessages.length - 1) {
        if (mounted) {
          setState(() {
            _statusIndex++;
          });
        }
      } else {
        timer.cancel();
      }
    });

    // Auto navigate after 2.8s
    _navigationTimer = Timer(const Duration(milliseconds: 2800), () {
      _proceedToMainScreen();
    });
  }

  void _proceedToMainScreen() {
    if (!mounted) return;
    _navigationTimer?.cancel();
    _statusUpdateTimer?.cancel();

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            const MainNavigationScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: animation,
            child: child,
          );
        },
        transitionDuration: const Duration(milliseconds: 600),
      ),
    );
  }

  @override
  void dispose() {
    _navigationTimer?.cancel();
    _statusUpdateTimer?.cancel();
    _bgAnimController.dispose();
    _entranceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final logoSize = (size.width * 0.28).clamp(90.0, 150.0);

    return Scaffold(
      backgroundColor: AppTheme.darkBackground,
      body: Stack(
        children: [
          // 1. Topographic map contour lines & grid background
          AnimatedBuilder(
            animation: _bgAnimController,
            builder: (context, child) {
              return CustomPaint(
                size: Size.infinite,
                painter: TopographicBackgroundPainter(
                  animationValue: _bgAnimController.value,
                  isDark: true,
                ),
              );
            },
          ),

          // 2. Main Centered Brand Identity Block
          SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Spacer(),

                    // Animated Logo Pin + Glow
                    ScaleTransition(
                      scale: _scaleAnimation,
                      child: FadeTransition(
                        opacity: _fadeAnimation,
                        child: HyperMapsLogoPin(
                          size: logoSize,
                          showGlow: true,
                          glowOpacity: 0.65,
                        ),
                      ),
                    ),
                    SizedBox(height: logoSize * 0.25),

                    // Animated Brand Title & Tagline
                    AnimatedBuilder(
                      animation: _entranceController,
                      builder: (context, child) {
                        return Transform.translate(
                          offset: Offset(0, _slideAnimation.value),
                          child: Opacity(
                            opacity: _fadeAnimation.value,
                            child: child,
                          ),
                        );
                      },
                      child: Column(
                        children: [
                          RichText(
                            textAlign: TextAlign.center,
                            text: TextSpan(
                              children: [
                                TextSpan(
                                  text: 'Hyper',
                                  style: TextStyle(
                                    fontSize: (logoSize * 0.44).clamp(32.0, 48.0),
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.6,
                                    foreground: Paint()
                                      ..shader = const LinearGradient(
                                        colors: [Color(0xFF00D2FF), Color(0xFF00A3FF)],
                                      ).createShader(
                                        const Rect.fromLTWH(0, 0, 200, 50),
                                      ),
                                  ),
                                ),
                                TextSpan(
                                  text: 'Maps',
                                  style: TextStyle(
                                    fontSize: (logoSize * 0.44).clamp(32.0, 48.0),
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.6,
                                    color: AppTheme.hudTextWhite,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'BY HYPERLOGICS INFOTECH',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 3.2,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const Spacer(),

                    // 3. Status Progress Indicator & Status Message
                    AnimatedBuilder(
                      animation: _entranceController,
                      builder: (context, child) {
                        return Opacity(
                          opacity: _fadeAnimation.value,
                          child: child,
                        );
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Sleek custom gradient linear progress indicator
                          SizedBox(
                            width: 180,
                            height: 3.5,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: (_statusIndex + 1) / _statusMessages.length,
                                backgroundColor: Colors.white.withValues(alpha: 0.08),
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  Color(0xFF00D2FF),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Animated Status Message Text
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 300),
                            child: Text(
                              _statusMessages[_statusIndex],
                              key: ValueKey<int>(_statusIndex),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Color(0xFFCBD5E1),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),

                          // Touch to skip/explore
                          TextButton(
                            onPressed: _proceedToMainScreen,
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFF94A3B8),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Explore App',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(Icons.arrow_forward_rounded, size: 16),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
