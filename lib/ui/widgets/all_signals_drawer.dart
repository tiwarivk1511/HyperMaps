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

    final signals = navProvider.activeSignals;
    final progress = navProvider.routeProgress;

    return Container(
      width: 335,
      constraints: const BoxConstraints(maxHeight: 280),
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.glassCardDecoration(
        glowColor: AppTheme.cyberBlue,
        showGlow: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.traffic_rounded, color: AppTheme.cyberBlue, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  "${navProvider.tr("All Signals")} (${signals.length})",
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
              IconButton(
                onPressed: navProvider.toggleAllSignalsBoard,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
              ),
            ],
          ),
          const Divider(color: AppTheme.surfaceBorder, height: 10),
          if (signals.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                "Scanning live OpenStreetMap signals around viewport...",
                style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11),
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
                final c = _stateColor(sig.currentState);
                final isPassed = sig.routeProgress < progress - 0.005;
                final isNext = navProvider.nextTrafficSignal?.id == sig.id;
                final distMeters = SimulationService.calculateDistanceMeters(
                  navProvider.vehiclePosition,
                  sig.location,
                ).round();

                return AnimatedOpacity(
                  opacity: isPassed ? 0.45 : 1.0,
                  duration: const Duration(milliseconds: 250),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: isNext
                          ? c.withValues(alpha: 0.14)
                          : Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isNext ? c : Colors.white12,
                        width: isNext ? 1.4 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(
                            color: c.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: c),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            "${sig.remainingSeconds}s",
                            style: TextStyle(
                              color: c,
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                            ),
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
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                isPassed
                                    ? "Passed"
                                    : "$distMeters m · ${sig.laneSignals.map((l) => '${l.laneName[0]}:${l.remainingSeconds}s').join('  ')}",
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.65),
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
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
