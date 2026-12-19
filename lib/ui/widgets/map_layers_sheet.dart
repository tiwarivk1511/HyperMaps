import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/navigation_provider.dart';
import '../../services/live_websocket_service.dart';
import '../theme/app_theme.dart';
import 'sculta_3d_preview_sheet.dart';

class MapLayersSheet extends StatelessWidget {
  const MapLayersSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    if (!navProvider.showMapLayersSheet) return const SizedBox.shrink();

    final maxH = MediaQuery.sizeOf(context).height * 0.72;
    final ink = AppTheme.inkPrimary(context);
    final muted = AppTheme.inkMuted(context);
    final divider = AppTheme.dividerColor(context);

    final activeOverlaysCount = [
      navProvider.show3DBuildings,
      navProvider.is3DView,
      navProvider.satelliteReliefIn3D,
      navProvider.showTrafficOverlay,
      navProvider.showTransitOverlay,
      navProvider.showSignalsOverlay,
      navProvider.showCamerasOverlay,
      navProvider.showSpeedLimitsOverlay,
      navProvider.showPoisOverlay,
      navProvider.showIncidentsOverlay,
      navProvider.autoRefreshEnabled,
    ].where((e) => e).length;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 348, maxHeight: maxH),
      child: Container(
        width: 340,
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
        decoration: AppTheme.glassCardDecoration(
          context: context,
          glowColor: AppTheme.logoAzure,
          showGlow: true,
          borderRadius: 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Modern Brand-Themed Header
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      gradient: AppTheme.brandGradient,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.logoAzure.withValues(alpha: 0.25),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.layers_rounded,
                      color: Colors.white,
                      size: 17,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          navProvider.tr("Map Layers"),
                          style: TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 14.5,
                            letterSpacing: -0.2,
                          ),
                        ),
                        Text(
                          '$activeOverlaysCount active overlays · ${navProvider.isLightMapStyle ? "Daylight" : "Night"} theme',
                          style: TextStyle(
                            color: muted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Material(
                    color: AppTheme.subtleFill(context, alpha: 0.06),
                    shape: const CircleBorder(),
                    child: InkWell(
                      onTap: navProvider.toggleMapLayersSheet,
                      customBorder: const CircleBorder(),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.close_rounded,
                          color: AppTheme.inkSecondary(context),
                          size: 17,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Section 1: Visual Map Styles
              Text(
                "MAP STYLE",
                style: TextStyle(
                  color: muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.35,
                children: [
                  _styleTile(
                    context: context,
                    nav: navProvider,
                    style: MapTileStyle.voyagerStreet,
                    title: navProvider.tr("Street / Clean"),
                    subtitle: "Light",
                    icon: Icons.map_rounded,
                    swatchColors: const [Color(0xFFFFFFFF), Color(0xFFDCEEFB)],
                    previewAccent: AppTheme.logoAzure,
                    swatchDarkText: true,
                  ),
                  _styleTile(
                    context: context,
                    nav: navProvider,
                    style: MapTileStyle.cyberDark,
                    title: navProvider.tr("Cyber Dark"),
                    subtitle: "Dark",
                    icon: Icons.dark_mode_rounded,
                    swatchColors: const [Color(0xFF0A1124), Color(0xFF1A2948)],
                    previewAccent: AppTheme.logoCyan,
                    swatchDarkText: false,
                  ),
                  _styleTile(
                    context: context,
                    nav: navProvider,
                    style: MapTileStyle.satelliteHybrid,
                    title: navProvider.tr("Satellite"),
                    subtitle: "Hybrid",
                    icon: Icons.satellite_alt_rounded,
                    swatchColors: const [Color(0xFF132A23), Color(0xFF214A3B)],
                    previewAccent: AppTheme.neonGreen,
                    swatchDarkText: false,
                  ),
                  _styleTile(
                    context: context,
                    nav: navProvider,
                    style: MapTileStyle.terrainTopo,
                    title: navProvider.tr("Terrain"),
                    subtitle: "Topo",
                    icon: Icons.terrain_rounded,
                    swatchColors: const [Color(0xFFEDE8DC), Color(0xFFD2C7AE)],
                    previewAccent: AppTheme.logoWarmOrange,
                    swatchDarkText: true,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(color: divider, height: 1),
              const SizedBox(height: 11),

              // Section 2: Spatial & View Controls
              Text(
                "3D VIEW & MAP DETAILS",
                style: TextStyle(
                  color: muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  _overlayChip(
                    context: context,
                    label: navProvider.tr("3D Buildings"),
                    icon: Icons.apartment_rounded,
                    active: navProvider.show3DBuildings,
                    color: AppTheme.logoPurple,
                    onTap: navProvider.toggle3DBuildings,
                  ),
                  _overlayChip(
                    context: context,
                    label: navProvider.tr("3D Tilt"),
                    icon: Icons.view_in_ar_rounded,
                    active: navProvider.is3DView,
                    color: AppTheme.logoAzure,
                    onTap: navProvider.toggle3DView,
                  ),
                  _overlayChip(
                    context: context,
                    label: navProvider.tr("3D Satellite"),
                    icon: Icons.satellite_rounded,
                    active: navProvider.satelliteReliefIn3D,
                    color: AppTheme.logoCyan,
                    onTap: navProvider.toggleSatelliteReliefIn3D,
                  ),
                  _overlayChip(
                    context: context,
                    label: "Sculta 3D Layout",
                    icon: Icons.architecture_rounded,
                    active: false,
                    color: AppTheme.logoAzure,
                    onTap: () => Sculta3DPreviewSheet.show(context),
                  ),
                  _overlayChip(
                    context: context,
                    label: "POIs",
                    icon: Icons.place_rounded,
                    active: navProvider.showPoisOverlay,
                    color: AppTheme.logoIndigo,
                    onTap: navProvider.togglePoisOverlay,
                  ),
                  _overlayChip(
                    context: context,
                    label: navProvider.tr("Auto-Sync Live"),
                    icon: Icons.sync_rounded,
                    active: navProvider.autoRefreshEnabled,
                    color: AppTheme.neonGreen,
                    onTap: navProvider.toggleAutoRefresh,
                  ),
                ],
              ),

              const SizedBox(height: 12),
              Text(
                "LIVE TRAFFIC, TRANSIT & SAFETY",
                style: TextStyle(
                  color: muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  _overlayChip(
                    context: context,
                    label: navProvider.tr("Live Traffic"),
                    icon: Icons.traffic_rounded,
                    active: navProvider.showTrafficOverlay,
                    color: AppTheme.neonGreen,
                    onTap: navProvider.toggleTrafficOverlay,
                  ),
                  _overlayChip(
                    context: context,
                    label: navProvider.tr("Transit Mode"),
                    icon: Icons.directions_subway_rounded,
                    active: navProvider.showTransitOverlay,
                    color: AppTheme.logoRoyalBlue,
                    onTap: navProvider.toggleTransitOverlay,
                  ),
                  _overlayChip(
                    context: context,
                    label: navProvider.tr("Traffic Signals"),
                    icon: Icons.lightbulb_circle_rounded,
                    active: navProvider.showSignalsOverlay,
                    color: AppTheme.neonAmber,
                    onTap: navProvider.toggleSignalsOverlay,
                  ),
                  _overlayChip(
                    context: context,
                    label: navProvider.tr("Speed Radars"),
                    icon: Icons.camera_alt_rounded,
                    active: navProvider.showCamerasOverlay,
                    color: AppTheme.logoCoral,
                    onTap: navProvider.toggleCamerasOverlay,
                  ),
                  _overlayChip(
                    context: context,
                    label: navProvider.tr("Speed Limits"),
                    icon: Icons.speed_rounded,
                    active: navProvider.showSpeedLimitsOverlay,
                    color: AppTheme.logoAzure,
                    onTap: navProvider.toggleSpeedLimitsOverlay,
                  ),
                  _overlayChip(
                    context: context,
                    label: navProvider.tr("Report Hazard"),
                    icon: Icons.warning_amber_rounded,
                    active: navProvider.showIncidentsOverlay,
                    color: AppTheme.logoWarmOrange,
                    onTap: navProvider.toggleIncidentsOverlay,
                  ),
                  _overlayChip(
                    context: context,
                    label: switch (navProvider.wsConnectionState) {
                      LiveWsConnectionState.connected =>
                        navProvider.wsLatencyMs != null
                            ? 'WS Live (${navProvider.wsLatencyMs}ms)'
                            : 'WS Live',
                      LiveWsConnectionState.connecting => 'WS Connecting...',
                      LiveWsConnectionState.standby => 'WS Standby',
                      LiveWsConnectionState.disconnected => 'WS Offline',
                    },
                    icon: navProvider.wsConnectionState == LiveWsConnectionState.connected
                        ? Icons.wifi_tethering_rounded
                        : Icons.sensors_rounded,
                    active: navProvider.wsConnectionState == LiveWsConnectionState.connected,
                    color: AppTheme.cyberBlue,
                    onTap: navProvider.reconnectLiveWebSocket,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _styleTile({
    required BuildContext context,
    required NavigationProvider nav,
    required MapTileStyle style,
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Color> swatchColors,
    required Color previewAccent,
    required bool swatchDarkText,
  }) {
    final isSelected = nav.mapTileStyle == style;
    final light = AppTheme.isLight(context);
    final accent = AppTheme.crispAccent(context, previewAccent);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => nav.setMapTileStyle(style),
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(
            color: isSelected
                ? accent.withValues(alpha: light ? 0.10 : 0.18)
                : AppTheme.subtleFill(context, alpha: 0.04),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected
                  ? accent
                  : AppTheme.subtleBorder(context, alpha: 0.14),
              width: isSelected ? 1.6 : 1.0,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: light ? 0.16 : 0.24),
                      blurRadius: 10,
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: [
              // Miniature Map Swatch Thumbnail
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: swatchColors,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: swatchDarkText
                        ? const Color(0xFF0F172A).withValues(alpha: 0.14)
                        : Colors.white.withValues(alpha: 0.20),
                  ),
                ),
                child: Icon(
                  icon,
                  size: 15,
                  color: swatchDarkText
                      ? const Color(0xFF0284C7)
                      : Colors.white.withValues(alpha: 0.92),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isSelected
                            ? accent
                            : AppTheme.inkPrimary(context),
                        fontWeight: FontWeight.w800,
                        fontSize: 11.2,
                        height: 1.15,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.inkMuted(context),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (isSelected)
                Icon(
                  Icons.check_circle_rounded,
                  size: 15,
                  color: accent,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _overlayChip({
    required BuildContext context,
    required String label,
    required IconData icon,
    required bool active,
    required Color color,
    required VoidCallback onTap,
  }) {
    final light = AppTheme.isLight(context);
    final accent = AppTheme.crispAccent(context, color);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6.5),
          decoration: BoxDecoration(
            color: active
                ? accent.withValues(alpha: light ? 0.12 : 0.18)
                : AppTheme.subtleFill(context, alpha: 0.045),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: active
                  ? accent.withValues(alpha: light ? 0.65 : 0.72)
                  : AppTheme.subtleBorder(context, alpha: 0.14),
              width: active ? 1.2 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: active
                      ? accent.withValues(alpha: light ? 0.18 : 0.25)
                      : AppTheme.subtleFill(context, alpha: 0.07),
                  borderRadius: BorderRadius.circular(6),
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  color: active ? accent : AppTheme.inkMuted(context),
                  size: 12.5,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: active
                      ? AppTheme.inkPrimary(context)
                      : AppTheme.inkSecondary(context),
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
              if (active) ...[
                const SizedBox(width: 5),
                Container(
                  width: 5.5,
                  height: 5.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
