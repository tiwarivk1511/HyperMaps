import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:provider/provider.dart';

import '../../models/building_3d.dart';
import '../../models/navigation_route.dart';
import '../../models/poi_marker.dart';
import '../../models/road_incident.dart';
import '../../models/traffic_signal.dart';
import '../../providers/navigation_provider.dart';
import '../../services/simulation_service.dart';
import '../theme/app_theme.dart';

class MapCanvas extends StatefulWidget {
  const MapCanvas({super.key});

  @override
  State<MapCanvas> createState() => _MapCanvasState();
}

class _MapCanvasState extends State<MapCanvas> with SingleTickerProviderStateMixin {
  late final MapController _mapController;
  late final AnimationController _pulseController;
  int _lastCameraMoveRevision = -1;
  String? _lastRouteId;

  // Luminance-inverting cool-cyber color matrix for watermark-free dark street maps
  static const List<double> _cyberDarkMatrix = [
    -0.82, 0.0, 0.0, 0.0, 232.0,
    0.0, -0.78, 0.0, 0.0, 240.0,
    0.0, 0.0, -0.66, 0.0, 255.0,
    0.0, 0.0, 0.0, 1.0, 0.0,
  ];

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  String _tileUrlForStyle(MapTileStyle style) {
    switch (style) {
      case MapTileStyle.cyberDark:
      case MapTileStyle.voyagerStreet:
        return 'https://mt{s}.google.com/vt/lyrs=m&x={x}&y={y}&z={z}';
      case MapTileStyle.satelliteHybrid:
        return 'https://mt{s}.google.com/vt/lyrs=y&x={x}&y={y}&z={z}';
      case MapTileStyle.terrainTopo:
        return 'https://a.tile.opentopomap.org/{z}/{x}/{y}.png';
    }
  }

  String _fallbackTileUrlForStyle(MapTileStyle style) {
    switch (style) {
      case MapTileStyle.satelliteHybrid:
        return 'https://mt{s}.google.com/vt/lyrs=s&x={x}&y={y}&z={z}';
      case MapTileStyle.cyberDark:
      case MapTileStyle.voyagerStreet:
      case MapTileStyle.terrainTopo:
        return 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
    }
  }

  List<String> _subdomainsForStyle(MapTileStyle style) {
    return style == MapTileStyle.terrainTopo
        ? const ['a', 'b', 'c']
        : const ['0', '1', '2', '3'];
  }

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final route = navProvider.activeRoute;
    final is3D = navProvider.is3DView;
    final isDriveMode = navProvider.isInDriveMode;
    final double targetTilt = is3D ? (isDriveMode ? 0.44 : 0.30) : 0.0;

    if (_lastCameraMoveRevision != navProvider.cameraMoveRevision ||
        _lastRouteId != route?.id) {
      _lastCameraMoveRevision = navProvider.cameraMoveRevision;
      _lastRouteId = route?.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _mapController.moveAndRotate(
          navProvider.cameraTarget,
          navProvider.requestedZoom,
          (isDriveMode && is3D) ? -navProvider.vehicleHeading : 0.0,
        );
      });
    } else if (isDriveMode && navProvider.isSimulating) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _mapController.moveAndRotate(
          navProvider.vehiclePosition,
          _mapController.camera.zoom,
          is3D ? -navProvider.vehicleHeading : 0.0,
        );
      });
    }

    final mapWidget = FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: navProvider.cameraTarget,
        initialZoom: navProvider.requestedZoom,
        minZoom: 3,
        maxZoom: 19.0,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all,
        ),
        onPositionChanged: (camera, hasGesture) {
          navProvider.onMapCameraChanged(camera.center, camera.zoom);
        },
        onTap: (_, _) => navProvider.selectPoi(null),
      ),
      children: [
        TileLayer(
          key: ValueKey('tile_${navProvider.mapTileStyle.name}'),
          urlTemplate: _tileUrlForStyle(navProvider.mapTileStyle),
          fallbackUrl: _fallbackTileUrlForStyle(navProvider.mapTileStyle),
          subdomains: _subdomainsForStyle(navProvider.mapTileStyle),
          userAgentPackageName: 'com.hyper_maps.app',
          evictErrorTileStrategy: EvictErrorTileStrategy.dispose,
          errorTileCallback: (_, _, _) {},
          tileBuilder: navProvider.mapTileStyle == MapTileStyle.cyberDark
              ? (context, tileWidget, tile) => ColorFiltered(
                    colorFilter: const ColorFilter.matrix(_cyberDarkMatrix),
                    child: tileWidget,
                  )
              : null,
        ),

        // GeoJSON Road-Accurate Polylines: Alternatives + 3-Pass Active Route
        if (route != null)
          PolylineLayer(
            polylines: [
              // Alternative non-selected routes for instant comparison
              ...navProvider.availableRoutes
                  .where((r) => r.id != route.id)
                  .map(
                    (alt) => Polyline(
                      points: alt.allPoints,
                      color: const Color(0xFF607D8B).withValues(alpha: 0.65),
                      strokeWidth: 6.0,
                      borderColor: Colors.black54,
                      borderStrokeWidth: 2.0,
                    ),
                  ),

              // Pass 1: Ground Elevation Shadow
              Polyline(
                points: navProvider.routePoints,
                color: Colors.black.withValues(alpha: 0.55),
                strokeWidth: isDriveMode ? 20.0 : 15.0,
              ),

              // Pass 2: Outer Neon Cyber Glow
              Polyline(
                points: navProvider.routePoints,
                color: AppTheme.cyberBlue.withValues(alpha: 0.28),
                strokeWidth: isDriveMode ? 16.0 : 12.0,
              ),

              // Pass 3: Real OSRM Speed-Annotated Congestion Segments
              if (navProvider.showTrafficOverlay)
                ...route.segments.map((segment) {
                  return Polyline(
                    points: segment.points,
                    color: segment.congestion.color,
                    strokeWidth: isDriveMode ? 9.5 : 7.5,
                    borderColor: Colors.black.withValues(alpha: 0.7),
                    borderStrokeWidth: 1.5,
                  );
                })
              else
                Polyline(
                  points: navProvider.routePoints,
                  color: AppTheme.cyberBlue,
                  strokeWidth: isDriveMode ? 9.5 : 7.5,
                ),
            ],
          ),

        // Ultra-Realistic 3D Extruded OSM Buildings Layer (Explore 3D & Drive 3D)
        if (navProvider.show3DBuildings && navProvider.buildings3D.isNotEmpty)
          Builder(
            builder: (ctx) {
              final camera = MapCamera.maybeOf(ctx);
              if (camera == null || camera.zoom < 13.8) {
                return const SizedBox.shrink();
              }
              return IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _Buildings3DPainter(
                      camera: camera,
                      buildings: navProvider.buildings3D,
                      is3DTilt: is3D,
                      isDarkStyle: navProvider.mapTileStyle == MapTileStyle.cyberDark ||
                          navProvider.mapTileStyle == MapTileStyle.satelliteHybrid,
                    ),
                  ),
                ),
              );
            },
          ),

        // Markers: Route Chevrons, Alternative Pills, Pinned Places, POIs, Incidents, Cameras, Signals, Vehicle
        MarkerLayer(
          markers: [
            // Animated Directional Chevrons strictly along GeoJSON road points
            if (route != null && navProvider.routePoints.length > 10)
              ..._buildRoadChevrons(navProvider.routePoints),

            // Clickable Google Maps-style Alternative Route Callout Pills
            if (route != null)
              ...navProvider.availableRoutes
                  .where((r) => r.id != route.id && r.allPoints.length > 2)
                  .map((alt) {
                final mid = alt.allPoints[alt.allPoints.length ~/ 2];
                return Marker(
                  point: mid,
                  width: 132,
                  height: 36,
                  child: GestureDetector(
                    onTap: () => navProvider.selectRoute(alt),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF101828).withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.blueGrey.shade300, width: 1.3),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 8),
                        ],
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          "${alt.routeBadge} · ${alt.totalDurationMins}m (${alt.totalDistanceKm}km)",
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),

            // Searched Place Pin in Explore Mode
            if (route == null && navProvider.searchedPlacePin != null)
              Marker(
                point: navProvider.searchedPlacePin!.location,
                width: 48,
                height: 48,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppTheme.signalRed,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.2),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.signalRed.withValues(alpha: 0.7),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: const Icon(Icons.place_rounded, color: Colors.white, size: 20),
                    ),
                  ],
                ),
              ),

            // Destination Flag Marker
            if (route != null && navProvider.routePoints.isNotEmpty)
              Marker(
                point: navProvider.routePoints.last,
                width: 42,
                height: 42,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppTheme.signalRed,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.signalRed.withValues(alpha: 0.6),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: const Icon(Icons.flag_rounded, color: Colors.white, size: 20),
                ),
              ),

            // Pit-Stop Markers
            ...navProvider.pitStops.asMap().entries.map((entry) {
              return Marker(
                point: entry.value.location,
                width: 34,
                height: 34,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppTheme.neonAmber,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.black, width: 2),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    "${entry.key + 1}",
                    style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                    ),
                  ),
                ),
              );
            }),

            // POI Markers (Real OSM Explore POIs + Route POIs)
            if (navProvider.showPoisOverlay)
              ...navProvider.visiblePois.map((poi) {
                final isSelected = navProvider.selectedPoi?.id == poi.id;
                return Marker(
                  point: poi.location,
                  width: isSelected ? 50 : 40,
                  height: isSelected ? 50 : 40,
                  child: GestureDetector(
                    onTap: () => navProvider.selectPoi(isSelected ? null : poi),
                    child: _PoiPin(poi: poi, isSelected: isSelected),
                  ),
                );
              }),

            // Live Road Incidents
            ...navProvider.visibleIncidents.map((inc) {
              return Marker(
                point: inc.location,
                width: 42,
                height: 42,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF141B2D),
                    shape: BoxShape.circle,
                    border: Border.all(color: inc.type.color, width: 2.2),
                    boxShadow: [
                      BoxShadow(
                        color: inc.type.color.withValues(alpha: 0.55),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: Icon(inc.type.icon, color: inc.type.color, size: 19),
                ),
              );
            }),

            // Speed Camera & Radar Markers
            if (route != null && navProvider.showCamerasOverlay)
              ...route.speedCameras.map((cam) {
                final isAlerting = navProvider.activeSpeedCameraAlert?.id == cam.id;
                return Marker(
                  point: cam.location,
                  width: 48,
                  height: 48,
                  child: AnimatedScale(
                    scale: isAlerting ? 1.18 : 1.0,
                    duration: const Duration(milliseconds: 250),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF131B2E),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isAlerting ? AppTheme.signalRed : AppTheme.cyberBlue,
                          width: 2.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: (isAlerting ? AppTheme.signalRed : AppTheme.cyberBlue)
                                .withValues(alpha: 0.45),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.camera_alt_rounded,
                            color: isAlerting ? AppTheme.signalRed : AppTheme.cyberBlue,
                            size: 13,
                          ),
                          Text(
                            "${cam.speedLimitKmH}",
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 10,
                              height: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),

            // ALL LIVE OSM Traffic Signal Markers (Viewport Explore + Active Route)
            if (navProvider.showSignalsOverlay)
              ...navProvider.activeSignals.map((signal) {
                final sigColor = _colorForState(signal.currentState);
                final isNext = navProvider.nextTrafficSignal?.id == signal.id;

                return Marker(
                  point: signal.location,
                  width: isNext ? 82 : 66,
                  height: isNext ? 64 : 54,
                  child: Transform.rotate(
                    angle: (isDriveMode && is3D) ? (navProvider.vehicleHeading * pi / 180) : 0.0,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          padding: EdgeInsets.symmetric(
                            horizontal: isNext ? 8 : 6,
                            vertical: isNext ? 4 : 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.90),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: sigColor,
                              width: isNext ? 2.2 : 1.4,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: sigColor.withValues(alpha: isNext ? 0.65 : 0.35),
                                blurRadius: isNext ? 14 : 7,
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: sigColor,
                                  shape: BoxShape.circle,
                                  boxShadow: [BoxShadow(color: sigColor, blurRadius: 6)],
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                "${signal.remainingSeconds}s",
                                style: TextStyle(
                                  color: sigColor,
                                  fontWeight: FontWeight.w900,
                                  fontSize: isNext ? 13 : 11,
                                  height: 1.0,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.arrow_drop_down_rounded, color: sigColor, size: 15),
                      ],
                    ),
                  ),
                );
              }),

            // Vehicle Marker (Clean GPS blue dot in Explore Mode; 3D Cyber Nav Cone in Drive Mode)
            Marker(
              point: navProvider.vehiclePosition,
              width: isDriveMode ? 90 : 34,
              height: isDriveMode ? 90 : 34,
              child: isDriveMode
                  ? AnimatedBuilder(
                      animation: _pulseController,
                      builder: (context, child) {
                        final pulse = _pulseController.value;
                        return Transform.rotate(
                          angle: navProvider.vehicleHeading * (pi / 180),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Positioned(
                                top: 4,
                                child: Container(
                                  width: 34,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        AppTheme.cyberBlue.withValues(alpha: 0.0),
                                        AppTheme.cyberBlue.withValues(alpha: 0.38),
                                      ],
                                    ),
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(24),
                                    ),
                                  ),
                                ),
                              ),
                              Container(
                                width: 36 + (pulse * 44),
                                height: 36 + (pulse * 44),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppTheme.cyberBlue.withValues(alpha: (1 - pulse) * 0.65),
                                    width: 2,
                                  ),
                                ),
                              ),
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [AppTheme.cyberBlue, Color(0xFF0091EA)],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppTheme.cyberBlue.withValues(alpha: 0.8),
                                      blurRadius: 14,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.navigation_rounded,
                                  color: Colors.black,
                                  size: 20,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    )
                  : Container(
                      decoration: BoxDecoration(
                        color: AppTheme.cyberBlue,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.5),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.cyberBlue.withValues(alpha: 0.55),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ],
    );

    return Container(
      color: AppTheme.darkBackground,
      child: Stack(
        children: [
          Positioned.fill(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.0, end: targetTilt),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              builder: (context, tiltRadians, child) {
                if (tiltRadians == 0.0) return child!;
                final matrix = Matrix4.identity()
                  ..setEntry(3, 2, 0.00115)
                  ..rotateX(-tiltRadians);
                return Transform(
                  alignment: Alignment.bottomCenter,
                  transform: matrix,
                  child: Transform.scale(
                    scale: 1.0 + (tiltRadians * 0.42),
                    alignment: Alignment.bottomCenter,
                    child: child,
                  ),
                );
              },
              child: mapWidget,
            ),
          ),

          // Atmospheric 3D Horizon Sky & Fog
          if (is3D)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 120,
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        const Color(0xFF070C1B).withValues(alpha: 0.90),
                        const Color(0xFF0E1B36).withValues(alpha: 0.35),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // Right-middle Map Control Cluster (Compass, 3D/2D Toggle, Layers, Recenter, Zoom)
          Positioned(
            right: MediaQuery.sizeOf(context).width < 740 ? 10 : 16,
            bottom: MediaQuery.sizeOf(context).width < 740 ? 156 : 130,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MapToolButton(
                  icon: Icons.explore_outlined,
                  tooltip: "North-Up",
                  onTap: () => _mapController.rotate(0.0),
                ),
                const SizedBox(height: 8),
                _MapToolButton(
                  icon: is3D ? Icons.view_in_ar_rounded : Icons.map_rounded,
                  tooltip: is3D ? "3D Perspective (On)" : "2D Top-Down",
                  isActive: is3D,
                  onTap: navProvider.toggle3DView,
                ),
                const SizedBox(height: 8),
                _MapToolButton(
                  icon: Icons.layers_rounded,
                  tooltip: navProvider.tr("Map Layers"),
                  isActive: navProvider.showMapLayersSheet,
                  onTap: navProvider.toggleMapLayersSheet,
                ),
                const SizedBox(height: 8),
                _MapToolButton(
                  icon: Icons.my_location_rounded,
                  tooltip: "Live GPS / Recenter",
                  isActive: navProvider.hasLiveGpsFix,
                  onTap: () => navProvider.recenterOnLiveGps(zoom: 15.8),
                ),
                const SizedBox(height: 8),
                _MapToolButton(
                  icon: Icons.add_rounded,
                  tooltip: "Zoom In",
                  onTap: () {
                    _mapController.move(
                      _mapController.camera.center,
                      (_mapController.camera.zoom + 1.0).clamp(3.0, 19.0),
                    );
                  },
                ),
                const SizedBox(height: 6),
                _MapToolButton(
                  icon: Icons.remove_rounded,
                  tooltip: "Zoom Out",
                  onTap: () {
                    _mapController.move(
                      _mapController.camera.center,
                      (_mapController.camera.zoom - 1.0).clamp(3.0, 19.0),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Marker> _buildRoadChevrons(List<LatLng> pts) {
    final List<Marker> chevrons = [];
    final step = max(12, pts.length ~/ 12);
    for (int i = step; i < pts.length - 3; i += step) {
      final bearing = SimulationService.calculateBearing(pts[i], pts[i + 1]);
      chevrons.add(
        Marker(
          point: pts[i],
          width: 16,
          height: 16,
          child: IgnorePointer(
            child: Transform.rotate(
              angle: bearing * (pi / 180),
              child: Icon(
                Icons.keyboard_arrow_up_rounded,
                color: Colors.white.withValues(alpha: 0.92),
                size: 16,
              ),
            ),
          ),
        ),
      );
    }
    return chevrons;
  }

  Color _colorForState(SignalLightState state) {
    switch (state) {
      case SignalLightState.green:
        return AppTheme.neonGreen;
      case SignalLightState.yellow:
        return AppTheme.neonAmber;
      case SignalLightState.red:
        return AppTheme.signalRed;
    }
  }
}

/// Real-time 3D OSM Building Extrusion Painter with Painter's Algorithm Depth Sorting & Shading
class _Buildings3DPainter extends CustomPainter {
  final MapCamera camera;
  final List<Building3DFootprint> buildings;
  final bool is3DTilt;
  final bool isDarkStyle;

  const _Buildings3DPainter({
    required this.camera,
    required this.buildings,
    required this.is3DTilt,
    required this.isDarkStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final zoomScale = pow(2.0, (camera.zoom - 15.2).clamp(-2.0, 3.0)).toDouble();
    final tiltFactor = is3DTilt ? 1.0 : 0.42;

    // Project footprints & sort back-to-front by screen Y coordinate
    final List<({List<Offset> base, double heightPx, double centroidY})> projected = [];

    for (final b in buildings) {
      if (b.polygon.length < 3) continue;
      final basePts = <Offset>[];
      double sumY = 0;
      bool anyInViewport = false;
      for (final ll in b.polygon) {
        final pt = camera.latLngToScreenPoint(ll);
        final off = Offset(pt.x, pt.y);
        basePts.add(off);
        sumY += off.dy;
        if (off.dx >= -80 && off.dx <= size.width + 80 && off.dy >= -80 && off.dy <= size.height + 80) {
          anyInViewport = true;
        }
      }
      if (!anyInViewport) continue;

      final hPx = (b.heightMeters * 0.95 * zoomScale * tiltFactor).clamp(4.0, 120.0);
      projected.add((base: basePts, heightPx: hPx, centroidY: sumY / basePts.length));
    }

    projected.sort((a, b) => a.centroidY.compareTo(b.centroidY));

    final shadowPaint = Paint()..color = Colors.black.withValues(alpha: 0.24);
    final wallLightPaint = Paint()
      ..color = isDarkStyle
          ? const Color(0xFF1D2E4F).withValues(alpha: 0.86)
          : const Color(0xFF90A4AE).withValues(alpha: 0.78);
    final wallShadePaint = Paint()
      ..color = isDarkStyle
          ? const Color(0xFF121D36).withValues(alpha: 0.90)
          : const Color(0xFF607D8B).withValues(alpha: 0.82);
    final roofPaint = Paint()
      ..color = isDarkStyle
          ? const Color(0xFF23385E).withValues(alpha: 0.88)
          : const Color(0xFFCFD8DC).withValues(alpha: 0.86);
    final roofBorderPaint = Paint()
      ..color = isDarkStyle
          ? AppTheme.cyberBlue.withValues(alpha: 0.42)
          : Colors.white.withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (final item in projected) {
      final base = item.base;
      final h = item.heightPx;
      // Slight oblique top offset for crisp 3D depth
      final extrudeDx = -h * 0.14;
      final extrudeDy = -h;
      final roof = base.map((p) => Offset(p.dx + extrudeDx, p.dy + extrudeDy)).toList();

      // 1. Ground shadow
      final shadowPath = Path();
      for (int i = 0; i < base.length; i++) {
        final sp = Offset(base[i].dx + h * 0.22, base[i].dy + h * 0.14);
        if (i == 0) {
          shadowPath.moveTo(sp.dx, sp.dy);
        } else {
          shadowPath.lineTo(sp.dx, sp.dy);
        }
      }
      shadowPath.close();
      canvas.drawPath(shadowPath, shadowPaint);

      // 2. Extruded side walls
      for (int i = 0; i < base.length; i++) {
        final next = (i + 1) % base.length;
        final b1 = base[i];
        final b2 = base[next];
        final r1 = roof[i];
        final r2 = roof[next];

        final wallPath = Path()
          ..moveTo(b1.dx, b1.dy)
          ..lineTo(b2.dx, b2.dy)
          ..lineTo(r2.dx, r2.dy)
          ..lineTo(r1.dx, r1.dy)
          ..close();

        final facingLight = (b2.dx - b1.dx) > 0;
        canvas.drawPath(wallPath, facingLight ? wallLightPaint : wallShadePaint);
      }

      // 3. Elevated roof polygon + cyber edge
      final roofPath = Path();
      for (int i = 0; i < roof.length; i++) {
        if (i == 0) {
          roofPath.moveTo(roof[i].dx, roof[i].dy);
        } else {
          roofPath.lineTo(roof[i].dx, roof[i].dy);
        }
      }
      roofPath.close();
      canvas.drawPath(roofPath, roofPaint);
      canvas.drawPath(roofPath, roofBorderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _Buildings3DPainter oldDelegate) =>
      oldDelegate.camera != camera ||
      oldDelegate.buildings != buildings ||
      oldDelegate.is3DTilt != is3DTilt ||
      oldDelegate.isDarkStyle != isDarkStyle;
}

class _MapToolButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool isActive;

  const _MapToolButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.isActive = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 42,
            height: 42,
            decoration: AppTheme.glassCardDecoration(
              glowColor: isActive ? AppTheme.neonGreen : AppTheme.cyberBlue,
              showGlow: isActive,
              borderRadius: 12,
            ),
            child: Icon(
              icon,
              color: isActive ? AppTheme.neonGreen : Colors.white,
              size: 20,
            ),
          ),
        ),
      ),
    );
  }
}

class _PoiPin extends StatelessWidget {
  final PoiMarker poi;
  final bool isSelected;

  const _PoiPin({required this.poi, required this.isSelected});

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: isSelected ? 1.22 : 1.0,
      duration: const Duration(milliseconds: 200),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF101828),
          shape: BoxShape.circle,
          border: Border.all(
            color: isSelected ? Colors.white : poi.color,
            width: isSelected ? 2.8 : 2.0,
          ),
          boxShadow: [
            BoxShadow(
              color: poi.color.withValues(alpha: isSelected ? 0.85 : 0.45),
              blurRadius: isSelected ? 14 : 8,
            ),
          ],
        ),
        child: Icon(poi.icon, color: poi.color, size: 19),
      ),
    );
  }
}
