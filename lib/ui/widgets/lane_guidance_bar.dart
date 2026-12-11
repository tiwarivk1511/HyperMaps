import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/lane_info.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class LaneGuidanceBar extends StatelessWidget {
  final double maxWidth;

  const LaneGuidanceBar({super.key, this.maxWidth = 460});

  IconData _getLaneIcon(LaneType type) {
    switch (type) {
      case LaneType.leftOnly:
        return Icons.turn_left_rounded;
      case LaneType.leftStraight:
        return Icons.call_split_rounded;
      case LaneType.straightOnly:
        return Icons.arrow_upward_rounded;
      case LaneType.rightStraight:
        return Icons.merge_rounded;
      case LaneType.rightOnly:
        return Icons.turn_right_rounded;
      case LaneType.busLane:
        return Icons.directions_bus_rounded;
      case LaneType.reversibleLane:
        return Icons.swap_vert_rounded;
      case LaneType.uTurn:
        return Icons.u_turn_left_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final laneGuidance = navProvider.activeLaneGuidance;

    if (laneGuidance == null) return const SizedBox.shrink();

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: AppTheme.glassCardDecoration(
          glowColor: AppTheme.cyberBlue,
          showGlow: true,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.alt_route_rounded, color: AppTheme.cyberBlue, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    navProvider.tr(laneGuidance.instruction),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.cyberBlue.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    navProvider.tr("Lane Guidance"),
                    style: const TextStyle(
                      color: AppTheme.cyberBlue,
                      fontWeight: FontWeight.bold,
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.52),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.surfaceBorder),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: laneGuidance.lanes.map((lane) {
                  final isRec = lane.isRecommended;
                  final isBus = lane.isBusOnly;
                  final isTidal = lane.isTidal;

                  final Color laneColor = isRec
                      ? AppTheme.neonGreen
                      : (isBus
                          ? AppTheme.signalRed
                          : (isTidal ? AppTheme.neonAmber : Colors.white30));

                  return Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 280),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                      decoration: BoxDecoration(
                        color: isRec
                            ? AppTheme.neonGreen.withValues(alpha: 0.18)
                            : (isTidal
                                ? AppTheme.neonAmber.withValues(alpha: 0.10)
                                : Colors.transparent),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isRec
                              ? AppTheme.neonGreen
                              : (isTidal ? AppTheme.neonAmber.withValues(alpha: 0.6) : Colors.white12),
                          width: isRec ? 1.8 : 1.0,
                        ),
                        boxShadow: isRec
                            ? [
                                BoxShadow(
                                  color: AppTheme.neonGreen.withValues(alpha: 0.28),
                                  blurRadius: 8,
                                ),
                              ]
                            : null,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _getLaneIcon(lane.type),
                            color: laneColor,
                            size: isRec ? 24 : 20,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            lane.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isRec ? Colors.white : Colors.white54,
                              fontSize: 9,
                              fontWeight: isRec ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
