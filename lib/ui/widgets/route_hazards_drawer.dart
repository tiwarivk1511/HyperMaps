import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/road_incident.dart';
import '../../models/speed_camera.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class RouteHazardsDrawer extends StatelessWidget {
  const RouteHazardsDrawer({super.key});

  String _fmtDist(int meters) {
    if (meters >= 1000) {
      return "${(meters / 1000).toStringAsFixed(1)} km";
    }
    return "$meters m";
  }

  @override
  Widget build(BuildContext context) {
    final nav = Provider.of<NavigationProvider>(context);
    if (!nav.showHazardsBoard) return const SizedBox.shrink();

    final tabIndex = nav.hazardsTabIndex.clamp(0, 2);
    final cameras = nav.upcomingSpeedCameras;
    final limits = nav.visibleSpeedLimitZones;
    final diversions = nav.upcomingDiversions;

    return Container(
      width: 336,
      constraints: const BoxConstraints(maxHeight: 400),
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.glassCardDecoration(
        glowColor: AppTheme.neonAmber,
        showGlow: true,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with Live Sync Status & Refresh Button
          Row(
            children: [
              const Icon(Icons.radar_rounded, color: AppTheme.neonAmber, size: 18),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nav.tr("Radars, Speed Limits & Diversions"),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5,
                      ),
                    ),
                    Text(
                      nav.liveSyncStatusText,
                      style: TextStyle(
                        color: nav.isLiveSyncing ? AppTheme.cyberBlue : AppTheme.neonGreen,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: nav.isLiveSyncing
                    ? null
                    : () => nav.refreshAllLiveSafetyData(forceRefresh: true),
                tooltip: "Refresh Live Data",
                visualDensity: VisualDensity.compact,
                icon: nav.isLiveSyncing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, color: AppTheme.cyberBlue, size: 18),
              ),
              IconButton(
                onPressed: nav.toggleHazardsBoard,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
              ),
            ],
          ),

          const SizedBox(height: 8),

          // Category Tabs
          Row(
            children: [
              _tabPill(
                nav: nav,
                index: 0,
                activeIndex: tabIndex,
                label: "Cams (${cameras.length})",
                color: AppTheme.signalRed,
              ),
              const SizedBox(width: 5),
              _tabPill(
                nav: nav,
                index: 1,
                activeIndex: tabIndex,
                label: "Limits (${limits.length})",
                color: AppTheme.cyberBlue,
              ),
              const SizedBox(width: 5),
              _tabPill(
                nav: nav,
                index: 2,
                activeIndex: tabIndex,
                label: "Diversions (${diversions.length})",
                color: AppTheme.neonAmber,
              ),
            ],
          ),

          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  "${nav.tr("Current Limit")}: ${nav.currentRoadSpeedLimitKmH} km/h",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.cyberBlue,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: nav.toggleAutoRefresh,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: (nav.autoRefreshEnabled ? AppTheme.neonGreen : Colors.white24)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: nav.autoRefreshEnabled ? AppTheme.neonGreen : Colors.white24,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        nav.autoRefreshEnabled
                            ? Icons.sync_rounded
                            : Icons.sync_disabled_rounded,
                        color: nav.autoRefreshEnabled ? AppTheme.neonGreen : Colors.white54,
                        size: 12,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        nav.autoRefreshEnabled ? "Auto-Sync ON" : "Auto-Sync OFF",
                        style: TextStyle(
                          color: nav.autoRefreshEnabled ? AppTheme.neonGreen : Colors.white54,
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          Flexible(
            child: tabIndex == 0
                ? _buildCamerasList(nav, cameras)
                : (tabIndex == 1
                    ? _buildSpeedLimitsList(nav, limits)
                    : _buildDiversionsList(nav, diversions)),
          ),
        ],
      ),
    );
  }

  Widget _tabPill({
    required NavigationProvider nav,
    required int index,
    required int activeIndex,
    required String label,
    required Color color,
  }) {
    final active = activeIndex == index;
    return Expanded(
      child: InkWell(
        onTap: () => nav.setHazardsTabIndex(index),
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? color.withValues(alpha: 0.22) : Colors.black.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: active ? color : Colors.white12),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? color : Colors.white70,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCamerasList(
    NavigationProvider nav,
    List<({SpeedCamera camera, int distanceMeters})> cameras,
  ) {
    if (cameras.isEmpty) {
      return _emptyState(
        Icons.verified_rounded,
        "No speed cameras detected ahead on this corridor.",
        AppTheme.neonGreen,
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      itemCount: cameras.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, idx) {
        final item = cameras[idx];
        final cam = item.camera;
        final isOver = nav.vehicleSpeedKmH > cam.speedLimitKmH;
        final accent = isOver ? AppTheme.signalRed : AppTheme.cyberBlue;

        return InkWell(
          onTap: () => nav.focusOnLocation(cam.location),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.38),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: accent.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.signalRed, width: 2.8),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    "${cam.speedLimitKmH}",
                    style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w900,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cam.isConcealed ? "HIDDEN: ${cam.title}" : cam.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: cam.isConcealed ? AppTheme.neonAmber : Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        "${cam.type.displayLabel}${cam.roadName.isNotEmpty ? ' · ${cam.roadName}' : ''}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.68),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _fmtDist(item.distanceMeters),
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w900,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSpeedLimitsList(NavigationProvider nav, List zones) {
    if (zones.isEmpty) {
      return _emptyState(
        Icons.speed_rounded,
        "Default road limit: ${nav.currentRoadSpeedLimitKmH} km/h. Pan or plan route for detailed zones.",
        AppTheme.cyberBlue,
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      itemCount: zones.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, idx) {
        final zone = zones[idx];
        return InkWell(
          onTap: () => nav.focusOnLocation(zone.location),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.38),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: (zone.isSchoolOrHospitalZone ? AppTheme.neonAmber : AppTheme.cyberBlue)
                    .withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.signalRed, width: 2.8),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    "${zone.speedLimitKmH}",
                    style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w900,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        zone.roadName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        zone.isSchoolOrHospitalZone
                            ? "${zone.source} · School/Hospital Zone"
                            : zone.source,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.65),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  "${zone.speedLimitKmH} km/h",
                  style: const TextStyle(
                    color: AppTheme.cyberBlue,
                    fontWeight: FontWeight.w900,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDiversionsList(
    NavigationProvider nav,
    List<({RoadIncident incident, int distanceMeters})> diversions,
  ) {
    if (diversions.isEmpty) {
      return _emptyState(
        Icons.check_circle_outline_rounded,
        "No road diversions or closures reported along this corridor.",
        AppTheme.neonGreen,
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      itemCount: diversions.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, idx) {
        final item = diversions[idx];
        final inc = item.incident;
        return InkWell(
          onTap: () => nav.focusOnLocation(inc.location),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.38),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: inc.type.color.withValues(alpha: 0.55)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(inc.type.icon, color: inc.type.color, size: 17),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        inc.roadName.isNotEmpty
                            ? "${inc.type.label} · ${inc.roadName}"
                            : inc.type.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: inc.type.color,
                          fontWeight: FontWeight.w800,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                    Text(
                      _fmtDist(item.distanceMeters),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  inc.detourInstruction.isNotEmpty ? inc.detourInstruction : inc.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 10.5,
                  ),
                ),
                if (nav.hasActiveRoute && inc.type.isDiversionOrClosure) ...[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      onPressed: () => nav.rerouteAroundDiversion(inc),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.neonAmber,
                        side: const BorderSide(color: AppTheme.neonAmber),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.alt_route_rounded, size: 13),
                      label: Text(
                        nav.tr("Detour / Reroute"),
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _emptyState(IconData icon, String text, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}
