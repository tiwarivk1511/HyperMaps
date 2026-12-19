import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/navigation_route.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/all_signals_drawer.dart';
import '../widgets/category_chips_bar.dart';
import '../widgets/directions_steps_drawer.dart';
import '../widgets/drive_safety_panel.dart';
import '../widgets/drive_simulation_bar.dart';
import '../widgets/hud_overlay.dart';
import '../widgets/incident_report_sheet.dart';
import '../widgets/junction_zoom_card.dart';
import '../widgets/lane_guidance_bar.dart';
import '../widgets/map_canvas.dart';
import '../widgets/map_layers_sheet.dart';
import '../widgets/permissions_dialog.dart';
import '../widgets/place_details_card.dart';
import '../widgets/route_hazards_drawer.dart';
import '../widgets/route_progress_bar.dart';
import '../widgets/search_and_route_panel.dart';
import '../widgets/signal_countdown_card.dart';
import '../widgets/speed_camera_alert.dart';
import '../widgets/traffic_and_toll_strip.dart';
import '../widgets/voice_broadcast_banner.dart';

class MainNavigationScreen extends StatelessWidget {
  const MainNavigationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);

    if (navProvider.mapMode == MapDisplayMode.hudMode) {
      return const HudOverlay();
    }

    // Keep route preview & Transit planning free of active driving overlays until "Start Drive".
    final bool showDriveHud = navProvider.isInDriveMode;

    return Scaffold(
      backgroundColor: AppTheme.canvasBackground(context),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          final isWide = width >= 1160;
          final isMedium = width >= 740 && width < 1160;
          final topMaxHeight = isWide || isMedium
              ? (height - 195).clamp(200.0, height)
              : (navProvider.isSearchPanelExpanded
                  ? (height * 0.68).clamp(240.0, 580.0)
                  : (height * 0.44).clamp(180.0, 360.0));

          return Stack(
            children: [
              // 1. Full-Screen Non-Tilted 2D/3D Map Canvas with Isometric 3D OSM Buildings & Tolls
              const Positioned.fill(child: MapCanvas()),

              // 2. Responsive Overlay HUD Layer
              SafeArea(
                child: Padding(
                  padding: EdgeInsets.all(isWide ? 18.0 : (isMedium ? 12.0 : 10.0)),
                  child: Stack(
                    children: [
                      if (isWide) ..._buildWideDesktopHud(width, topMaxHeight, showDriveHud, navProvider),
                      if (isMedium) ..._buildMediumHud(width, topMaxHeight, showDriveHud, navProvider),
                      if (!isWide && !isMedium)
                        ..._buildCompactHud(width, topMaxHeight, showDriveHud, navProvider),

                      // Floating "Search this area" pill button when camera panned/zoomed beyond 20% threshold
                      if (navProvider.showSearchThisAreaButton)
                        Positioned(
                          top: isWide ? 102 : (isMedium ? 102 : 8),
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Material(
                              color: Colors.transparent,
                              elevation: 6,
                              borderRadius: BorderRadius.circular(24),
                              child: InkWell(
                                onTap: () => navProvider.searchCurrentArea(),
                                borderRadius: BorderRadius.circular(24),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                  decoration: AppTheme.glassCardDecoration(
                                    context: context,
                                    glowColor: AppTheme.logoAzure,
                                    showGlow: true,
                                    borderRadius: 24,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.search_rounded,
                                        color: AppTheme.crispAccent(context, AppTheme.cyberBlue),
                                        size: 15,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Search this area',
                                        style: TextStyle(
                                          color: AppTheme.inkPrimary(context),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                      // Bottom Floating Stack: Place Details (Explore mobile/tablet) + Voice Broadcast + Light Bar + Controls
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!isWide && !showDriveHud && navProvider.selectedPoi != null) ...[
                              const PlaceDetailsCard(),
                              const SizedBox(height: 6),
                            ],
                            if (!isWide &&
                                !isMedium &&
                                navProvider.isSearchPanelExpanded &&
                                navProvider.selectedPoi == null &&
                                !navProvider.showAllSignalsBoard &&
                                !navProvider.showMapLayersSheet &&
                                !navProvider.showDirectionsStepsSheet &&
                                !navProvider.showHazardsBoard &&
                                navProvider.showSignalsOverlay &&
                                navProvider.nextTrafficSignal != null) ...[
                              SignalCountdownCard(
                                compact: true,
                                maxWidth: (width - 20).clamp(260.0, 440.0),
                              ),
                              const SizedBox(height: 6),
                            ],
                            const VoiceBroadcastBanner(),
                            if (showDriveHud) ...[
                              const SizedBox(height: 6),
                              RouteProgressLightBar(
                                maxWidth: (width >= 740 ? width - 160 : width - 20)
                                    .clamp(260.0, 620.0),
                              ),
                            ],
                            const SizedBox(height: 6),
                            DriveSimulationBar(
                              maxWidth: (width - 20).clamp(280.0, 920.0),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 3. Required App Permissions Modal
              const PermissionsDialog(),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildWideDesktopHud(
    double width,
    double topMaxHeight,
    bool showDriveHud,
    NavigationProvider navProvider,
  ) {
    final centerMax = (width - 780).clamp(320.0, 500.0);
    final showLiveSignalCard = showDriveHud ||
        (navProvider.showSignalsOverlay && navProvider.nextTrafficSignal != null);
    return [
      Positioned(
        top: 0,
        left: 0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: topMaxHeight),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SearchAndRoutePanel(maxWidth: 376),
                if (showDriveHud) ...[
                  const SizedBox(height: 10),
                  const PlaceDetailsCard(),
                  const SizedBox(height: 10),
                  const JunctionZoomCard(),
                ],
              ],
            ),
          ),
        ),
      ),
      if (!showDriveHud)
        const Positioned(
          top: 52,
          left: 390,
          right: 0,
          child: Align(
            alignment: Alignment.topLeft,
            child: CategoryChipsOverlayBar(),
          ),
        ),
      if (!showDriveHud)
        const Positioned(
          top: 102,
          left: 390,
          child: PlaceDetailsCard(),
        ),
      if (showDriveHud)
        Positioned(
          top: 0,
          left: 390,
          right: 355,
          child: Align(
            alignment: Alignment.topCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (navProvider.travelMode != TravelMode.transit) ...[
                  LaneGuidanceBar(maxWidth: centerMax),
                  const SizedBox(height: 8),
                ],
                TrafficAndTollStrip(maxWidth: centerMax),
              ],
            ),
          ),
        ),
      Positioned(
        top: showDriveHud ? 0 : 102,
        right: 0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: topMaxHeight - (showDriveHud ? 0 : 102)),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showLiveSignalCard) ...[
                  const SignalCountdownCard(),
                  const SizedBox(height: 10),
                ],
                if (showDriveHud) ...[
                  const DriveSafetyPanel(maxWidth: 336),
                  const SizedBox(height: 10),
                ],
                const MapLayersSheet(),
                const AllSignalsDrawer(),
                const DirectionsStepsDrawer(),
                const RouteHazardsDrawer(),
                const SizedBox(height: 10),
                const SpeedCameraAlert(),
                const SizedBox(height: 8),
                const IncidentReportSheet(),
              ],
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildMediumHud(
    double width,
    double topMaxHeight,
    bool showDriveHud,
    NavigationProvider navProvider,
  ) {
    final leftColMax = (width * 0.46).clamp(270.0, 360.0);
    final showLiveSignalCard = showDriveHud ||
        (navProvider.showSignalsOverlay && navProvider.nextTrafficSignal != null);
    return [
      if (!showDriveHud)
        Positioned(
          top: 54,
          left: leftColMax + 10,
          right: 0,
          child: const Align(
            alignment: Alignment.topLeft,
            child: CategoryChipsOverlayBar(),
          ),
        ),
      Positioned(
        top: 0,
        left: 0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: topMaxHeight),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SearchAndRoutePanel(maxWidth: leftColMax),
                if (showDriveHud) ...[
                  const SizedBox(height: 8),
                  const PlaceDetailsCard(),
                  const SizedBox(height: 8),
                  TrafficAndTollStrip(maxWidth: leftColMax, compact: true),
                  const SizedBox(height: 8),
                  LaneGuidanceBar(maxWidth: leftColMax, compact: true),
                  const SizedBox(height: 8),
                  const JunctionZoomCard(),
                ],
              ],
            ),
          ),
        ),
      ),
      Positioned(
        top: showDriveHud ? 0 : 102,
        right: 0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: topMaxHeight - (showDriveHud ? 0 : 102)),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showLiveSignalCard) ...[
                  const SignalCountdownCard(compact: true),
                  const SizedBox(height: 8),
                ],
                if (showDriveHud) ...[
                  const DriveSafetyPanel(maxWidth: 320, compact: true),
                  const SizedBox(height: 8),
                ],
                const MapLayersSheet(),
                const AllSignalsDrawer(),
                const DirectionsStepsDrawer(),
                const RouteHazardsDrawer(),
                const SizedBox(height: 8),
                const SpeedCameraAlert(),
                const SizedBox(height: 8),
                const IncidentReportSheet(),
              ],
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildCompactHud(
    double width,
    double topMaxHeight,
    bool showDriveHud,
    NavigationProvider navProvider,
  ) {
    final colWidth = (width - 20).clamp(260.0, 440.0);
    final showDriveCompactTelemetry = showDriveHud && !navProvider.isSearchPanelExpanded;
    return [
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: topMaxHeight),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SearchAndRoutePanel(maxWidth: colWidth),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: colWidth,
                    child: const CategoryChipsOverlayBar(),
                  ),
                  if (showDriveCompactTelemetry) ...[
                    const SizedBox(height: 6),
                    TrafficAndTollStrip(maxWidth: colWidth, compact: true),
                    const SizedBox(height: 6),
                    LaneGuidanceBar(maxWidth: colWidth, compact: true),
                    const SizedBox(height: 6),
                    DriveSafetyPanel(maxWidth: colWidth, compact: true),
                  ],
                  if (!navProvider.isSearchPanelExpanded &&
                      navProvider.showSignalsOverlay &&
                      navProvider.nextTrafficSignal != null) ...[
                    const SizedBox(height: 6),
                    SignalCountdownCard(compact: true, maxWidth: colWidth),
                  ],
                  if (showDriveHud) ...[
                    const SizedBox(height: 6),
                    const PlaceDetailsCard(),
                  ],
                  const MapLayersSheet(),
                  const AllSignalsDrawer(),
                  const DirectionsStepsDrawer(),
                  const RouteHazardsDrawer(),
                  const SizedBox(height: 6),
                  const SpeedCameraAlert(),
                  const SizedBox(height: 6),
                  const IncidentReportSheet(),
                ],
              ),
            ),
          ),
        ),
      ),
    ];
  }
}
