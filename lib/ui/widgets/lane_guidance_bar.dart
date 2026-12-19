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

    final light = AppTheme.isLight(context);
    final crispBlue = AppTheme.crispAccent(context, AppTheme.cyberBlue);
    final crispTraffic = AppTheme.crispAccent(context, trafficColor);
    final crispGreen = AppTheme.crispAccent(context, AppTheme.neonGreen);
    final crispAmber = AppTheme.crispAccent(context, AppTheme.neonAmber);

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 14,
          vertical: compact ? 8 : 10,
        ),
        decoration: AppTheme.glassCardDecoration(
          context: context,
          glowColor: AppTheme.logoRoyalBlue,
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
                  color: crispBlue,
                  size: compact ? 16 : 18,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    navProvider.tr(laneGuidance.instruction),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.inkPrimary(context),
                      fontWeight: FontWeight.bold,
                      fontSize: compact ? 12 : 13,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: crispTraffic.withValues(alpha: light ? 0.12 : 0.16),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: crispTraffic.withValues(alpha: 0.55)),
                  ),
                  child: Text(
                    trafficBadge,
                    style: TextStyle(
                      color: crispTraffic,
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
                      color: crispBlue.withValues(alpha: light ? 0.12 : 0.18),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      navProvider.tr("Lane Guidance"),
                      style: TextStyle(
                        color: crispBlue,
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
                color: light
                    ? const Color(0xFFF1F5F9)
                    : Colors.black.withValues(alpha: 0.52),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.subtleBorder(context, alpha: 0.14)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: laneGuidance.lanes.map((lane) {
                  final isRec = lane.isRecommended;
                  final isBus = lane.isBusOnly;
                  final isTidal = lane.isTidal;

                  final Color laneColor = isRec
                      ? crispGreen
                      : (isBus
                          ? AppTheme.signalRed
                          : (isTidal ? crispAmber : AppTheme.inkMuted(context)));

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
                            ? crispGreen.withValues(alpha: light ? 0.14 : 0.18)
                            : (isTidal
                                ? crispAmber.withValues(alpha: 0.10)
                                : Colors.transparent),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isRec
                              ? crispGreen
                              : (isTidal
                                  ? crispAmber.withValues(alpha: 0.6)
                                  : AppTheme.subtleBorder(context, alpha: 0.16)),
                          width: isRec ? 1.8 : 1.0,
                        ),
                        boxShadow: isRec
                            ? [
                                BoxShadow(
                                  color: crispGreen.withValues(alpha: 0.24),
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
                              color: isRec
                                  ? AppTheme.inkPrimary(context)
                                  : AppTheme.inkSecondary(context),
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
