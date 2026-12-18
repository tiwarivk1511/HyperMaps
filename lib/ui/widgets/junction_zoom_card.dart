import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/lane_info.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class JunctionZoomCard extends StatefulWidget {
  const JunctionZoomCard({super.key});

  @override
  State<JunctionZoomCard> createState() => _JunctionZoomCardState();
}

class _JunctionZoomCardState extends State<JunctionZoomCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flowController;
  bool _isFlowRunning = false;

  @override
  void initState() {
    super.initState();
    // Only animate when junction card is actively shown in simulation mode
    _flowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void dispose() {
    _flowController.dispose();
    super.dispose();
  }

  void _syncFlowAnimation(bool active) {
    if (active && !_isFlowRunning) {
      _isFlowRunning = true;
      _flowController.repeat();
    } else if (!active && _isFlowRunning) {
      _isFlowRunning = false;
      _flowController.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final preview = navProvider.activeJunctionPreview;
    final shouldAnimate = preview != null && navProvider.isSimulating;
    _syncFlowAnimation(shouldAnimate);

    if (!shouldAnimate) {
      return const SizedBox.shrink();
    }

    final dist = navProvider.distanceToNextManeuverMeters.clamp(0, 380);
    final progress = (1.0 - (dist / 380.0)).clamp(0.0, 1.0);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: Container(
        key: ValueKey(preview.junctionId),
        width: 280,
        padding: const EdgeInsets.all(12),
        decoration: AppTheme.glassCardDecoration(
          glowColor: AppTheme.deepPurpleAccent,
          showGlow: true,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.fork_right_rounded, color: AppTheme.cyberBlue, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    navProvider.tr(preview.junctionTitle),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.deepPurpleAccent.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    "${dist}m",
                    style: const TextStyle(
                      color: AppTheme.cyberBlue,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: double.infinity,
                height: 118,
                child: AnimatedBuilder(
                  animation: _flowController,
                  builder: (context, _) {
                    return CustomPaint(
                      painter: _Junction3DPainter(
                        diagramType: preview.diagramType,
                        flowPhase: _flowController.value,
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                backgroundColor: Colors.white12,
                valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.neonGreen),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Junction3DPainter extends CustomPainter {
  final JunctionDiagramType diagramType;
  final double flowPhase;

  const _Junction3DPainter({
    required this.diagramType,
    required this.flowPhase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Deep twilight sky + horizon gradient
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF0A1024), Color(0xFF15203B)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    final roadPaint = Paint()..color = const Color(0xFF28344E);
    final borderPaint = Paint()
      ..color = AppTheme.cyberBlue.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    // 3D Trapezoid main highway deck
    final mainDeck = Path()
      ..moveTo(size.width * 0.32, 16)
      ..lineTo(size.width * 0.68, 16)
      ..lineTo(size.width * 0.88, size.height)
      ..lineTo(size.width * 0.12, size.height)
      ..close();
    canvas.drawPath(mainDeck, roadPaint);
    canvas.drawPath(mainDeck, borderPaint);

    // Side diverging ramp / roundabout / tunnel arch / cross intersection
    if (diagramType == JunctionDiagramType.elevatedRampRight ||
        diagramType == JunctionDiagramType.multiLaneSplit) {
      final ramp = Path()
        ..moveTo(size.width * 0.62, 50)
        ..quadraticBezierTo(size.width * 0.82, 42, size.width * 0.96, 22)
        ..lineTo(size.width * 0.98, 42)
        ..quadraticBezierTo(size.width * 0.80, 62, size.width * 0.72, 76)
        ..close();
      canvas.drawPath(ramp, roadPaint);
      canvas.drawPath(ramp, borderPaint);
    } else if (diagramType == JunctionDiagramType.elevatedRampLeft) {
      final ramp = Path()
        ..moveTo(size.width * 0.38, 50)
        ..quadraticBezierTo(size.width * 0.18, 42, size.width * 0.04, 22)
        ..lineTo(size.width * 0.02, 42)
        ..quadraticBezierTo(size.width * 0.20, 62, size.width * 0.28, 76)
        ..close();
      canvas.drawPath(ramp, roadPaint);
      canvas.drawPath(ramp, borderPaint);
    } else if (diagramType == JunctionDiagramType.roundabout) {
      final ringRect = Rect.fromCenter(
        center: Offset(size.width * 0.50, size.height * 0.44),
        width: size.width * 0.44,
        height: 44,
      );
      canvas.drawOval(ringRect, roadPaint);
      canvas.drawOval(ringRect, borderPaint);
      canvas.drawOval(
        ringRect.deflate(14),
        Paint()..color = const Color(0xFF0E172E),
      );
    } else if (diagramType == JunctionDiagramType.crossIntersection ||
        diagramType == JunctionDiagramType.tJunction) {
      final crossDeck = Rect.fromLTWH(
        diagramType == JunctionDiagramType.tJunction ? size.width * 0.48 : 0,
        size.height * 0.34,
        diagramType == JunctionDiagramType.tJunction ? size.width * 0.52 : size.width,
        28,
      );
      canvas.drawRect(crossDeck, roadPaint);
      canvas.drawRect(crossDeck, borderPaint);
    } else if (diagramType == JunctionDiagramType.tunnelEntrance) {
      final archPaint = Paint()
        ..color = AppTheme.deepPurpleAccent.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4;
      canvas.drawArc(
        Rect.fromLTWH(size.width * 0.28, 10, size.width * 0.44, 34),
        3.14,
        3.14,
        false,
        archPaint,
      );
    }

    // Dashed lane dividers
    final dashPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1.5;
    for (int i = 0; i < 5; i++) {
      final y1 = 24.0 + i * 18;
      canvas.drawLine(
        Offset(size.width * 0.50, y1),
        Offset(size.width * 0.50, y1 + 9),
        dashPaint,
      );
    }

    // Glowing green guided path + animated moving chevron
    final guidePath = Path();
    if (diagramType == JunctionDiagramType.elevatedRampRight) {
      guidePath
        ..moveTo(size.width * 0.62, size.height - 6)
        ..quadraticBezierTo(size.width * 0.66, size.height * 0.52, size.width * 0.92, 32);
    } else if (diagramType == JunctionDiagramType.elevatedRampLeft) {
      guidePath
        ..moveTo(size.width * 0.38, size.height - 6)
        ..quadraticBezierTo(size.width * 0.34, size.height * 0.52, size.width * 0.08, 32);
    } else if (diagramType == JunctionDiagramType.roundabout) {
      guidePath
        ..moveTo(size.width * 0.50, size.height - 6)
        ..quadraticBezierTo(size.width * 0.68, size.height * 0.54, size.width * 0.52, 18);
    } else {
      guidePath
        ..moveTo(size.width * 0.43, size.height - 6)
        ..lineTo(size.width * 0.46, 20);
    }

    final glowPaint = Paint()
      ..color = AppTheme.neonGreen.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 14;
    final corePaint = Paint()
      ..color = AppTheme.neonGreen
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5;

    canvas.drawPath(guidePath, glowPaint);
    canvas.drawPath(guidePath, corePaint);

    // Animated pulse dot traveling along guide path
    final metrics = guidePath.computeMetrics().toList();
    if (metrics.isNotEmpty) {
      final metric = metrics.first;
      final tangent = metric.getTangentForOffset(metric.length * flowPhase);
      if (tangent != null) {
        canvas.drawCircle(
          tangent.position,
          6,
          Paint()..color = Colors.white,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Junction3DPainter oldDelegate) =>
      oldDelegate.flowPhase != flowPhase || oldDelegate.diagramType != diagramType;
}
