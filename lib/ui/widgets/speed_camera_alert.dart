import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/road_incident.dart';
import '../../models/speed_camera.dart';
import '../../models/speed_limit_zone.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class SpeedCameraAlert extends StatelessWidget {
  const SpeedCameraAlert({super.key});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final camera = navProvider.activeSpeedCameraAlert;
    final sectionCam = navProvider.activeSectionSpeedCamera;
    final distMeters = navProvider.distanceToCameraMeters;
    final limitChange = navProvider.upcomingSpeedLimitChange;
    final diversion = navProvider.activeDiversionAlert;

    if (camera == null &&
        sectionCam == null &&
        limitChange == null &&
        diversion == null) {
      return const SizedBox.shrink();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (diversion != null) ...[
          _buildDiversionAlertCard(
            navProvider,
            diversion.incident,
            diversion.distanceMeters,
          ),
          const SizedBox(height: 8),
        ],
        if (camera != null) ...[
          _buildPointCameraCard(navProvider, camera, distMeters),
          const SizedBox(height: 8),
        ],
        if (sectionCam != null) ...[
          _buildSectionSpeedCard(navProvider, sectionCam),
          const SizedBox(height: 8),
        ],
        if (limitChange != null)
          _buildSpeedLimitChangeCard(
            navProvider,
            limitChange.zone,
            limitChange.distanceMeters,
          ),
      ],
    );
  }

  Widget _buildPointCameraCard(
    NavigationProvider navProvider,
    SpeedCamera camera,
    int distMeters,
  ) {
    final isOverSpeed = navProvider.vehicleSpeedKmH > camera.speedLimitKmH;
    final overBy = (navProvider.vehicleSpeedKmH - camera.speedLimitKmH).clamp(0, 120);
    final accent = isOverSpeed ? AppTheme.signalRed : AppTheme.cyberBlue;

    return Container(
      width: 310,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: AppTheme.glassCardDecoration(
        glowColor: accent,
        showGlow: true,
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.signalRed, width: 3.5),
              boxShadow: [
                BoxShadow(
                  color: (isOverSpeed ? AppTheme.signalRed : Colors.black)
                      .withValues(alpha: 0.55),
                  blurRadius: 10,
                ),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              "${camera.speedLimitKmH}",
              style: const TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.w900,
                fontSize: 17,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(Icons.camera_alt_rounded, color: accent, size: 15),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        navProvider.tr(camera.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isOverSpeed ? AppTheme.signalRed : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (isOverSpeed)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.signalRed,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          "+$overBy",
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  "${navProvider.tr(camera.type.displayLabel)} · $distMeters m${camera.roadName.isNotEmpty ? ' · ${camera.roadName}' : ''}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpeedLimitChangeCard(
    NavigationProvider navProvider,
    SpeedLimitZone zone,
    int distMeters,
  ) {
    final accent = zone.speedLimitKmH < navProvider.currentRoadSpeedLimitKmH
        ? AppTheme.neonAmber
        : AppTheme.cyberBlue;

    return Container(
      width: 310,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: AppTheme.glassCardDecoration(
        glowColor: accent,
        showGlow: true,
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.signalRed, width: 3),
            ),
            alignment: Alignment.center,
            child: Text(
              "${zone.speedLimitKmH}",
              style: const TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.w900,
                fontSize: 13.5,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "${navProvider.tr("Next Limit")}: ${zone.speedLimitKmH} km/h · $distMeters m",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w800,
                    fontSize: 11.5,
                  ),
                ),
                Text(
                  "${zone.roadName} · ${zone.source}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiversionAlertCard(
    NavigationProvider navProvider,
    RoadIncident diversion,
    int distMeters,
  ) {
    final accent = diversion.type.color;
    return Container(
      width: 310,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: AppTheme.glassCardDecoration(
        glowColor: accent,
        showGlow: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(diversion.type.icon, color: accent, size: 18),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  "${navProvider.tr(diversion.type.label).toUpperCase()} · $distMeters m",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w900,
                    fontSize: 11.5,
                  ),
                ),
              ),
              if (navProvider.hasActiveRoute)
                InkWell(
                  onTap: () => navProvider.rerouteAroundDiversion(diversion),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: accent),
                    ),
                    child: Text(
                      navProvider.tr("Detour / Reroute"),
                      style: TextStyle(
                        color: accent,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            diversion.detourInstruction.isNotEmpty
                ? diversion.detourInstruction
                : diversion.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionSpeedCard(NavigationProvider navProvider, SpeedCamera sectionCam) {
    final avg = navProvider.sectionAverageSpeedKmH;
    final limit = sectionCam.speedLimitKmH;
    final isOver = avg > limit;
    final color = isOver ? AppTheme.signalRed : AppTheme.neonAmber;

    return Container(
      width: 310,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: AppTheme.glassCardDecoration(
        glowColor: color,
        showGlow: true,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.speed_rounded, color: color, size: 16),
                  const SizedBox(width: 5),
                  Text(
                    navProvider.tr("Section Speed Zone"),
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                "${navProvider.tr("Remaining")}: ${navProvider.sectionRemainingMeters} m",
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.75),
                  fontSize: 11,
                ),
              ),
            ],
          ),
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    navProvider.tr("Your Avg Speed"),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.6),
                      fontSize: 9,
                    ),
                  ),
                  Text(
                    "$avg km/h",
                    style: TextStyle(
                      color: isOver ? AppTheme.signalRed : AppTheme.neonGreen,
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: color),
                ),
                child: Text(
                  "${navProvider.tr("Limit")} $limit",
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
