import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/lane_info.dart';
import '../../models/navigation_route.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class LaneGuidanceBar extends StatelessWidget {
  final double maxWidth;
  final bool compact;

  const LaneGuidanceBar({
    super.key,
    this.maxWidth = 460,
    this.compact = false,
  });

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

  String _trafficBadgeText(CongestionLevel level, NavigationProvider nav) {
    switch (level) {
      case CongestionLevel.freeFlow:
        return nav.tr("FREE");
      case CongestionLevel.moderate:
        return nav.tr("SLOW");
      case CongestionLevel.heavy:
        return nav.tr("HEAVY");
      case CongestionLevel.gridlock:
        return nav.tr("JAM");
    }
  }

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final laneGuidance = navProvider.activeLaneGuidance;

    if (laneGuidance == null) return const SizedBox.shrink();

    final trafficColor = navProvider.aheadTrafficLevel.color;
    final trafficBadge = _trafficBadgeText(navProvider.aheadTrafficLevel, navProvider);

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 14,
          vertical: compact ? 8 : 10,
        ),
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
                Icon(
                  Icons.alt_route_rounded,
                  color: AppTheme.cyberBlue,
                  size: compact ? 16 : 18,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    navProvider.tr(laneGuidance.instruction),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: compact ? 12 : 13,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: trafficColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: trafficColor.withValues(alpha: 0.6)),
                  ),
                  child: Text(
                    trafficBadge,
                    style: TextStyle(
                      color: trafficColor,
                      fontWeight: FontWeight.w900,
                      fontSize: 9.5,
                    ),
                  ),
                ),
                if (!compact) ...[
                  const SizedBox(width: 6),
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
              ],
            ),
            SizedBox(height: compact ? 6 : 8),
            Container(
              padding: EdgeInsets.symmetric(
                vertical: compact ? 5 : 8,
                horizontal: compact ? 6 : 10,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.52),
                borderRadius: BorderRadius.circular(10),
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
                      margin: const EdgeInsets.symmetric(horizontal: 2.5),
                      padding: EdgeInsets.symmetric(
                        vertical: compact ? 4 : 7,
                        horizontal: 3,
                      ),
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
                              : (isTidal
                                  ? AppTheme.neonAmber.withValues(alpha: 0.6)
                                  : Colors.white12),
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
                            size: compact ? (isRec ? 19 : 16) : (isRec ? 24 : 20),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            lane.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isRec ? Colors.white : Colors.white54,
                              fontSize: compact ? 8.5 : 9,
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
