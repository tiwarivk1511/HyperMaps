import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/traffic_signal.dart';
import '../../providers/navigation_provider.dart';
import '../../services/simulation_service.dart';
import '../theme/app_theme.dart';

class AllSignalsDrawer extends StatelessWidget {
  const AllSignalsDrawer({super.key});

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

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    if (!navProvider.showAllSignalsBoard) return const SizedBox.shrink();

    final anchor = navProvider.hasActiveRoute || navProvider.isLiveGpsTracking
        ? navProvider.vehiclePosition
        : navProvider.mapCenter;
    final rawSignals = navProvider.activeSignals;
    int distCmp(TrafficSignalNode a, TrafficSignalNode b) {
      final da = SimulationService.calculateDistanceMeters(anchor, a.location);
      final db = SimulationService.calculateDistanceMeters(anchor, b.location);
      return da.compareTo(db);
    }

    final List<TrafficSignalNode> signals;
    if (navProvider.hasActiveRoute) {
      final onRoute = rawSignals.where((s) => navProvider.isRouteSignal(s.id)).toList();
      final offRoute = rawSignals.where((s) => !navProvider.isRouteSignal(s.id)).toList()
        ..sort(distCmp);
      signals = [...onRoute, ...offRoute];
    } else {
      signals = List<TrafficSignalNode>.from(rawSignals)..sort(distCmp);
    }
    final progress = navProvider.routeProgress;

    return Container(
      width: 335,
      constraints: const BoxConstraints(maxHeight: 280),
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.glassCardDecoration(
        context: context,
        glowColor: AppTheme.logoAzure,
        showGlow: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.traffic_rounded,
                  color: AppTheme.crispAccent(context, AppTheme.cyberBlue), size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  "${navProvider.tr("All Signals")} (${signals.length})",
                  style: TextStyle(
                    color: AppTheme.inkPrimary(context),
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
              IconButton(
                onPressed: navProvider.toggleAllSignalsBoard,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded,
                    color: AppTheme.inkSecondary(context), size: 18),
              ),
            ],
          ),
          Divider(color: AppTheme.dividerColor(context), height: 10),
          if (signals.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                "No traffic signals in the visible map area. Pan or zoom to update.",
                style: TextStyle(color: AppTheme.inkSecondary(context), fontSize: 11),
              ),
            )
          else
            Flexible(
              child: ListView.separated(
              shrinkWrap: true,
              itemCount: signals.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final sig = signals[index];
                final c = AppTheme.crispAccent(context, _stateColor(sig.currentState));
                final isOnRoute = navProvider.isRouteSignal(sig.id);
                final isPassed = isOnRoute && sig.routeProgress < progress - 0.005;
                final isNext = navProvider.nextTrafficSignal?.id == sig.id;
                final distMeters = SimulationService.calculateDistanceMeters(
                  navProvider.hasActiveRoute || navProvider.isLiveGpsTracking
                      ? navProvider.vehiclePosition
                      : navProvider.mapCenter,
                  sig.location,
                ).round();

                return AnimatedOpacity(
                  opacity: isPassed ? 0.45 : 1.0,
                  duration: const Duration(milliseconds: 250),
                  child: InkWell(
                    onTap: () => navProvider.focusOnLocation(sig.location, zoom: 17.0),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: isNext
                            ? c.withValues(alpha: 0.12)
                            : AppTheme.subtleFill(context, alpha: 0.045),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isNext
                              ? c
                              : AppTheme.subtleBorder(context, alpha: 0.13),
                          width: isNext ? 1.4 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            decoration: BoxDecoration(
                              color: c.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: c),
                            ),
                            alignment: Alignment.center,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  "${sig.remainingSeconds}s",
                                  style: TextStyle(
                                    color: c,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12,
                                    height: 1.0,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  sig.currentState.name.toUpperCase(),
                                  style: TextStyle(
                                    color: c.withValues(alpha: 0.9),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 7,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  navProvider.tr(sig.junctionName),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppTheme.inkPrimary(context),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (navProvider.hasActiveRoute) ...[
                                  const SizedBox(height: 2),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: (isOnRoute ? AppTheme.neonGreen : AppTheme.cyberBlue)
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      isOnRoute ? "ON ROUTE" : "CITY",
                                      style: TextStyle(
                                        color: AppTheme.crispAccent(
                                          context,
                                          isOnRoute ? AppTheme.neonGreen : AppTheme.cyberBlue,
                                        ),
                                        fontSize: 8,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 2),
                                Text(
                                  isPassed
                                      ? "Passed"
                                      : "$distMeters m · → ${sig.nextPhaseState.name.toUpperCase()} (${sig.nextPhaseDuration}s) · ${sig.permittedMovementSummary}",
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppTheme.inkSecondary(context),
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (sig.laneSignals.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppTheme.subtleFill(context, alpha: 0.05),
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(color: AppTheme.subtleBorder(context, alpha: 0.12)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: sig.laneSignals.map((lane) {
                                  IconData icon = Icons.arrow_upward_rounded;
                                  if (lane.laneName.contains('Left')) {
                                    icon = Icons.turn_left_rounded;
                                  } else if (lane.laneName.contains('Right')) {
                                    icon = Icons.turn_right_rounded;
                                  }
                                  final color = lane.state == SignalLightState.green
                                      ? AppTheme.crispAccent(context, AppTheme.neonGreen)
                                      : (lane.state == SignalLightState.yellow
                                          ? AppTheme.crispAccent(context, AppTheme.neonAmber)
                                          : AppTheme.inkMuted(context).withValues(alpha: 0.45));
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 1),
                                    child: Icon(icon, size: 13, color: color),
                                  );
                                }).toList(),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
