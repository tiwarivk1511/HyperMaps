import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/navigation_route.dart';
import '../../models/traffic_signal.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class TrafficAndTollStrip extends StatelessWidget {
  final double maxWidth;
  final bool compact;

  const TrafficAndTollStrip({
    super.key,
    this.maxWidth = 480,
    this.compact = false,
  });

  String _formatDist(int meters) {
    if (meters >= 1000) {
      return "${(meters / 1000).toStringAsFixed(1)} km";
    }
    return "$meters m";
  }

  Color _signalColor(SignalLightState state) {
    switch (state) {
      case SignalLightState.green:
        return AppTheme.neonGreen;
      case SignalLightState.yellow:
        return AppTheme.neonAmber;
      case SignalLightState.red:
        return AppTheme.signalRed;
    }
  }

  String _trafficShortLabel(CongestionLevel level, NavigationProvider nav) {
    switch (level) {
      case CongestionLevel.freeFlow:
        return nav.tr("Free Flow");
      case CongestionLevel.moderate:
        return nav.tr("Moderate Traffic");
      case CongestionLevel.heavy:
        return nav.tr("Heavy Traffic");
      case CongestionLevel.gridlock:
        return nav.tr("Gridlock");
    }
  }

  @override
  Widget build(BuildContext context) {
    final nav = Provider.of<NavigationProvider>(context);
    if (!nav.hasActiveRoute && !nav.isInDriveMode) {
      return const SizedBox.shrink();
    }

    final trafficColor = nav.aheadTrafficLevel.color;
    final trafficLabel = compact
        ? _trafficShortLabel(nav.aheadTrafficLevel, nav)
        : nav.tr(nav.trafficStatusText);

    final nextSig = nav.nextTrafficSignal;
    final nextToll = nav.nextTollPlaza;
    final currentLimit = nav.currentRoadSpeedLimitKmH;
    final isOverLimit = nav.isOverSpeedLimit;
    final camCount = nav.upcomingSpeedCameras.length;
    final divCount = nav.upcomingDiversions.length;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 12,
          vertical: compact ? 6 : 8,
        ),
        decoration: AppTheme.glassCardDecoration(
          context: context,
          glowColor: divCount > 0 || isOverLimit
              ? AppTheme.signalRed
              : (nextToll != null && nextToll.distanceMeters <= 1500
                  ? AppTheme.neonAmber
                  : trafficColor),
          showGlow: true,
          borderRadius: 12,
        ),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            // 1. Real-Time Traffic Status
            _InfoBadge(
              icon: Icons.speed_rounded,
              color: trafficColor,
              label: "${nav.tr("Traffic")}: $trafficLabel",
              isLivePulse: true,
            ),

            // 2. Speed Limit + Live Speed Cameras & Diversions Summary (tap to open Board)
            InkWell(
              onTap: nav.toggleHazardsBoard,
              borderRadius: BorderRadius.circular(8),
              child: _InfoBadge(
                icon: divCount > 0 ? Icons.alt_route_rounded : Icons.radar_rounded,
                color: isOverLimit
                    ? AppTheme.signalRed
                    : (divCount > 0 ? AppTheme.neonAmber : AppTheme.cyberBlue),
                label: divCount > 0
                    ? "${nav.tr("Limit")} $currentLimit · $camCount Cam · $divCount Div"
                    : "${nav.tr("Limit")} $currentLimit · $camCount Cam",
              ),
            ),

            // 3. Upcoming Traffic Signal + Distance
            if (nextSig != null)
              InkWell(
                onTap: nav.toggleAllSignalsBoard,
                borderRadius: BorderRadius.circular(8),
                child: _InfoBadge(
                  icon: Icons.traffic_rounded,
                  color: _signalColor(nextSig.currentState),
                  label:
                      "${nextSig.remainingSeconds}s · ${_formatDist(nav.distanceToNextSignalMeters)}",
                ),
              )
            else
              _InfoBadge(
                icon: Icons.traffic_rounded,
                color: AppTheme.inkMuted(context),
                label: nav.tr("0 Signals Ahead"),
              ),

            // 4. Upcoming Toll Plaza / Booth + Distance
            if (nextToll != null)
              _InfoBadge(
                icon: Icons.toll_rounded,
                color: nextToll.distanceMeters <= 1500
                    ? AppTheme.neonAmber
                    : AppTheme.deepPurpleAccent,
                label:
                    "${nextToll.plaza.name} · ${_formatDist(nextToll.distanceMeters)}",
              )
            else
              _InfoBadge(
                icon: Icons.toll_rounded,
                color: AppTheme.neonGreen,
                label: nav.tr("No Tolls Ahead"),
              ),
          ],
        ),
      ),
    );
  }
}

class _InfoBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final bool isLivePulse;

  const _InfoBadge({
    required this.icon,
    required this.color,
    required this.label,
    this.isLivePulse = false,
  });

  @override
  Widget build(BuildContext context) {
    final crisp = AppTheme.crispAccent(context, color);
    final light = AppTheme.isLight(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: crisp.withValues(alpha: light ? 0.11 : 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: crisp.withValues(alpha: light ? 0.42 : 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isLivePulse) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: crisp,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: crisp.withValues(alpha: 0.65), blurRadius: 5)],
              ),
            ),
            const SizedBox(width: 5),
          ] else ...[
            Icon(icon, color: crisp, size: 13),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppTheme.inkPrimary(context),
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
