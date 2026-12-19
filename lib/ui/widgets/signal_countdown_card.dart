import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/traffic_signal.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class SignalCountdownCard extends StatelessWidget {
  final bool compact;
  final double? maxWidth;

  const SignalCountdownCard({super.key, this.compact = false, this.maxWidth});

  Color _stateColor(SignalLightState state) {
    switch (state) {
      case SignalLightState.green:
        return AppTheme.neonGreen;
      case SignalLightState.yellow:
        return AppTheme.neonAmber;
      case SignalLightState.red:
        return AppTheme.signalRed;
    }
  }

  String _stateLabel(SignalLightState state, NavigationProvider nav) {
    switch (state) {
      case SignalLightState.green:
        return nav.tr("GREEN");
      case SignalLightState.yellow:
        return nav.tr("YELLOW");
      case SignalLightState.red:
        return nav.tr("RED");
    }
  }

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    if (!navProvider.showSignalsOverlay) return const SizedBox.shrink();

    final signal = navProvider.nextTrafficSignal;
    final upcoming = navProvider.upcomingSignals;
    final distMeters = navProvider.distanceToNextSignalMeters;
    final gw = navProvider.greenWaveAdvisory;

    if (signal == null) return const SizedBox.shrink();

    final statusColor = AppTheme.crispAccent(context, _stateColor(signal.currentState));
    final nextColor = AppTheme.crispAccent(context, _stateColor(signal.nextPhaseState));
    final stateLabel = _stateLabel(signal.currentState, navProvider);
    final nextLabel = _stateLabel(signal.nextPhaseState, navProvider);
    final cardWidth = maxWidth ?? (compact ? 280.0 : 335.0);
    final isExplore = !navProvider.hasActiveRoute && !navProvider.isInDriveMode;

    return Container(
      width: cardWidth,
      padding: EdgeInsets.all(compact ? 12 : 16),
      decoration: AppTheme.glassCardDecoration(
        context: context,
        glowColor: statusColor,
        showGlow: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header: Junction name & distance + All Signals button
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.traffic_rounded, color: statusColor, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      navProvider.tr(signal.junctionName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.inkPrimary(context),
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      isExplore
                          ? "$distMeters m · ${navProvider.tr("Nearest Live Signal")}"
                          : "$distMeters m · ${navProvider.tr(gw.adviceText)}",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.crispAccent(
                          context,
                          isExplore
                              ? AppTheme.cyberBlue
                              : (gw.waitCycles == 0 ? AppTheme.neonGreen : AppTheme.neonAmber),
                        ),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: statusColor.withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 5.5,
                      height: 5.5,
                      decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      "LIVE",
                      style: TextStyle(
                        color: AppTheme.inkPrimary(context),
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: navProvider.toggleAllSignalsBoard,
                tooltip: navProvider.tr("All Signals"),
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  navProvider.showAllSignalsBoard
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.format_list_numbered_rounded,
                  color: AppTheme.crispAccent(context, AppTheme.cyberBlue),
                  size: 20,
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),
          Divider(color: AppTheme.dividerColor(context), height: 1),
          const SizedBox(height: 10),

          // Primary Signal Countdown Ring + Green Wave Speed Band
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SizedBox(
                width: compact ? 58 : 68,
                height: compact ? 58 : 68,
                child: CustomPaint(
                  painter: _CountdownRingPainter(
                    progress: signal.phaseProgress,
                    color: statusColor,
                    trackColor: AppTheme.subtleBorder(context, alpha: 0.16),
                  ),
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      transitionBuilder: (child, anim) =>
                          ScaleTransition(scale: anim, child: child),
                      child: Column(
                        key: ValueKey('${signal.id}_${signal.remainingSeconds}'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "${signal.remainingSeconds}s",
                            style: TextStyle(
                              color: statusColor,
                              fontSize: compact ? 20 : 23,
                              fontWeight: FontWeight.w900,
                              height: 1.0,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          Text(
                            stateLabel,
                            style: TextStyle(
                              color: statusColor.withValues(alpha: 0.85),
                              fontSize: 7.5,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 8),

              // Green Wave Speed Band Pill
              Flexible(
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 10 : 12,
                    vertical: compact ? 6 : 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.neonGreen.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.neonGreen.withValues(alpha: 0.85),
                      width: 1.2,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.waves_rounded, color: AppTheme.neonGreen, size: 13),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              navProvider.tr("GREEN WAVE"),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppTheme.neonGreen,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          gw.recommendedSpeedKmH > 0
                              ? "${gw.minSpeedKmH}–${gw.maxSpeedKmH} km/h"
                              : "0 km/h",
                          style: TextStyle(
                            color: AppTheme.inkPrimary(context),
                            fontSize: compact ? 14 : 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      Text(
                        "Next: $nextLabel (${signal.nextPhaseDuration}s)",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: nextColor.withValues(alpha: 0.92),
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          // Live Phase Progress & Cycle Breakdown Bar
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: signal.phaseProgress,
                    minHeight: 4.5,
                    backgroundColor: AppTheme.subtleFill(context, alpha: 0.08),
                    valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                "${signal.roadClass.isNotEmpty ? '${signal.roadClass.toUpperCase()} · ' : ''}Cycle ${signal.totalCycleSeconds}s",
                style: TextStyle(
                  color: AppTheme.inkMuted(context),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Live Independent Lane Signals & Permitted Movement Directions
          if (signal.laneSignals.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.subtleFill(context, alpha: 0.045),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.subtleBorder(context, alpha: 0.12)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          navProvider.tr("ALLOWED DIRECTIONS").toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.inkMuted(context),
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: (signal.permittedGreenLanes.isNotEmpty
                                    ? AppTheme.neonGreen
                                    : statusColor)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            signal.permittedMovementSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: signal.permittedGreenLanes.isNotEmpty
                                  ? AppTheme.neonGreen
                                  : statusColor,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: signal.laneSignals.map((laneSig) {
                      final lColor = AppTheme.crispAccent(context, _stateColor(laneSig.state));
                      final isGo = laneSig.state == SignalLightState.green;
                      IconData lIcon = Icons.arrow_upward_rounded;
                      String shortLabel = 'Thru';
                      if (laneSig.laneName.contains("Left")) {
                        lIcon = Icons.turn_left_rounded;
                        shortLabel = 'Left';
                      } else if (laneSig.laneName.contains("Right")) {
                        lIcon = Icons.turn_right_rounded;
                        shortLabel = 'Right';
                      }

                      return Expanded(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
                          decoration: BoxDecoration(
                            color: isGo
                                ? AppTheme.neonGreen.withValues(alpha: 0.14)
                                : AppTheme.subtleFill(context, alpha: 0.045),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isGo
                                  ? AppTheme.crispAccent(context, AppTheme.neonGreen).withValues(alpha: 0.7)
                                  : lColor.withValues(alpha: 0.25),
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(lIcon, color: lColor, size: 15),
                                const SizedBox(width: 4),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      shortLabel,
                                      style: TextStyle(
                                        color: isGo
                                            ? AppTheme.inkPrimary(context)
                                            : AppTheme.inkSecondary(context),
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w700,
                                        height: 1.0,
                                      ),
                                    ),
                                    Text(
                                      "${laneSig.remainingSeconds}s",
                                      style: TextStyle(
                                        color: lColor,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 11.5,
                                        height: 1.1,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),

          // Multi-Signal Sequence Strip ("Next 3 Signals" ahead)
          if (upcoming.length > 1) ...[
            const SizedBox(height: 10),
            Text(
              navProvider.tr("Upcoming Signals").toUpperCase(),
              style: TextStyle(
                color: AppTheme.inkMuted(context),
                fontSize: 9,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: upcoming.skip(1).take(3).map((sig) {
                final c = AppTheme.crispAccent(context, _stateColor(sig.currentState));
                return Expanded(
                  child: Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: c.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: c.withValues(alpha: 0.45)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              "${sig.remainingSeconds}s",
                              style: TextStyle(
                                color: c,
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          navProvider.tr(sig.junctionName),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.inkSecondary(context),
                            fontSize: 9,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color trackColor;

  const _CountdownRingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 4;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5;
    canvas.drawCircle(center, radius, trackPaint);

    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -pi / 2,
      2 * pi * progress,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CountdownRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
