import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class MapLayersSheet extends StatelessWidget {
  const MapLayersSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    if (!navProvider.showMapLayersSheet) return const SizedBox.shrink();

    final maxH = MediaQuery.sizeOf(context).height * 0.65;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 325, maxHeight: maxH),
      child: Container(
        width: 318,
        padding: const EdgeInsets.all(14),
        decoration: AppTheme.glassCardDecoration(
          glowColor: AppTheme.primaryBlue,
          showGlow: true,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.layers_rounded, color: AppTheme.cyberBlue, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      navProvider.tr("Map Layers"),
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: navProvider.toggleMapLayersSheet,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, color: AppTheme.textSecondary, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              const Text(
                "MAP STYLE",
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                ),
              ),
              const SizedBox(height: 6),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.45,
                children: [
                  _styleTile(
                    navProvider,
                    MapTileStyle.cyberDark,
                    navProvider.tr("Cyber Dark"),
                    Icons.dark_mode_rounded,
                    const Color(0xFF0E1729),
                  ),
                  _styleTile(
                    navProvider,
                    MapTileStyle.voyagerStreet,
                    navProvider.tr("Street / Clean"),
                    Icons.map_rounded,
                    const Color(0xFF223C58),
                  ),
                  _styleTile(
                    navProvider,
                    MapTileStyle.satelliteHybrid,
                    navProvider.tr("Satellite"),
                    Icons.satellite_alt_rounded,
                    const Color(0xFF1A3126),
                  ),
                  _styleTile(
                    navProvider,
                    MapTileStyle.terrainTopo,
                    navProvider.tr("Terrain"),
                    Icons.terrain_rounded,
                    const Color(0xFF362E20),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Divider(color: AppTheme.surfaceBorder, height: 1),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _overlayChip(
                    label: navProvider.tr("3D Buildings"),
                    icon: Icons.apartment_rounded,
                    active: navProvider.show3DBuildings,
                    color: AppTheme.deepPurpleAccent,
                    onTap: navProvider.toggle3DBuildings,
                  ),
                  _overlayChip(
                    label: navProvider.tr("3D Tilt"),
                    icon: Icons.view_in_ar_rounded,
                    active: navProvider.is3DView,
                    color: AppTheme.cyberBlue,
                    onTap: navProvider.toggle3DView,
                  ),
                  _overlayChip(
                    label: navProvider.tr("Live Traffic"),
                    icon: Icons.traffic_rounded,
                    active: navProvider.showTrafficOverlay,
                    color: AppTheme.neonGreen,
                    onTap: navProvider.toggleTrafficOverlay,
                  ),
                  _overlayChip(
                    label: navProvider.tr("Transit Mode"),
                    icon: Icons.directions_subway_rounded,
                    active: navProvider.showTransitOverlay,
                    color: AppTheme.cyberBlue,
                    onTap: navProvider.toggleTransitOverlay,
                  ),
                  _overlayChip(
                    label: navProvider.tr("Traffic Signals"),
                    icon: Icons.lightbulb_circle_rounded,
                    active: navProvider.showSignalsOverlay,
                    color: AppTheme.neonAmber,
                    onTap: navProvider.toggleSignalsOverlay,
                  ),
                  _overlayChip(
                    label: navProvider.tr("Speed Radars"),
                    icon: Icons.camera_alt_rounded,
                    active: navProvider.showCamerasOverlay,
                    color: AppTheme.signalRed,
                    onTap: navProvider.toggleCamerasOverlay,
                  ),
                  _overlayChip(
                    label: navProvider.tr("Speed Limits"),
                    icon: Icons.speed_rounded,
                    active: navProvider.showSpeedLimitsOverlay,
                    color: AppTheme.cyberBlue,
                    onTap: navProvider.toggleSpeedLimitsOverlay,
                  ),
                  _overlayChip(
                    label: "POIs",
                    icon: Icons.place_rounded,
                    active: navProvider.showPoisOverlay,
                    color: AppTheme.cyberBlue,
                    onTap: navProvider.togglePoisOverlay,
                  ),
                  _overlayChip(
                    label: navProvider.tr("Report Hazard"),
                    icon: Icons.warning_amber_rounded,
                    active: navProvider.showIncidentsOverlay,
                    color: Colors.orangeAccent,
                    onTap: navProvider.toggleIncidentsOverlay,
                  ),
                  _overlayChip(
                    label: navProvider.tr("Auto-Sync Live"),
                    icon: Icons.sync_rounded,
                    active: navProvider.autoRefreshEnabled,
                    color: AppTheme.neonGreen,
                    onTap: navProvider.toggleAutoRefresh,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _styleTile(
    NavigationProvider nav,
    MapTileStyle style,
    String title,
    IconData icon,
    Color tint,
  ) {
    final isSelected = nav.mapTileStyle == style;
    return InkWell(
      onTap: () => nav.setMapTileStyle(style),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: tint,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? AppTheme.cyberBlue : Colors.white.withValues(alpha: 0.12),
            width: isSelected ? 1.6 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: isSelected ? AppTheme.cyberBlue : Colors.white70, size: 15),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isSelected ? AppTheme.cyberBlue : AppTheme.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _overlayChip({
    required String label,
    required IconData icon,
    required bool active,
    required Color color,
    required VoidCallback onTap,
  }) {
    return FilterChip(
      selected: active,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      avatar: Icon(icon, color: active ? Colors.black : color, size: 13),
      label: Text(
        label,
        style: TextStyle(
          color: active ? Colors.black : AppTheme.textPrimary,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
      backgroundColor: Colors.white.withValues(alpha: 0.05),
      selectedColor: color,
      side: BorderSide(
        color: active ? color : Colors.white.withValues(alpha: 0.14),
      ),
      onSelected: (_) => onTap(),
    );
  }
}
