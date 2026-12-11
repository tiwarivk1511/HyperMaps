import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/map_canvas.dart';
import '../widgets/search_and_route_panel.dart';
import '../widgets/signal_countdown_card.dart';
import '../widgets/all_signals_drawer.dart';
import '../widgets/lane_guidance_bar.dart';
import '../widgets/junction_zoom_card.dart';
import '../widgets/speed_camera_alert.dart';
import '../widgets/route_progress_bar.dart';
import '../widgets/voice_broadcast_banner.dart';
import '../widgets/map_layers_sheet.dart';
import '../widgets/place_details_card.dart';
import '../widgets/directions_steps_drawer.dart';
import '../widgets/incident_report_sheet.dart';
import '../widgets/permissions_dialog.dart';
import '../widgets/hud_overlay.dart';
import '../widgets/drive_simulation_bar.dart';

class MainNavigationScreen extends StatelessWidget {
  const MainNavigationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);

    if (navProvider.mapMode == MapDisplayMode.hudMode) {
      return const HudOverlay();
    }

    final bool showDriveHud = navProvider.hasActiveRoute || navProvider.isInDriveMode;

    return Scaffold(
      backgroundColor: AppTheme.darkBackground,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          final isWide = width >= 1160;
          final isMedium = width >= 740 && width < 1160;
          final topMaxHeight = isWide || isMedium
              ? (height - 195).clamp(200.0, height)
              : (height * 0.44).clamp(180.0, 365.0);

          return Stack(
            children: [
              // 1. Base 2D/3D Interactive Map Canvas with Real 3D OSM Buildings & Signals
              const Positioned.fill(child: MapCanvas()),

              // 2. Responsive Overlay HUD Layer (Explore-First, Drive HUD when routing/driving)
              SafeArea(
                child: Padding(
                  padding: EdgeInsets.all(isWide ? 18.0 : 12.0),
                  child: Stack(
                    children: [
                      if (isWide) ..._buildWideDesktopHud(width, topMaxHeight, showDriveHud),
                      if (isMedium) ..._buildMediumHud(width, topMaxHeight, showDriveHud),
                      if (!isWide && !isMedium) ..._buildCompactHud(width, topMaxHeight, showDriveHud),

                      // Bottom Floating Stack: Voice Broadcast + Route Light-Pillar Bar + Bottom Controls
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const VoiceBroadcastBanner(),
                            if (showDriveHud) ...[
                              const SizedBox(height: 8),
                              RouteProgressLightBar(
                                maxWidth: (width >= 740 ? width - 160 : width - 24).clamp(260.0, 620.0),
                              ),
                            ],
                            const SizedBox(height: 8),
                            DriveSimulationBar(
                              maxWidth: (width - 24).clamp(300.0, 880.0),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 3. Required App Permissions Modal (GPS, Signal Alerts, AI Mic, GeoJSON Export)
              const PermissionsDialog(),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildWideDesktopHud(double width, double topMaxHeight, bool showDriveHud) {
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
                const SearchAndRoutePanel(maxWidth: 370),
                const SizedBox(height: 10),
                const PlaceDetailsCard(),
                if (showDriveHud) ...[
                  const SizedBox(height: 10),
                  const JunctionZoomCard(),
                ],
              ],
            ),
          ),
        ),
      ),
      if (showDriveHud)
        Positioned(
          top: 0,
          left: 390,
          right: 355,
          child: Align(
            alignment: Alignment.topCenter,
            child: LaneGuidanceBar(maxWidth: (width - 780).clamp(320.0, 480.0)),
          ),
        ),
      Positioned(
        top: 0,
        right: 0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: topMaxHeight),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showDriveHud) ...[
                  const SignalCountdownCard(),
                  const SizedBox(height: 10),
                ],
                const MapLayersSheet(),
                const AllSignalsDrawer(),
                const DirectionsStepsDrawer(),
                if (showDriveHud) ...[
                  const SizedBox(height: 10),
                  const SpeedCameraAlert(),
                ],
                const SizedBox(height: 8),
                const IncidentReportSheet(),
              ],
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildMediumHud(double width, double topMaxHeight, bool showDriveHud) {
    final leftColMax = (width * 0.45).clamp(270.0, 360.0);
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
                SearchAndRoutePanel(maxWidth: leftColMax),
                const SizedBox(height: 8),
                const PlaceDetailsCard(),
                if (showDriveHud) ...[
                  const SizedBox(height: 8),
                  LaneGuidanceBar(maxWidth: leftColMax),
                  const SizedBox(height: 8),
                  const JunctionZoomCard(),
                ],
              ],
            ),
          ),
        ),
      ),
      Positioned(
        top: 0,
        right: 0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: topMaxHeight),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showDriveHud) ...[
                  const SignalCountdownCard(compact: true),
                  const SizedBox(height: 8),
                ],
                const MapLayersSheet(),
                const AllSignalsDrawer(),
                const DirectionsStepsDrawer(),
                if (showDriveHud) ...[
                  const SizedBox(height: 8),
                  const SpeedCameraAlert(),
                ],
                const SizedBox(height: 8),
                const IncidentReportSheet(),
              ],
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildCompactHud(double width, double topMaxHeight, bool showDriveHud) {
    final colWidth = (width - 24).clamp(260.0, 420.0);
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
                  const PlaceDetailsCard(),
                  if (showDriveHud) ...[
                    const SizedBox(height: 6),
                    const SignalCountdownCard(compact: true),
                  ],
                  const SizedBox(height: 6),
                  const MapLayersSheet(),
                  const AllSignalsDrawer(),
                  const DirectionsStepsDrawer(),
                  if (showDriveHud) ...[
                    const SizedBox(height: 6),
                    const SpeedCameraAlert(),
                  ],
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
