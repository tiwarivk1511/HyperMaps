import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/navigation_route.dart';
import '../../models/traffic_signal.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class RouteProgressLightBar extends StatelessWidget {
  final double maxWidth;

  const RouteProgressLightBar({super.key, this.maxWidth = 680});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final route = navProvider.activeRoute;
    if (route == null) return const SizedBox.shrink();

    final progress = navProvider.routeProgress;
    final etaStr = DateFormat('HH:mm').format(navProvider.estimatedArrivalTime);
    final light = AppTheme.isLight(context);
    final green = AppTheme.crispAccent(context, AppTheme.neonGreen);

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: AppTheme.glassCardDecoration(
          context: context,
          glowColor: AppTheme.logoRoyalBlue,
          opacity: light ? 0.96 : 0.90,
          borderRadius: 14,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ETA + Remaining Distance + Active Signals Count
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Text(
                        "${navProvider.remainingDistanceKm.toStringAsFixed(1)} km",
                        style: TextStyle(
                          color: AppTheme.inkPrimary(context),
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          "· ${navProvider.remainingMinutes} min",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: green,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  "${navProvider.tr("ETA")} $etaStr",
                  style: TextStyle(
                    color: AppTheme.inkSecondary(context),
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Signature Congestion Light-Pillar Bar with Live Signal Dots
            LayoutBuilder(
              builder: (context, constraints) {
                final barWidth = constraints.maxWidth;
                return SizedBox(
                  height: 16,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: SizedBox(
                          height: 8,
                          width: barWidth,
                          child: Row(
                            children: route.segments.map((seg) {
                              final flex = (seg.lengthKm * 100).round().clamp(1, 1000);
                              return Expanded(
                                flex: flex,
                                child: Container(color: seg.congestion.color),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                      // Passed mask overlay
                      Container(
                        height: 8,
                        width: barWidth * progress,
                        decoration: BoxDecoration(
                          color: light
                              ? Colors.white.withValues(alpha: 0.58)
                              : Colors.black.withValues(alpha: 0.55),
                          borderRadius: const BorderRadius.horizontal(left: Radius.circular(6)),
                        ),
                      ),
                      // Traffic signal dots along route
                      ...navProvider.routeSignals.map((sig) {
                        final leftPos = (barWidth * sig.routeProgress).clamp(4.0, barWidth - 10.0);
                        final sigColor = sig.currentState == SignalLightState.green
                            ? AppTheme.neonGreen
                            : (sig.currentState == SignalLightState.yellow
                                ? AppTheme.neonAmber
                                : AppTheme.signalRed);
                        return Positioned(
                          left: leftPos,
                          child: Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: sigColor,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.black, width: 1),
                            ),
                          ),
                        );
                      }),
                      // Moving vehicle cursor
                      Positioned(
                        left: (barWidth * progress - 7).clamp(0.0, barWidth - 14.0),
                        child: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppTheme.cyberBlue, width: 2.5),
                            boxShadow: const [
                              BoxShadow(color: AppTheme.cyberBlue, blurRadius: 8),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
