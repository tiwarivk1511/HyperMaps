import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/road_incident.dart';
import '../../models/speed_camera.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

/// Persistent Drive Mode telemetry card displaying current speed limit, next speed limit
/// transition, upcoming speed cameras, hidden speed cameras, and road diversions.
class DriveSafetyPanel extends StatefulWidget {
  final double maxWidth;
  final bool compact;

  const DriveSafetyPanel({
    super.key,
    this.maxWidth = 340,
    this.compact = false,
  });

  @override
  State<DriveSafetyPanel> createState() => _DriveSafetyPanelState();
}

class _DriveSafetyPanelState extends State<DriveSafetyPanel> {
  bool _expanded = true;

  String _fmtDist(int meters) {
    if (meters >= 1000) return "${(meters / 1000).toStringAsFixed(1)} km";
    return "$meters m";
  }

  @override
  Widget build(BuildContext context) {
    final nav = Provider.of<NavigationProvider>(context);
    if (!nav.isInDriveMode) return const SizedBox.shrink();

    final currentLimit = nav.currentRoadSpeedLimitKmH;
    final nextChange = nav.upcomingSpeedLimitChange;
    final allCameras = nav.upcomingSpeedCameras;
    final hiddenCameras = nav.upcomingHiddenCameras;
    final visibleCameras = allCameras.where((c) => !c.camera.isConcealed).toList();
    final diversions = nav.upcomingDiversions;
    final isOver = nav.isOverSpeedLimit;
    final hasHidden = hiddenCameras.isNotEmpty;

    final accent = isOver
        ? AppTheme.signalRed
        : (hasHidden ? AppTheme.neonAmber : AppTheme.cyberBlue);

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: widget.maxWidth),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: widget.compact ? 10 : 12,
          vertical: widget.compact ? 8 : 10,
        ),
        decoration: AppTheme.glassCardDecoration(
          glowColor: accent,
          showGlow: isOver || hasHidden,
          borderRadius: 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: widget.compact ? 38 : 42,
                  height: widget.compact ? 38 : 42,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isOver ? AppTheme.signalRed : const Color(0xFFD50000),
                      width: 3.5,
                    ),
                    boxShadow: [
                      if (isOver)
                        BoxShadow(
                          color: AppTheme.signalRed.withValues(alpha: 0.65),
                          blurRadius: 10,
                        ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        "$currentLimit",
                        style: const TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                          height: 1.0,
                        ),
                      ),
                      const Text(
                        "MAX",
                        style: TextStyle(
                          color: Colors.black54,
                          fontWeight: FontWeight.w900,
                          fontSize: 6.5,
                          height: 1.0,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              nav.tr("DRIVE SAFETY RADAR"),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: accent,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                          if (nextChange != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: AppTheme.neonAmber.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: AppTheme.neonAmber.withValues(alpha: 0.65),
                                ),
                              ),
                              child: Text(
                                "Next ${nextChange.zone.speedLimitKmH} · ${_fmtDist(nextChange.distanceMeters)}",
                                style: const TextStyle(
                                  color: AppTheme.neonAmber,
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        nav.currentSpeedLimitRoadName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  tooltip: _expanded ? "Collapse" : "Expand",
                  icon: Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: Colors.white70,
                    size: 18,
                  ),
                ),
                IconButton(
                  onPressed: () => nav.openHazardsBoard(tabIndex: 0),
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  tooltip: nav.tr("Radars, Speed Limits & Diversions"),
                  icon: const Icon(
                    Icons.radar_rounded,
                    color: AppTheme.neonAmber,
                    size: 17,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                _summaryChip(
                  icon: Icons.camera_alt_rounded,
                  label: "Cams: ${visibleCameras.length}",
                  color: visibleCameras.isNotEmpty ? AppTheme.cyberBlue : Colors.white54,
                  onTap: () => nav.openHazardsBoard(tabIndex: 0),
                ),
                const SizedBox(width: 5),
                _summaryChip(
                  icon: Icons.visibility_off_rounded,
                  label: "Hidden: ${hiddenCameras.length}",
                  color: hiddenCameras.isNotEmpty ? AppTheme.neonAmber : Colors.white54,
                  highlight: hiddenCameras.isNotEmpty,
                  onTap: () => nav.openHazardsBoard(tabIndex: 0),
                ),
                const SizedBox(width: 5),
                _summaryChip(
                  icon: Icons.alt_route_rounded,
                  label: "Div: ${diversions.length}",
                  color: diversions.isNotEmpty ? AppTheme.signalRed : AppTheme.neonGreen,
                  highlight: diversions.isNotEmpty,
                  onTap: () => nav.openHazardsBoard(tabIndex: 2),
                ),
              ],
            ),
            if (_expanded) ...[
              if (hiddenCameras.isNotEmpty) ...[
                const SizedBox(height: 7),
                _buildCameraRow(
                  nav: nav,
                  cam: hiddenCameras.first.camera,
                  distanceMeters: hiddenCameras.first.distanceMeters,
                  isHiddenTile: true,
                ),
              ],
              if (visibleCameras.isNotEmpty) ...[
                const SizedBox(height: 5),
                _buildCameraRow(
                  nav: nav,
                  cam: visibleCameras.first.camera,
                  distanceMeters: visibleCameras.first.distanceMeters,
                  isHiddenTile: false,
                ),
              ],
              if (diversions.isNotEmpty) ...[
                const SizedBox(height: 5),
                _buildDiversionRow(
                  nav: nav,
                  incident: diversions.first.incident,
                  distanceMeters: diversions.first.distanceMeters,
                ),
              ],
              if (hiddenCameras.isEmpty && visibleCameras.isEmpty && diversions.isEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.verified_rounded, color: AppTheme.neonGreen, size: 14),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        "No fixed or hidden speed cameras detected ahead · ${nav.liveSyncStatusText}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _summaryChip({
    required IconData icon,
    required String label,
    required Color color,
    bool highlight = false,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: highlight
                ? color.withValues(alpha: 0.18)
                : Colors.black.withValues(alpha: 0.38),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: highlight ? color : Colors.white12,
              width: highlight ? 1.2 : 1.0,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: color, size: 12),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCameraRow({
    required NavigationProvider nav,
    required SpeedCamera cam,
    required int distanceMeters,
    required bool isHiddenTile,
  }) {
    final badgeColor = isHiddenTile ? AppTheme.neonAmber : AppTheme.cyberBlue;
    return InkWell(
      onTap: () => nav.focusOnLocation(cam.location),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: badgeColor.withValues(alpha: isHiddenTile ? 0.12 : 0.08),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: badgeColor.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Icon(
              isHiddenTile ? Icons.visibility_off_rounded : Icons.camera_alt_rounded,
              color: badgeColor,
              size: 15,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isHiddenTile ? "HIDDEN: ${cam.title}" : cam.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isHiddenTile ? AppTheme.neonAmber : Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    "${cam.enforcementMethod} · ${cam.speedLimitKmH} km/h · ${cam.confidencePercent}% conf",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 9.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Text(
              _fmtDist(distanceMeters),
              style: TextStyle(
                color: badgeColor,
                fontWeight: FontWeight.w900,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDiversionRow({
    required NavigationProvider nav,
    required RoadIncident incident,
    required int distanceMeters,
  }) {
    final color = incident.type.color;
    return InkWell(
      onTap: () => nav.focusOnLocation(incident.location),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Icon(incident.type.icon, color: color, size: 15),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    incident.roadName.isNotEmpty
                        ? "${incident.type.label} · ${incident.roadName}"
                        : incident.type.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    incident.detourInstruction.isNotEmpty
                        ? incident.detourInstruction
                        : incident.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 9.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Text(
              _fmtDist(distanceMeters),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w900,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
