import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:provider/provider.dart';

import '../../models/building_3d.dart';
import '../../models/navigation_route.dart';
import '../../models/poi_marker.dart';
import '../../models/road_incident.dart';
import '../../models/traffic_signal.dart';
import '../../models/transit_and_ride.dart';
import '../../providers/navigation_provider.dart';
import '../../services/resilient_tile_provider.dart';
import '../../services/simulation_service.dart';
import '../theme/app_theme.dart';

class MapCanvas extends StatefulWidget {
  static const double minZoomLevel = 3.0;
  static const double maxZoomLevel = 30.0;

  static int maxNativeZoomForStyle(MapTileStyle style) {
    switch (style) {
      case MapTileStyle.terrainTopo:
        return 17;
      case MapTileStyle.cyberDark:
      case MapTileStyle.voyagerStreet:
      case MapTileStyle.satelliteHybrid:
        return 19;
    }
  }

  const MapCanvas({super.key});

  @override
  State<MapCanvas> createState() => _MapCanvasState();
}

class _MapCanvasState extends State<MapCanvas> with TickerProviderStateMixin {
  late final MapController _mapController;
  late final AnimationController _pulseController;
  late final ResilientTileProvider _tileProvider;
  int _lastCameraMoveRevision = -1;
  String? _lastRouteId;
  LatLng? _lastFollowedVehiclePos;
  bool _isPulseActive = false;

  // Luminance-inverting cool-slate matrix for watermark-free dark street maps
  static const List<double> _cyberDarkMatrix = [
    -0.84, 0.0, 0.0, 0.0, 232.0,
    0.0, -0.80, 0.0, 0.0, 240.0,
    0.0, 0.0, -0.68, 0.0, 255.0,
    0.0, 0.0, 0.0, 1.0, 0.0,
  ];

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _tileProvider = ResilientTileProvider();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
  }

  void _syncPulseAnimation(bool shouldAnimate) {
    if (shouldAnimate && !_isPulseActive) {
      _isPulseActive = true;
      _pulseController.repeat();
    } else if (!shouldAnimate && _isPulseActive) {
      _isPulseActive = false;
      _pulseController.stop();
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    unawaited(_tileProvider.closeShared());
    _mapController.dispose();
    super.dispose();
  }

  String _tileUrlFor(MapTileStyle style, bool trafficOn) {
    if (style == MapTileStyle.terrainTopo) {
      return 'https://{s}.tile.opentopomap.org/{z}/{x}/{y}.png';
    }
    if (style == MapTileStyle.satelliteHybrid) {
      return trafficOn
          ? 'https://mt{s}.google.com/vt/lyrs=y,traffic&x={x}&y={y}&z={z}'
          : 'https://mt{s}.google.com/vt/lyrs=y&x={x}&y={y}&z={z}';
    }
    return trafficOn
        ? 'https://mt{s}.google.com/vt/lyrs=m,traffic&x={x}&y={y}&z={z}'
        : 'https://mt{s}.google.com/vt/lyrs=m&x={x}&y={y}&z={z}';
  }

  String _fallbackTileUrlFor(MapTileStyle style) {
    if (style == MapTileStyle.satelliteHybrid) {
      return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
    }
    return 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  }

  List<String> _subdomainsFor(MapTileStyle style) {
    if (style == MapTileStyle.terrainTopo) {
      return const ['a', 'b', 'c'];
    }
    return const ['0', '1', '2', '3'];
  }

  String _formatShortDist(int meters) {
    if (meters >= 1000) {
      return "${(meters / 1000).toStringAsFixed(1)} km";
    }
    return "$meters m";
  }

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final route = navProvider.activeRoute;
    final is3D = navProvider.is3DView;
    final isDriveMode = navProvider.isInDriveMode;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isCompact = screenWidth < 740;
    final style = navProvider.mapTileStyle;
    final selectedTransit = navProvider.travelMode == TravelMode.transit
        ? navProvider.selectedTransitRoute
        : null;

    _syncPulseAnimation(isDriveMode || navProvider.selectedPoi != null);

    if (_lastCameraMoveRevision != navProvider.cameraMoveRevision ||
        _lastRouteId != route?.id) {
      _lastCameraMoveRevision = navProvider.cameraMoveRevision;
      _lastRouteId = route?.id;
      _lastFollowedVehiclePos = navProvider.cameraTarget;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _mapController.moveAndRotate(
          navProvider.cameraTarget,
          navProvider.requestedZoom,
          0.0,
        );
      });
    } else if (isDriveMode &&
        (navProvider.isSimulating || navProvider.isLiveGpsTracking) &&
        _lastFollowedVehiclePos != navProvider.vehiclePosition) {
      _lastFollowedVehiclePos = navProvider.vehiclePosition;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _mapController.moveAndRotate(
          navProvider.vehiclePosition,
          _mapController.camera.zoom,
          0.0,
        );
      });
    }

    final incidentPolylines = navProvider.visibleIncidents
        .where((inc) => inc.affectedPolyline.length >= 2)
        .toList();
    final signalPolydata = navProvider.showSignalsOverlay
        ? navProvider.signalGeoJsonPolydata
        : (
            signals: const <TrafficSignalNode>[],
            roadPolylines: const <List<LatLng>>[],
            junctionPolygons: const <List<LatLng>>[],
          );
    final hasSignalPolydata = navProvider.showSignalsOverlay &&
        (signalPolydata.roadPolylines.isNotEmpty ||
            signalPolydata.signals.any((s) => s.roadPolyline.length >= 2));
    final List<TrafficSignalNode> renderedSignals;
    if (!navProvider.showSignalsOverlay) {
      renderedSignals = const [];
    } else {
      final allSigs = signalPolydata.signals;
      final bounds = navProvider.mapViewportBounds;
      List<TrafficSignalNode> inView = allSigs;
      if (bounds != null) {
        inView = allSigs.where((sig) {
          final lat = sig.location.latitude;
          final lng = sig.location.longitude;
          return lat >= bounds.swLat &&
              lat <= bounds.neLat &&
              lng >= bounds.swLng &&
              lng <= bounds.neLng;
        }).toList();
      }
      if (inView.length <= 420) {
        renderedSignals = inView;
      } else {
        final onRoute = inView.where((s) => navProvider.isRouteSignal(s.id)).toList();
        final offRoute = inView.where((s) => !navProvider.isRouteSignal(s.id)).toList()
          ..sort((a, b) {
            final da = SimulationService.calculateDistanceMeters(navProvider.mapCenter, a.location);
            final db = SimulationService.calculateDistanceMeters(navProvider.mapCenter, b.location);
            return da.compareTo(db);
          });
        renderedSignals = [
          ...onRoute,
          ...offRoute.take(max(0, 420 - onRoute.length)),
        ];
      }
    }
    final hasAnyPolyline = route != null ||
        selectedTransit != null ||
        navProvider.viewportTransitLines.isNotEmpty ||
        navProvider.viewportTrafficFlows.isNotEmpty ||
        hasSignalPolydata ||
        incidentPolylines.isNotEmpty;

    final List<double>? activeMatrix = style == MapTileStyle.cyberDark ? _cyberDarkMatrix : null;

    final visiblePois = navProvider.visiblePois;
    final selectedPoiId = navProvider.selectedPoi?.id;
    final unselectedPois = visiblePois.where((p) => p.id != selectedPoiId).toList();
    final selectedPoi = navProvider.selectedPoi;
    final showPinLabels = navProvider.currentZoom >= 14.0 || navProvider.selectedPoiCategory != null;

    final bool isDarkCanvas =
        style == MapTileStyle.cyberDark || style == MapTileStyle.satelliteHybrid;

    final mapWidget = RepaintBoundary(
      child: FlutterMap(
        mapController: _mapController,
        options: MapOptions(
          backgroundColor:
              isDarkCanvas ? AppTheme.darkBackground : AppTheme.lightBackground,
          initialCenter: navProvider.cameraTarget,
          initialZoom: navProvider.requestedZoom,
          minZoom: MapCanvas.minZoomLevel,
          maxZoom: MapCanvas.maxZoomLevel,
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.all,
          ),
          onPositionChanged: (camera, hasGesture) {
            final vb = camera.visibleBounds;
            navProvider.onMapCameraChanged(
              camera.center,
              camera.zoom,
              hasGesture: hasGesture,
              bounds: (
                swLat: vb.south,
                swLng: vb.west,
                neLat: vb.north,
                neLng: vb.east,
              ),
            );
          },
          onTap: (_, _) => navProvider.selectPoi(null),
        ),
        children: [
          TileLayer(
            key: ValueKey('tile_${style.name}_${navProvider.showTrafficOverlay}'),
            urlTemplate: _tileUrlFor(style, navProvider.showTrafficOverlay),
            fallbackUrl: _fallbackTileUrlFor(style),
            subdomains: _subdomainsFor(style),
            minZoom: 0,
            maxZoom: double.infinity,
            minNativeZoom: 0,
            maxNativeZoom: MapCanvas.maxNativeZoomForStyle(style),
            userAgentPackageName: 'com.hyper_maps.app',
            tileProvider: _tileProvider,
            evictErrorTileStrategy: EvictErrorTileStrategy.dispose,
            errorTileCallback: (_, _, _) {},
            tileBuilder: activeMatrix != null
                ? (context, tileWidget, tile) => ColorFiltered(
                      colorFilter: ColorFilter.matrix(activeMatrix),
                      child: tileWidget,
                    )
                : null,
          ),

          // Satellite Aerial Relief Blend Layer (ArcGIS World Imagery primary + Google Sat fallback)
          // Avoids dual concurrent sockets against mt*.google.com and silences transient dropouts.
          if (is3D &&
              navProvider.satelliteReliefIn3D &&
              style != MapTileStyle.satelliteHybrid &&
              navProvider.currentZoom >= 13.0)
            Opacity(
              opacity: style == MapTileStyle.cyberDark ? 0.24 : 0.16,
              child: TileLayer(
                key: ValueKey('sat_3d_relief_${style.name}'),
                urlTemplate:
                    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
                fallbackUrl: 'https://mt{s}.google.com/vt/lyrs=s&x={x}&y={y}&z={z}',
                subdomains: const ['0', '1', '2', '3'],
                minZoom: 13,
                maxZoom: double.infinity,
                minNativeZoom: 0,
                maxNativeZoom: 19,
                userAgentPackageName: 'com.hyper_maps.app',
                tileProvider: _tileProvider,
                evictErrorTileStrategy: EvictErrorTileStrategy.dispose,
                errorTileCallback: (_, _, _) {},
              ),
            ),

          // Road-Accurate Polylines, Transit Metro/Train Legs, Live Traffic Flows & Diversions
          if (hasAnyPolyline)
            PolylineLayer(
              polylines: [
                if (route == null && navProvider.viewportTrafficFlows.isNotEmpty)
                  ...navProvider.viewportTrafficFlows.map(
                    (flow) => Polyline(
                      points: flow.points,
                      color: flow.congestion.color.withValues(alpha: 0.78),
                      strokeWidth: 4.5,
                      borderColor: Colors.black.withValues(alpha: 0.55),
                      borderStrokeWidth: 1.1,
                    ),
                  ),

                if (navProvider.showSignalsOverlay && signalPolydata.roadPolylines.isNotEmpty)
                  ...signalPolydata.roadPolylines.map(
                    (roadPts) => Polyline(
                      points: roadPts,
                      color: AppTheme.cyberBlue.withValues(alpha: route == null ? 0.25 : 0.16),
                      strokeWidth: route == null ? 3.4 : 2.6,
                    ),
                  ),

                // Signal-specific GeoJSON Polydata approach segments tinted by live signal state
                if (navProvider.showSignalsOverlay)
                  for (final sig in renderedSignals)
                    if (sig.roadPolyline.length >= 2)
                      Polyline(
                        points: sig.roadPolyline,
                        color: _colorForState(sig.currentState).withValues(
                          alpha: navProvider.nextTrafficSignal?.id == sig.id ? 0.72 : 0.45,
                        ),
                        strokeWidth: navProvider.nextTrafficSignal?.id == sig.id ? 6.5 : 4.8,
                        borderColor: Colors.black.withValues(alpha: 0.65),
                        borderStrokeWidth: 1.2,
                      ),

                // Google Maps Transit Layer: subtle dashed commuter rail underneath + vivid solid Metro bands on top
                if (navProvider.showTransitOverlay && navProvider.viewportTransitLines.isNotEmpty) ...[
                  for (final tLine in navProvider.viewportTransitLines.where(
                    (l) => l.type == TransitLineType.train && l.polyline.length >= 2,
                  )) ...[
                    Polyline(
                      points: tLine.polyline,
                      color: tLine.color.withValues(alpha: 0.45),
                      strokeWidth: is3D ? 3.2 : 2.6,
                      pattern: StrokePattern.dashed(segments: const [8, 6]),
                    ),
                  ],
                  for (final tLine in navProvider.viewportTransitLines.where(
                    (l) => l.type != TransitLineType.train && l.polyline.length >= 2,
                  )) ...[
                    Polyline(
                      points: tLine.polyline,
                      color: tLine.color.withValues(alpha: 0.94),
                      strokeWidth: is3D ? 5.2 : 4.4,
                      borderColor: (style == MapTileStyle.cyberDark ||
                              style == MapTileStyle.satelliteHybrid)
                          ? const Color(0xFF0F172A)
                          : Colors.white.withValues(alpha: 0.92),
                      borderStrokeWidth: 1.6,
                    ),
                  ],
                ],

                // Metro & Train Transit Legs when Transit mode is active (GeoJSON/Polyline road & rail snapped)
                if (selectedTransit != null)
                  for (final leg in selectedTransit.legs)
                    if (leg.polyline.length >= 2)
                      Polyline(
                        points: leg.polyline,
                        color: leg.lineColor,
                        strokeWidth: leg.type == TransitLineType.walk ? 4.2 : 6.8,
                        borderColor: (style == MapTileStyle.cyberDark ||
                                style == MapTileStyle.satelliteHybrid)
                            ? const Color(0xFF0F172A)
                            : Colors.white,
                        borderStrokeWidth: leg.type == TransitLineType.walk ? 1.4 : 2.2,
                        pattern: leg.type == TransitLineType.walk
                            ? StrokePattern.dotted(spacingFactor: 1.9)
                            : const StrokePattern.solid(),
                      ),

                // Google Maps-grade GeoJSON + Encoded Polyline Road & Alternate Corridors
                if (route != null && selectedTransit == null) ...[
                  ...navProvider.availableRoutes
                      .where((r) => r.id != route.id)
                      .map(
                        (alt) => Polyline(
                          points: alt.allPoints,
                          color: (style == MapTileStyle.cyberDark ||
                                  style == MapTileStyle.satelliteHybrid)
                              ? const Color(0xFF64748B).withValues(alpha: 0.78)
                              : const Color(0xFFA0AEC0),
                          strokeWidth: 6.0,
                          borderColor: (style == MapTileStyle.cyberDark ||
                                  style == MapTileStyle.satelliteHybrid)
                              ? const Color(0xFF0F172A)
                              : const Color(0xFF475569),
                          borderStrokeWidth: 2.0,
                        ),
                      ),

                  // Crisp outer route casing
                  Polyline(
                    points: navProvider.routePoints,
                    color: (style == MapTileStyle.cyberDark ||
                            style == MapTileStyle.satelliteHybrid)
                        ? const Color(0xFF0F172A).withValues(alpha: 0.75)
                        : const Color(0xFF174EA6),
                    strokeWidth: isDriveMode ? 14.0 : 11.5,
                  ),

                  if (navProvider.showTrafficOverlay)
                    ...route.segments.map((segment) {
                      return Polyline(
                        points: segment.points,
                        color: segment.congestion == CongestionLevel.freeFlow
                            ? const Color(0xFF1A73E8)
                            : segment.congestion.color,
                        strokeWidth: isDriveMode ? 9.5 : 7.5,
                        borderColor: const Color(0xFF174EA6).withValues(alpha: 0.85),
                        borderStrokeWidth: 1.2,
                      );
                    })
                  else
                    Polyline(
                      points: navProvider.routePoints,
                      color: const Color(0xFF1A73E8),
                      strokeWidth: isDriveMode ? 9.5 : 7.5,
                    ),
                ],

                for (final inc in incidentPolylines) ...[
                  Polyline(
                    points: inc.affectedPolyline,
                    color: inc.type.color.withValues(alpha: 0.25),
                    strokeWidth: isDriveMode ? 16.0 : 12.0,
                  ),
                  Polyline(
                    points: inc.affectedPolyline,
                    color: inc.type.color,
                    strokeWidth: isDriveMode ? 6.5 : 5.0,
                    borderColor: Colors.black87,
                    borderStrokeWidth: 1.4,
                    pattern: StrokePattern.dashed(segments: const [12, 8]),
                  ),
                ],
              ],
            ),

          // Full-Screen Architectural 3D Extruded OSM Buildings Layer
          if (navProvider.show3DBuildings && navProvider.buildings3D.isNotEmpty)
            Builder(
              builder: (ctx) {
                final camera = MapCamera.maybeOf(ctx);
                if (camera == null || camera.zoom < 12.8) {
                  return const SizedBox.shrink();
                }
                return IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _Buildings3DPainter(
                        camera: camera,
                        buildings: navProvider.buildings3D,
                        is3DMode: is3D,
                        isDarkStyle: style == MapTileStyle.cyberDark ||
                            style == MapTileStyle.satelliteHybrid,
                        isFullSatellite: style == MapTileStyle.satelliteHybrid,
                        hasSatelliteRelief: style == MapTileStyle.satelliteHybrid ||
                            (is3D && navProvider.satelliteReliefIn3D),
                      ),
                    ),
                  ),
                );
              },
            ),

          // Sculta Real-World Watertight 3D Landmark & Transit Projections (anchored on Satellite/3D footprints)
          if (navProvider.show3DBuildings &&
              (is3D || style == MapTileStyle.satelliteHybrid) &&
              navProvider.buildings3D.isNotEmpty)
            Builder(
              builder: (ctx) {
                final camera = MapCamera.maybeOf(ctx);
                if (camera == null || camera.zoom < 13.4) {
                  return const SizedBox.shrink();
                }
                return _Sculta3DProjectionLayer(
                  camera: camera,
                  buildings: navProvider.buildings3D,
                  isFullSatellite: style == MapTileStyle.satelliteHybrid,
                  isDarkStyle: style == MapTileStyle.cyberDark ||
                      style == MapTileStyle.satelliteHybrid,
                );
              },
            ),

          // Real GeoJSON Polygon Footprints for Category POIs, Searched Places & Signal Junction Stop-Zones
          if (visiblePois.any((p) => p.polygonPoints.length >= 3) ||
              (selectedPoi != null && selectedPoi.polygonPoints.length >= 3) ||
              (navProvider.showSignalsOverlay &&
                  navProvider.currentZoom >= 13.5 &&
                  signalPolydata.signals.isNotEmpty))
            PolygonLayer(
              polygons: [
                if (navProvider.showSignalsOverlay && navProvider.currentZoom >= 13.5)
                  for (final sig in renderedSignals)
                    Polygon(
                      points: sig.junctionStopZonePolygon(),
                      color: _colorForState(sig.currentState).withValues(
                        alpha: navProvider.nextTrafficSignal?.id == sig.id ? 0.28 : 0.16,
                      ),
                      borderColor: _colorForState(sig.currentState).withValues(
                        alpha: navProvider.nextTrafficSignal?.id == sig.id ? 0.95 : 0.70,
                      ),
                      borderStrokeWidth: navProvider.nextTrafficSignal?.id == sig.id ? 2.0 : 1.3,
                    ),
                for (final poi in visiblePois)
                  if (poi.polygonPoints.length >= 3)
                    Polygon(
                      points: poi.polygonPoints,
                      color: poi.color.withValues(
                        alpha: poi.id == selectedPoiId ? 0.24 : 0.12,
                      ),
                      borderColor: poi.color.withValues(
                        alpha: poi.id == selectedPoiId ? 0.95 : 0.65,
                      ),
                      borderStrokeWidth: poi.id == selectedPoiId ? 2.4 : 1.5,
                    ),
                if (selectedPoi != null &&
                    selectedPoi.polygonPoints.length >= 3 &&
                    !visiblePois.any((p) => p.id == selectedPoi.id))
                  Polygon(
                    points: selectedPoi.polygonPoints,
                    color: selectedPoi.color.withValues(alpha: 0.24),
                    borderColor: selectedPoi.color.withValues(alpha: 0.95),
                    borderStrokeWidth: 2.4,
                  ),
              ],
            ),

          // Markers Layer (Selected POI & Callouts rendered LAST so they sit cleanly on top)
          MarkerLayer(
            markers: [
              if (route != null && selectedTransit == null && navProvider.routePoints.length > 10)
                ..._buildRoadChevrons(navProvider.routePoints),

              // Primary Route Floating Google-Style ETA Callout Pill
              if (route != null &&
                  selectedTransit == null &&
                  !isDriveMode &&
                  navProvider.routePoints.length > 4)
                Marker(
                  point: navProvider.routePoints[(navProvider.routePoints.length * 0.38).round()],
                  width: 148,
                  height: 30,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A73E8),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white, width: 1.6),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.navigation_rounded, color: Colors.white, size: 12),
                          const SizedBox(width: 4),
                          Text(
                            '${route.totalDurationMins} min · ${route.routeBadge}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Interactive Alternate Route ETA Comparison Callout Pills
              if (route != null && selectedTransit == null)
                ...navProvider.availableRoutes
                    .where((r) => r.id != route.id && r.allPoints.length > 2)
                    .map((alt) {
                  final mid = alt.allPoints[(alt.allPoints.length * 0.62).round()];
                  final isDark = style == MapTileStyle.cyberDark ||
                      style == MapTileStyle.satelliteHybrid;
                  return Marker(
                    point: mid,
                    width: 136,
                    height: 30,
                    child: GestureDetector(
                      onTap: () => navProvider.selectRoute(alt),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A) : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark
                                ? Colors.white24
                                : const Color(0xFF64748B).withValues(alpha: 0.45),
                            width: 1.3,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.22),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${alt.totalDurationMins} min · ${alt.routeBadge}',
                            style: TextStyle(
                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),

              // Origin Start Dot when planning/viewing any route or transit corridor
              if ((route != null && navProvider.routePoints.isNotEmpty) ||
                  (selectedTransit != null && selectedTransit.allPoints.isNotEmpty))
                Marker(
                  point: selectedTransit != null
                      ? selectedTransit.allPoints.first
                      : navProvider.routePoints.first,
                  width: 18,
                  height: 18,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFF0F172A), width: 3.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                ),

              // Destination Pin Marker
              if ((route != null && navProvider.routePoints.isNotEmpty) ||
                  (selectedTransit != null && selectedTransit.allPoints.isNotEmpty))
                Marker(
                  point: selectedTransit != null
                      ? selectedTransit.allPoints.last
                      : navProvider.routePoints.last,
                  width: 34,
                  height: 34,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.signalRed,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2.2),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.signalRed.withValues(alpha: 0.45),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                    child: const Icon(Icons.flag_rounded, color: Colors.white, size: 17),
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
                      border: Border.all(color: Colors.white, width: 2),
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

              // Toll Plaza Markers
              if (route != null)
                ...route.tollPlazas.map((toll) {
                  final distM = SimulationService.calculateDistanceMeters(
                    navProvider.vehiclePosition,
                    toll.location,
                  ).round();
                  final isNextToll = navProvider.nextTollPlaza?.plaza.id == toll.id;
                  final borderColor = isNextToll ? AppTheme.neonAmber : AppTheme.deepPurpleAccent;
                  return Marker(
                    point: toll.location,
                    width: isNextToll ? 104 : 74,
                    height: 38,
                    alignment: Alignment.topCenter,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A1033).withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: borderColor,
                              width: isNextToll ? 1.8 : 1.2,
                            ),
                            boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 8)],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.toll_rounded, color: borderColor, size: 13),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  isNextToll ? "TOLL ${_formatShortDist(distM)}" : "TOLL",
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        CustomPaint(
                          size: const Size(12, 7),
                          painter: _PinTipPainter(color: borderColor),
                        ),
                      ],
                    ),
                  );
                }),

              // Road Incidents, Diversions & Closures
              ...navProvider.visibleIncidents.map((inc) {
                final isDiv = inc.type.isDiversionOrClosure;
                if (isDiv) {
                  final badgeText = inc.type == IncidentType.roadClosure ? "CLOSED" : "DIVERSION";
                  return Marker(
                    point: inc.location,
                    width: 96,
                    height: 36,
                    alignment: Alignment.topCenter,
                    child: GestureDetector(
                      onTap: () => navProvider.focusOnLocation(inc.location),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1C1308).withValues(alpha: 0.94),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: inc.type.color, width: 1.4),
                              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8)],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(inc.type.icon, color: inc.type.color, size: 12),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    badgeText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: inc.type.color,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 9.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          CustomPaint(
                            size: const Size(10, 6),
                            painter: _PinTipPainter(color: inc.type.color),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return Marker(
                  point: inc.location,
                  width: 38,
                  height: 38,
                  child: GestureDetector(
                    onTap: () => navProvider.focusOnLocation(inc.location),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        shape: BoxShape.circle,
                        border: Border.all(color: inc.type.color, width: 2.0),
                        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8)],
                      ),
                      child: Icon(inc.type.icon, color: inc.type.color, size: 18),
                    ),
                  ),
                );
              }),

              // Speed Limit Signs
              if (navProvider.showSpeedLimitsOverlay && navProvider.currentZoom >= 13.0)
                ...navProvider.visibleSpeedLimitZones.take(18).map((zone) {
                  return Marker(
                    point: zone.location,
                    width: 28,
                    height: 28,
                    child: GestureDetector(
                      onTap: () => navProvider.focusOnLocation(zone.location),
                      child: Container(
                        decoration: BoxDecoration(
                          color: zone.isSchoolOrHospitalZone
                              ? const Color(0xFFFFF8E1)
                              : Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: zone.isSchoolOrHospitalZone
                                ? AppTheme.neonAmber
                                : AppTheme.signalRed,
                            width: 2.4,
                          ),
                          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 5)],
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          "${zone.speedLimitKmH}",
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.w900,
                            fontSize: 9.5,
                            height: 1.0,
                          ),
                        ),
                      ),
                    ),
                  );
                }),

              // Speed Cameras
              if (navProvider.showCamerasOverlay)
                ...navProvider.visibleSpeedCameras.map((cam) {
                  final isAlerting = navProvider.activeSpeedCameraAlert?.id == cam.id;
                  return Marker(
                    point: cam.location,
                    width: isAlerting ? 50 : 42,
                    height: isAlerting ? 50 : 42,
                    child: GestureDetector(
                      onTap: () => navProvider.focusOnLocation(cam.location),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isAlerting ? AppTheme.signalRed : AppTheme.cyberBlue,
                            width: 1.8,
                          ),
                          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8)],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.camera_alt_rounded,
                              color: isAlerting ? AppTheme.signalRed : AppTheme.cyberBlue,
                              size: 12,
                            ),
                            Text(
                              "${cam.speedLimitKmH}",
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 9.5,
                                height: 1.0,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),

              // Road-Aligned Green Directional Movement Arrows along GeoJSON Polydata
              if (navProvider.showSignalsOverlay && navProvider.currentZoom >= 14.0)
                for (final signal in renderedSignals)
                  if (signal.currentState == SignalLightState.green ||
                      signal.permittedGreenLanes.isNotEmpty)
                    for (final flow in signal.flowArrowPositions())
                      Marker(
                        point: flow.point,
                        width: 22,
                        height: 22,
                        child: IgnorePointer(
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF0A101D).withValues(alpha: 0.88),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: signal.currentState == SignalLightState.green
                                    ? AppTheme.neonGreen
                                    : AppTheme.neonGreen.withValues(alpha: 0.65),
                                width: 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppTheme.neonGreen.withValues(alpha: 0.45),
                                  blurRadius: 6,
                                ),
                              ],
                            ),
                            child: Center(
                              child: Transform.rotate(
                                angle: flow.bearingDegrees * (pi / 180.0),
                                child: Icon(
                                  signal.currentState == SignalLightState.green
                                      ? Icons.navigation_rounded
                                      : Icons.turn_left_rounded,
                                  color: AppTheme.neonGreen,
                                  size: 13,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

              // Live Traffic Signals (GeoJSON + Polydata + 3-Bulb Signal Head + Direction Icons + Real-Time Countdown)
              if (navProvider.showSignalsOverlay)
                ...renderedSignals.map((signal) {
                  final sigColor = _colorForState(signal.currentState);
                  final isNext = navProvider.nextTrafficSignal?.id == signal.id;
                  final detailedBadge = navProvider.currentZoom >= 12.8 || isNext;

                  return Marker(
                    point: signal.location,
                    width: detailedBadge ? (isNext ? 128 : 108) : 52,
                    height: detailedBadge ? (isNext ? 54 : 46) : 26,
                    alignment: Alignment.topCenter,
                    child: GestureDetector(
                      onTap: () => navProvider.focusOnLocation(
                        signal.location,
                        zoom: max(navProvider.currentZoom, 16.5),
                      ),
                      child: detailedBadge
                          ? _TrafficSignalMapBadge(
                              signal: signal,
                              statusColor: sigColor,
                              isNext: isNext,
                            )
                          : FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0A101D).withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: sigColor.withValues(alpha: 0.85), width: 1.1),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: sigColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      "${signal.remainingSeconds}s",
                                      style: TextStyle(
                                        color: sigColor,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 10,
                                        height: 1.0,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                    ),
                  );
                }),

              // Active Transit Route Boarding & Alighting Station Pins
              if (selectedTransit != null)
                for (final leg in selectedTransit.legs)
                  if (leg.type != TransitLineType.walk && leg.polyline.isNotEmpty) ...[
                    Marker(
                      point: leg.polyline.first,
                      width: 146,
                      height: 34,
                      alignment: Alignment.center,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: leg.lineColor,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white, width: 1.6),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.30),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(leg.type.icon, color: Colors.white, size: 12),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                '${leg.lineCode} · ${leg.fromStation}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (leg.polyline.length >= 2)
                      Marker(
                        point: leg.polyline.last,
                        width: 16,
                        height: 16,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: leg.lineColor, width: 3.2),
                            boxShadow: const [
                              BoxShadow(color: Colors.black26, blurRadius: 4),
                            ],
                          ),
                        ),
                      ),
                  ],

              // Deduplicated Colored Metro Line Badges along continuous corridors
              if (navProvider.showTransitOverlay &&
                  navProvider.currentZoom >= 11.6 &&
                  navProvider.viewportTransitLines.isNotEmpty)
                ...(() {
                  final seenLineNames = <String>{};
                  final lineBadges = <Marker>[];
                  for (final tLine in navProvider.viewportTransitLines) {
                    if (tLine.type == TransitLineType.train ||
                        tLine.polyline.length < 4) {
                      continue;
                    }
                    final cleanName = tLine.name.trim();
                    if (cleanName.isEmpty ||
                        cleanName == 'Metro' ||
                        cleanName == 'Rail') {
                      continue;
                    }
                    if (!seenLineNames.add(cleanName.toLowerCase())) continue;
                    final midPt = tLine.polyline[tLine.polyline.length ~/ 2];
                    lineBadges.add(
                      Marker(
                        point: midPt,
                        width: 118,
                        height: 22,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: tLine.color,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: Colors.white, width: 1.3),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              cleanName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                    if (lineBadges.length >= 16) break;
                  }
                  return lineBadges;
                })(),

              // Google Maps-Style Transit Station Pins & Adaptive Labels
              if (navProvider.showTransitOverlay && navProvider.viewportTransitStations.isNotEmpty)
                ...navProvider.viewportTransitStations
                    .where((st) => !visiblePois.any((p) => p.id == st.id))
                    .take(kIsWeb ? 60 : 90)
                    .map((station) {
                  final showTitle = navProvider.currentZoom >= 12.4;
                  final isDarkMap = style == MapTileStyle.cyberDark ||
                      style == MapTileStyle.satelliteHybrid;
                  final isMetro = station.icon == Icons.subway_rounded;
                  return Marker(
                    point: station.location,
                    width: showTitle ? 132 : 24,
                    height: showTitle ? 46 : 24,
                    alignment: Alignment.topCenter,
                    child: GestureDetector(
                      onTap: () => navProvider.selectPoi(station, focusCamera: true),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomCenter,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (showTitle)
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 128),
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 2),
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isDarkMap
                                        ? const Color(0xFF0A101D).withValues(alpha: 0.92)
                                        : Colors.white.withValues(alpha: 0.96),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: station.color.withValues(alpha: 0.78),
                                      width: 1.15,
                                    ),
                                  ),
                                  child: Text(
                                    station.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: isDarkMap ? Colors.white : const Color(0xFF0F172A),
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            Container(
                              width: isMetro ? 20 : 18,
                              height: isMetro ? 20 : 18,
                              decoration: BoxDecoration(
                                color: station.color,
                                borderRadius: BorderRadius.circular(isMetro ? 5 : 99),
                                border: Border.all(color: Colors.white, width: 1.7),
                              ),
                              child: Icon(
                                station.icon,
                                color: Colors.white,
                                size: isMetro ? 12 : 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),

              // Unselected POI Markers (Google Maps-style teardrop pins + labels)
              if (navProvider.showPoisOverlay)
                ...unselectedPois.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final poi = entry.value;
                  final showLabel = showPinLabels && idx < 10;
                  return Marker(
                    point: poi.location,
                    width: showLabel ? 160 : 44,
                    height: showLabel ? 72 : 48,
                    alignment: Alignment.topCenter,
                    child: GestureDetector(
                      onTap: () => navProvider.selectPoi(poi, focusCamera: true),
                      child: _GoogleStylePoiPin(
                        poi: poi,
                        isSelected: false,
                        showLabel: showLabel,
                        pulseAnimation: _pulseController,
                      ),
                    ),
                  );
                }),

              // Searched Place Pin (when no category POI is selected or distinct from selectedPoi)
              if (route == null &&
                  navProvider.searchedPlacePin != null &&
                  selectedPoi?.id != navProvider.searchedPlacePin!.id)
                Marker(
                  point: navProvider.searchedPlacePin!.location,
                  width: 210,
                  height: 98,
                  alignment: Alignment.topCenter,
                  child: GestureDetector(
                    onTap: () => navProvider.selectSearchedPlace(navProvider.searchedPlacePin!),
                    child: _GoogleStylePoiPin(
                      poi: PoiMarker(
                        id: navProvider.searchedPlacePin!.id,
                        title: navProvider.searchedPlacePin!.title,
                        address: navProvider.searchedPlacePin!.subtitle,
                        location: navProvider.searchedPlacePin!.location,
                        category: PoiCategory.restArea,
                        icon: Icons.place_rounded,
                        color: AppTheme.signalRed,
                      ),
                      isSelected: true,
                      showLabel: true,
                      pulseAnimation: _pulseController,
                    ),
                  ),
                ),

              // Highlighted Selected POI Marker (drawn ON TOP with pulsing halo + Google-Maps callout)
              if (selectedPoi != null)
                Marker(
                  point: selectedPoi.location,
                  width: 210,
                  height: 98,
                  alignment: Alignment.topCenter,
                  child: GestureDetector(
                    onTap: () => navProvider.selectPoi(selectedPoi, focusCamera: true),
                    child: _GoogleStylePoiPin(
                      poi: selectedPoi,
                      isSelected: true,
                      showLabel: true,
                      pulseAnimation: _pulseController,
                    ),
                  ),
                ),

              // Vehicle Marker
              Marker(
                point: navProvider.vehiclePosition,
                width: isDriveMode ? 90 : 32,
                height: isDriveMode ? 90 : 32,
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
                                          AppTheme.primaryBlue.withValues(alpha: 0.0),
                                          AppTheme.primaryBlue.withValues(alpha: 0.45),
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
                                      color:
                                          AppTheme.cyberBlue.withValues(alpha: (1 - pulse) * 0.6),
                                      width: 2,
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [AppTheme.cyberBlue, AppTheme.primaryBlue],
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                    ),
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 2),
                                    boxShadow: [
                                      BoxShadow(
                                        color: AppTheme.primaryBlue.withValues(alpha: 0.7),
                                        blurRadius: 12,
                                      ),
                                    ],
                                  ),
                                  child: const Icon(
                                    Icons.navigation_rounded,
                                    color: Colors.white,
                                    size: 19,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      )
                    : Container(
                        decoration: BoxDecoration(
                          color: AppTheme.primaryBlue,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: [
                            BoxShadow(
                              color: AppTheme.primaryBlue.withValues(alpha: 0.55),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ],
      ),
    );

    return Container(
      color: AppTheme.darkBackground,
      child: Stack(
        children: [
          Positioned.fill(child: mapWidget),

          // Subtle 3D Atmospheric Horizon Vignette when 3D Layout Mode is active
          if (is3D)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 84,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        (style == MapTileStyle.cyberDark || style == MapTileStyle.satelliteHybrid
                                ? const Color(0xFF070D19)
                                : const Color(0xFFF1F5F9))
                            .withValues(alpha: style == MapTileStyle.cyberDark || style == MapTileStyle.satelliteHybrid ? 0.42 : 0.30),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // Top-Right Sleek Unified HyperMaps Quick Controls (Traffic, Metro & Rail, Attractions)
          if (!isCompact &&
              !isDriveMode &&
              !navProvider.showMapLayersSheet &&
              !navProvider.showHazardsBoard &&
              !navProvider.showAllSignalsBoard &&
              !navProvider.showDirectionsStepsSheet)
            Positioned(
              top: 16,
              right: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _HyperMapsQuickFeatureBar(navProvider: navProvider),
                  if (navProvider.showTransitOverlay && !navProvider.hasActiveRoute) ...[
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: navProvider.openTransitPlanner,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: AppTheme.glassCardDecoration(
                          context: context,
                          glowColor: AppTheme.logoAzure,
                          showGlow: true,
                          borderRadius: 10,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (navProvider.isLoadingTransitOverlay &&
                                navProvider.viewportTransitLines.isEmpty &&
                                navProvider.viewportTransitStations.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: SizedBox(
                                  width: 11,
                                  height: 11,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.6,
                                    color: AppTheme.crispAccent(context, AppTheme.cyberBlue),
                                  ),
                                ),
                              )
                            else
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Icon(
                                  Icons.directions_subway_rounded,
                                  color: AppTheme.crispAccent(context, AppTheme.cyberBlue),
                                  size: 13.5,
                                ),
                              ),
                            Text(
                              (navProvider.viewportTransitLines.isNotEmpty ||
                                      navProvider.viewportTransitStations.isNotEmpty)
                                  ? 'Transit Mode · ${navProvider.viewportTransitLines.length} Lines · ${navProvider.viewportTransitStations.length} Stations · Plan Route'
                                  : (navProvider.isLoadingTransitOverlay
                                      ? 'Transit Mode · Loading Metro & Rail...'
                                      : 'Transit Mode Active · Plan Metro & Rail Route'),
                              style: TextStyle(
                                color: AppTheme.inkPrimary(context),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (navProvider.travelMode != TravelMode.transit) ...[
                              const SizedBox(width: 6),
                              InkWell(
                                onTap: navProvider.toggleTransitOverlay,
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 13,
                                  color: AppTheme.inkMuted(context),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

          // Left-side Live Speedometer HUD Badge
          Positioned(
            left: isCompact ? 10 : 16,
            bottom: isCompact ? (isDriveMode ? 128 : 112) : 130,
            child: _LiveSpeedometerBadge(
              speedKmH: navProvider.vehicleSpeedKmH,
              isLiveGps: navProvider.isLiveGpsTracking || navProvider.hasLiveGpsFix,
              speedLimitKmH: navProvider.currentRoadSpeedLimitKmH,
              nextSpeedLimitKmH: navProvider.upcomingSpeedLimitChange?.zone.speedLimitKmH,
              autoSyncActive: navProvider.autoRefreshEnabled,
              compact: isCompact,
            ),
          ),

          // Sleek Unified Right-Side Map Control Dock (Google Maps / Apple Maps grade)
          Positioned(
            right: isCompact ? 10 : 16,
            bottom: isCompact ? (isDriveMode ? 128 : 112) : 130,
            child: Container(
              decoration: AppTheme.glassCardDecoration(
                context: context,
                borderRadius: 14,
                opacity: 0.94,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _DockIconButton(
                    icon: Icons.explore_outlined,
                    tooltip: "North-Up",
                    compact: isCompact,
                    onTap: () => _mapController.rotate(0.0),
                  ),
                  _dockDivider(context),
                  _DockIconButton(
                    icon: is3D ? Icons.view_in_ar_rounded : Icons.map_rounded,
                    tooltip: is3D ? "3D Buildings (On)" : "2D Flat Map",
                    isActive: is3D,
                    compact: isCompact,
                    onTap: navProvider.toggle3DView,
                  ),
                  _dockDivider(context),
                  _DockIconButton(
                    icon: Icons.layers_rounded,
                    tooltip: navProvider.tr("Map Layers"),
                    isActive: navProvider.showMapLayersSheet,
                    compact: isCompact,
                    onTap: navProvider.toggleMapLayersSheet,
                  ),
                  _dockDivider(context),
                  _DockIconButton(
                    icon: Icons.my_location_rounded,
                    tooltip: "Live GPS / Recenter",
                    isActive: navProvider.hasLiveGpsFix || navProvider.isLiveGpsTracking,
                    compact: isCompact,
                    onTap: () => navProvider.recenterOnLiveGps(zoom: 16.0),
                  ),
                  _dockDivider(context),
                  _DockIconButton(
                    icon: Icons.add_rounded,
                    tooltip: "Zoom In",
                    compact: isCompact,
                    onTap: () {
                      _mapController.move(
                        _mapController.camera.center,
                        (_mapController.camera.zoom + 1.0)
                            .clamp(MapCanvas.minZoomLevel, MapCanvas.maxZoomLevel),
                      );
                    },
                  ),
                  _dockDivider(context),
                  _DockIconButton(
                    icon: Icons.remove_rounded,
                    tooltip: "Zoom Out",
                    compact: isCompact,
                    onTap: () {
                      _mapController.move(
                        _mapController.camera.center,
                        (_mapController.camera.zoom - 1.0)
                            .clamp(MapCanvas.minZoomLevel, MapCanvas.maxZoomLevel),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dockDivider(BuildContext context) {
    return Container(
      width: 24,
      height: 1,
      color: AppTheme.dividerColor(context),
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

class _HyperMapsQuickFeatureBar extends StatelessWidget {
  final NavigationProvider navProvider;

  const _HyperMapsQuickFeatureBar({required this.navProvider});

  @override
  Widget build(BuildContext context) {
    final transitActive =
        navProvider.selectedPoiCategory == PoiCategory.transitHub ||
        navProvider.showTransitOverlay;
    final attractionsActive = navProvider.selectedPoiCategory == PoiCategory.attraction;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: AppTheme.glassCardDecoration(
        context: context,
        borderRadius: 14,
        opacity: 0.94,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _QuickToggleButton(
            icon: Icons.traffic_rounded,
            label: navProvider.tr('Live Traffic'),
            active: navProvider.showTrafficOverlay,
            color: AppTheme.neonGreen,
            onTap: navProvider.toggleTrafficOverlay,
          ),
          _divider(context),
          _QuickToggleButton(
            icon: Icons.lightbulb_circle_rounded,
            label: navProvider.activeSignals.isNotEmpty
                ? '${navProvider.tr('Signals')} (${navProvider.activeSignals.length})'
                : navProvider.tr('Signals'),
            active: navProvider.showSignalsOverlay,
            color: AppTheme.neonAmber,
            onTap: navProvider.toggleSignalsOverlay,
          ),
          _divider(context),
          _QuickToggleButton(
            icon: Icons.directions_subway_rounded,
            label: navProvider.tr('Metro & Trains'),
            active: transitActive,
            color: AppTheme.logoRoyalBlue,
            onTap: () {
              if (navProvider.selectedPoiCategory == PoiCategory.transitHub) {
                navProvider.selectPoiCategory(null);
                if (navProvider.showTransitOverlay &&
                    navProvider.travelMode != TravelMode.transit) {
                  navProvider.toggleTransitOverlay();
                }
              } else {
                navProvider.selectPoiCategory(PoiCategory.transitHub);
              }
            },
          ),
          _divider(context),
          _QuickToggleButton(
            icon: Icons.attractions_rounded,
            label: navProvider.tr('Attractions'),
            active: attractionsActive,
            color: AppTheme.logoCoral,
            onTap: () => navProvider.selectPoiCategory(
              attractionsActive ? null : PoiCategory.attraction,
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: AppTheme.dividerColor(context),
    );
  }
}

class _QuickToggleButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final Color color;
  final VoidCallback onTap;

  const _QuickToggleButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final light = AppTheme.isLight(context);
    final accent = AppTheme.crispAccent(context, color);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? accent.withValues(alpha: light ? 0.12 : 0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active ? accent.withValues(alpha: 0.60) : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13.5,
              color: active ? accent : AppTheme.inkMuted(context),
            ),
            const SizedBox(width: 5),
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
          ],
        ),
      ),
    );
  }
}

/// Google Maps-Style Teardrop Pin with Selected Pulsing Halo & Floating Callout Card
class _GoogleStylePoiPin extends StatelessWidget {
  final PoiMarker poi;
  final bool isSelected;
  final bool showLabel;
  final Animation<double> pulseAnimation;

  const _GoogleStylePoiPin({
    required this.poi,
    required this.isSelected,
    required this.showLabel,
    required this.pulseAnimation,
  });

  @override
  Widget build(BuildContext context) {
    final pinColor = isSelected ? const Color(0xFFEA4335) : poi.color;
    final pinSize = isSelected ? 38.0 : 28.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (isSelected)
          Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF0B111E).withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: pinColor.withValues(alpha: 0.85), width: 1.2),
              boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 3))],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    poi.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const Icon(Icons.star_rounded, color: AppTheme.neonAmber, size: 11),
                const SizedBox(width: 1),
                Text(
                  poi.rating.toStringAsFixed(1),
                  style: const TextStyle(
                    color: AppTheme.neonAmber,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          )
        else if (showLabel)
          Container(
            margin: const EdgeInsets.only(bottom: 2),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF0E1523).withValues(alpha: 0.90),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Colors.white12),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
            ),
            child: Text(
              poi.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),

        Stack(
          alignment: Alignment.center,
          children: [
            if (isSelected)
              AnimatedBuilder(
                animation: pulseAnimation,
                builder: (_, _) {
                  final v = pulseAnimation.value;
                  return Container(
                    width: 36 + v * 22,
                    height: 36 + v * 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: pinColor.withValues(alpha: (1 - v) * 0.25),
                      border: Border.all(
                        color: pinColor.withValues(alpha: (1 - v) * 0.7),
                        width: 1.5,
                      ),
                    ),
                  );
                },
              ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: pinSize,
                  height: pinSize,
                  decoration: BoxDecoration(
                    color: pinColor,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white,
                      width: isSelected ? 2.6 : 2.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isSelected
                            ? pinColor.withValues(alpha: 0.7)
                            : Colors.black.withValues(alpha: 0.55),
                        blurRadius: isSelected ? 12 : 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Icon(
                    poi.icon,
                    color: Colors.white,
                    size: isSelected ? 19 : 14,
                  ),
                ),
                CustomPaint(
                  size: Size(isSelected ? 14 : 10, isSelected ? 9 : 6),
                  painter: _PinTipPainter(color: pinColor),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _PinTipPainter extends CustomPainter {
  final Color color;

  const _PinTipPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _PinTipPainter oldDelegate) => oldDelegate.color != color;
}

class _Buildings3DPainter extends CustomPainter {
  final MapCamera camera;
  final List<Building3DFootprint> buildings;
  final bool is3DMode;
  final bool isDarkStyle;
  final bool isFullSatellite;
  final bool hasSatelliteRelief;

  const _Buildings3DPainter({
    required this.camera,
    required this.buildings,
    required this.is3DMode,
    required this.isDarkStyle,
    this.isFullSatellite = false,
    this.hasSatelliteRelief = false,
  });

  static final Map<String, TextPainter> _badgePainterCache = {};

  static TextPainter _cachedBadgePainter(String text, double fontSize) {
    final key = '${text}_$fontSize';
    return _badgePainterCache.putIfAbsent(key, () {
      return TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: Colors.white,
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
  }

  static bool _isPriorityArchetype(String k) {
    return k == 'metro_station' ||
        k == 'rrts_station' ||
        k == 'train_station' ||
        k == 'arch_monument' ||
        k == 'taj_mausoleum' ||
        k == 'tower_minaret' ||
        k == 'mosque_dome' ||
        k == 'historic_fort' ||
        k == 'temple_heritage' ||
        k == 'monument_attraction' ||
        k == 'school_campus' ||
        k == 'metro_bridge_3d' ||
        k == 'rail_bridge_3d' ||
        k == 'railway_track_3d' ||
        k == 'bridge_3d' ||
        k == 'water_river' ||
        k == 'park_terrain' ||
        k == 'hill_terrain' ||
        k == 'mall';
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || buildings.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final zoomScale = pow(2.0, (camera.zoom - 15.0).clamp(-2.0, 3.0)).toDouble();
    final extrudeFactor = is3DMode ? 1.24 : 0.0;
    final focalX = size.width * 0.50;
    final focalY = size.height * 0.86;
    final vb = camera.visibleBounds;
    final cullSouth = vb.south - 0.008;
    final cullNorth = vb.north + 0.008;
    final cullWest = vb.west - 0.010;
    final cullEast = vb.east + 0.010;

    final List<({
      List<Offset> base,
      double heightPx,
      double minHeightPx,
      double centroidY,
      double centroidX,
      bool priority,
      int layerBucket,
      Building3DFootprint source,
    })> projected = [];

    for (final b in buildings) {
      if (b.polygon.length < 3) continue;
      // O(1) instant bounding-box viewport reject before projecting any LatLng vertices
      if (b.minLat != null && b.maxLat != null && b.minLon != null && b.maxLon != null) {
        if (b.maxLat! < cullSouth ||
            b.minLat! > cullNorth ||
            b.maxLon! < cullWest ||
            b.minLon! > cullEast) {
          continue;
        }
      } else {
        final anchor = b.polygon.first;
        if (anchor.latitude < cullSouth ||
            anchor.latitude > cullNorth ||
            anchor.longitude < cullWest ||
            anchor.longitude > cullEast) {
          continue;
        }
      }

      final basePts = <Offset>[];
      double sumX = 0;
      double sumY = 0;
      double minX = double.infinity, maxX = -double.infinity;
      double minY = double.infinity, maxY = -double.infinity;
      bool anyInViewport = false;
      final int vertexStep = b.polygon.length > 36 ? (b.polygon.length / 28).ceil() : 1;
      for (int vi = 0; vi < b.polygon.length; vi += vertexStep) {
        final pt = camera.latLngToScreenPoint(b.polygon[vi]);
        if (!pt.x.isFinite || !pt.y.isFinite) continue;
        final off = Offset(pt.x, pt.y);
        basePts.add(off);
        sumX += off.dx;
        sumY += off.dy;
        if (off.dx < minX) minX = off.dx;
        if (off.dx > maxX) maxX = off.dx;
        if (off.dy < minY) minY = off.dy;
        if (off.dy > maxY) maxY = off.dy;
        if (off.dx >= -140 &&
            off.dx <= size.width + 140 &&
            off.dy >= -140 &&
            off.dy <= size.height + 140) {
          anyInViewport = true;
        }
      }
      if (!anyInViewport || basePts.length < 3) continue;

      final kLower = (b.kind ?? '').toLowerCase();
      final isPriority = _isPriorityArchetype(kLower);
      if (!isPriority && (maxX - minX) < 3.0 && (maxY - minY) < 3.0 && camera.zoom < 15.6) {
        continue;
      }

      final int bucket = kLower == 'water_river'
          ? 0
          : ((kLower == 'park_terrain' || kLower == 'hill_terrain')
              ? 1
              : ((kLower == 'bridge_3d' ||
                      kLower == 'metro_bridge_3d' ||
                      kLower == 'rail_bridge_3d' ||
                      kLower == 'railway_track_3d')
                  ? 2
                  : 3));

      final hPx = !is3DMode
          ? 0.0
          : (bucket <= 1
              ? (b.heightMeters * 0.65 * zoomScale * extrudeFactor).clamp(2.0, 26.0)
              : (b.heightMeters * 0.94 * zoomScale * extrudeFactor).clamp(5.0, 130.0));
      final mhPx = is3DMode && b.minHeightMeters > 0
          ? (b.minHeightMeters * 0.94 * zoomScale * extrudeFactor)
              .clamp(0.0, max<double>(0.0, hPx - 2.5))
              .toDouble()
          : 0.0;
      projected.add((
        base: basePts,
        heightPx: hPx,
        minHeightPx: mhPx,
        centroidY: sumY / basePts.length,
        centroidX: sumX / basePts.length,
        priority: isPriority,
        layerBucket: bucket,
        source: b,
      ));
    }

    // Adaptive 60-FPS per-frame cap across Web, Mobile & Desktop while prioritizing landmarks, bridges & stations
    final int maxBuildings = kIsWeb ? 180 : 280;
    if (projected.length > maxBuildings) {
      projected.sort((a, b) {
        if (a.layerBucket != b.layerBucket) {
          return a.layerBucket.compareTo(b.layerBucket);
        }
        if (a.priority != b.priority) return a.priority ? -1 : 1;
        return b.heightPx.compareTo(a.heightPx);
      });
      projected.removeRange(maxBuildings, projected.length);
    }

    projected.sort((a, b) {
      if (a.layerBucket != b.layerBucket) {
        return a.layerBucket.compareTo(b.layerBucket);
      }
      final dy = a.centroidY.compareTo(b.centroidY);
      if (dy != 0) return dy;
      return a.heightPx.compareTo(b.heightPx);
    });

    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: isFullSatellite ? 0.24 : 0.14);
    final wallPaint = Paint()..style = PaintingStyle.fill;
    final roofPaint = Paint()..style = PaintingStyle.fill;
    final rimPaint = Paint()..style = PaintingStyle.stroke;
    final wallEdgePaint = Paint()
      ..color = isDarkStyle
          ? Colors.black.withValues(alpha: 0.34)
          : Colors.black.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;
    final floorLinePaint = Paint()
      ..color = isDarkStyle
          ? AppTheme.cyberBlue.withValues(alpha: 0.18)
          : Colors.white.withValues(alpha: 0.26)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65;
    final mullionPaint = Paint()
      ..color = isDarkStyle
          ? AppTheme.logoCyan.withValues(alpha: 0.16)
          : Colors.white.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6;
    final windowGlowPaint = Paint()
      ..color = isDarkStyle
          ? const Color(0xFF93C5FD).withValues(alpha: 0.30)
          : Colors.white.withValues(alpha: 0.30);
    final warmWindowPaint = Paint()
      ..color = const Color(0xFFFDE68A).withValues(alpha: isFullSatellite ? 0.32 : 0.22);
    final detailStrokePaint = Paint()..style = PaintingStyle.stroke;
    final badgeFillPaint = Paint()..style = PaintingStyle.fill;
    final badgeBorderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;

    final bool drawDetailedWindows = camera.zoom >= 15.6 && projected.length <= 240;
    final double wallAlpha = isFullSatellite ? 0.78 : 0.94;
    // Let actual satellite rooftop imagery shine straight through in Full Satellite 3D mode
    final double roofAlpha = isFullSatellite ? 0.08 : (hasSatelliteRelief ? 0.88 : 0.95);

    for (final item in projected) {
      final b = item.source;
      final h = item.heightPx;
      final mh = item.minHeightPx;
      final k = (b.kind ?? '').toLowerCase();
      final mat = (b.material ?? '').toLowerCase();
      final roofShape = (b.roofShape ?? '').toLowerCase();

      final perspX = ((item.centroidX - focalX) / max(1.0, size.width)).clamp(-0.6, 0.6);
      final perspY = ((focalY - item.centroidY) / max(1.0, size.height)).clamp(-0.2, 0.9);
      Offset extrudeDelta(double pxHeight) => Offset(
            (-0.14 + perspX * 0.44) * pxHeight,
            -(0.72 + perspY * 0.34) * pxHeight,
          );

      // Bucket 0: 3D Water Rivers, Lakes & Canals (Sunken reflective basin + water ripples)
      if (k == 'water_river') {
        final waterPath = Path();
        double wMinX = double.infinity, wMaxX = -double.infinity;
        double wMinY = double.infinity, wMaxY = -double.infinity;
        for (int i = 0; i < item.base.length; i++) {
          final p = item.base[i];
          if (p.dx < wMinX) wMinX = p.dx;
          if (p.dx > wMaxX) wMaxX = p.dx;
          if (p.dy < wMinY) wMinY = p.dy;
          if (p.dy > wMaxY) wMaxY = p.dy;
          if (i == 0) {
            waterPath.moveTo(p.dx, p.dy);
          } else {
            waterPath.lineTo(p.dx, p.dy);
          }
        }
        waterPath.close();
        roofPaint.color = isDarkStyle
            ? const Color(0xFF0C4A6E).withValues(alpha: 0.72)
            : const Color(0xFF38BDF8).withValues(alpha: isFullSatellite ? 0.38 : 0.74);
        canvas.drawPath(waterPath, roofPaint);
        rimPaint
          ..color = isDarkStyle
              ? const Color(0xFF0284C7)
              : const Color(0xFF0369A1).withValues(alpha: 0.55)
          ..strokeWidth = 1.6;
        canvas.drawPath(waterPath, rimPaint);
        if ((wMaxX - wMinX) >= 24.0 && (wMaxY - wMinY) >= 14.0) {
          detailStrokePaint
            ..color = Colors.white.withValues(alpha: isDarkStyle ? 0.16 : 0.42)
            ..strokeWidth = 1.2;
          final cx = (wMinX + wMaxX) * 0.5;
          final cy = (wMinY + wMaxY) * 0.5;
          canvas.drawLine(Offset(cx - 14, cy - 3), Offset(cx + 10, cy - 3), detailStrokePaint);
          canvas.drawLine(Offset(cx - 6, cy + 4), Offset(cx + 16, cy + 4), detailStrokePaint);
        }
        continue;
      }

      // Bucket 1: 3D Parks, Gardens & Natural Hills / Forest Terrains with 3D Trees
      if (k == 'park_terrain' || k == 'hill_terrain') {
        final isHill = k == 'hill_terrain';
        final turfPath = Path();
        double pMinX = double.infinity, pMaxX = -double.infinity;
        double pMinY = double.infinity, pMaxY = -double.infinity;
        final delta = is3DMode ? extrudeDelta(isHill ? max(8.0, h * 0.65) : 2.6) : Offset.zero;
        final turfTop = item.base.map((p) => p + delta).toList();
        for (int i = 0; i < turfTop.length; i++) {
          final p = turfTop[i];
          if (p.dx < pMinX) pMinX = p.dx;
          if (p.dx > pMaxX) pMaxX = p.dx;
          if (p.dy < pMinY) pMinY = p.dy;
          if (p.dy > pMaxY) pMaxY = p.dy;
          if (i == 0) {
            turfPath.moveTo(p.dx, p.dy);
          } else {
            turfPath.lineTo(p.dx, p.dy);
          }
        }
        turfPath.close();

        // Low terrain side bevel along south edges
        if (is3DMode) {
          wallPaint.color = isHill
              ? (isDarkStyle ? const Color(0xFF4D5E46) : const Color(0xFF8C7A5B))
              : (isDarkStyle ? const Color(0xFF065F46) : const Color(0xFF16A34A));
          for (int i = 0; i < item.base.length; i++) {
            final next = (i + 1) % item.base.length;
            final wall = Path()
              ..moveTo(item.base[i].dx, item.base[i].dy)
              ..lineTo(item.base[next].dx, item.base[next].dy)
              ..lineTo(turfTop[next].dx, turfTop[next].dy)
              ..lineTo(turfTop[i].dx, turfTop[i].dy)
              ..close();
            canvas.drawPath(wall, wallPaint);
          }
        }

        roofPaint.color = isHill
            ? (isDarkStyle
                ? const Color(0xFF3F4F3C).withValues(alpha: 0.72)
                : const Color(0xFFA3B18A).withValues(alpha: isFullSatellite ? 0.35 : 0.78))
            : (isDarkStyle
                ? const Color(0xFF14532D).withValues(alpha: 0.56)
                : const Color(0xFF86EFAC).withValues(alpha: isFullSatellite ? 0.28 : 0.62));
        canvas.drawPath(turfPath, roofPaint);
        rimPaint
          ..color = isHill ? const Color(0xFF65A30D) : const Color(0xFF22C55E).withValues(alpha: 0.7)
          ..strokeWidth = 1.1;
        canvas.drawPath(turfPath, rimPaint);

        // Stepped hill contour terrace or procedural 3D trees inside park
        if (isHill && turfTop.length >= 3) {
          final apex = Offset(item.centroidX, item.centroidY) + delta * 1.8;
          final inner = Path();
          for (int i = 0; i < turfTop.length; i++) {
            final ip = Offset.lerp(turfTop[i], apex, 0.52)!;
            if (i == 0) {
              inner.moveTo(ip.dx, ip.dy);
            } else {
              inner.lineTo(ip.dx, ip.dy);
            }
          }
          inner.close();
          roofPaint.color = isDarkStyle
              ? const Color(0xFF52664E).withValues(alpha: 0.85)
              : const Color(0xFFCBD5B8).withValues(alpha: 0.85);
          canvas.drawPath(inner, roofPaint);
        } else if (is3DMode && (pMaxX - pMinX) >= 22.0 && (pMaxY - pMinY) >= 18.0) {
          final treeCount = min(7, max(2, ((pMaxX - pMinX) * (pMaxY - pMinY) / 1400).round()));
          for (int t = 0; t < treeCount; t++) {
            final anchor = turfTop[t % turfTop.length];
            final tp = Offset.lerp(anchor, Offset((pMinX + pMaxX) * 0.5, (pMinY + pMaxY) * 0.5), 0.35 + (t % 3) * 0.14)!;
            badgeFillPaint.color = Colors.black.withValues(alpha: 0.16);
            canvas.drawCircle(tp.translate(2.5, 2.0), 4.6, badgeFillPaint);
            badgeFillPaint.color = isDarkStyle ? const Color(0xFF15803D) : const Color(0xFF16A34A);
            canvas.drawCircle(tp, 4.4, badgeFillPaint);
            badgeFillPaint.color = isDarkStyle ? const Color(0xFF22C55E) : const Color(0xFF4ADE80);
            canvas.drawCircle(tp.translate(-1.0, -1.6), 3.1, badgeFillPaint);
          }
        }
        continue;
      }

      // Bucket 2: 3D Ground Railway Lines, Flyovers, Road Bridges, Rail Bridges & Metro Line Bridges
      if (k == 'railway_track_3d') {
        final trackLift = is3DMode ? extrudeDelta(1.6) : Offset.zero;
        final deckPts = item.base.map((p) => p + trackLift).toList();
        final ballastPath = Path();
        for (int i = 0; i < deckPts.length; i++) {
          if (i == 0) {
            ballastPath.moveTo(deckPts[i].dx, deckPts[i].dy);
          } else {
            ballastPath.lineTo(deckPts[i].dx, deckPts[i].dy);
          }
        }
        ballastPath.close();
        roofPaint.color = isDarkStyle
            ? const Color(0xFF334155).withValues(alpha: 0.86)
            : const Color(0xFF94A3B8).withValues(alpha: 0.82);
        rimPaint
          ..color = isDarkStyle ? const Color(0xFF64748B) : const Color(0xFF475569)
          ..strokeWidth = 1.4;
        canvas.drawPath(ballastPath, roofPaint);
        canvas.drawPath(ballastPath, rimPaint);
        continue;
      }

      if (k == 'bridge_3d' || k == 'metro_bridge_3d' || k == 'rail_bridge_3d') {
        final bool isMetroViaduct = k == 'metro_bridge_3d';
        final bool isRailBridge = k == 'rail_bridge_3d';
        double bMinX = double.infinity, bMaxX = -double.infinity;
        double bMinY = double.infinity, bMaxY = -double.infinity;
        for (final gp in item.base) {
          if (gp.dx < bMinX) bMinX = gp.dx;
          if (gp.dx > bMaxX) bMaxX = gp.dx;
          if (gp.dy < bMinY) bMinY = gp.dy;
          if (gp.dy > bMaxY) bMaxY = gp.dy;
        }
        final double spanPx = sqrt(
          (bMaxX - bMinX) * (bMaxX - bMinX) + (bMaxY - bMinY) * (bMaxY - bMinY),
        );
        // Short road bridges & canal culverts render flush like a sleek modern road deck
        final bool isCompactRoadBridge =
            !isMetroViaduct && !isRailBridge && spanPx < 85.0;

        final double liftPx = (!is3DMode || isCompactRoadBridge)
            ? 0.0
            : (isMetroViaduct
                ? min(4.8, max(2.8, mh > 0 ? mh * 0.65 : 4.2))
                : (isRailBridge
                    ? min(3.8, max(2.2, mh > 0 ? mh * 0.55 : 3.2))
                    : min(2.8, max(1.6, mh > 0 ? mh * 0.42 : 2.2))));
        final deckLift = liftPx > 0 ? extrudeDelta(liftPx) : Offset.zero;
        final deckPts = deckLift == Offset.zero
            ? item.base
            : item.base.map((p) => p + deckLift).toList();
        final deckPath = Path();
        for (int i = 0; i < deckPts.length; i++) {
          final dp = deckPts[i];
          if (i == 0) {
            deckPath.moveTo(dp.dx, dp.dy);
          } else {
            deckPath.lineTo(dp.dx, dp.dy);
          }
        }
        deckPath.close();

        // Subtle grounded shadow (flush for compact culverts, soft offset for major flyovers)
        if (!isCompactRoadBridge && liftPx > 0) {
          final groundShadow = Path();
          for (int i = 0; i < item.base.length; i++) {
            final gp = item.base[i];
            if (i == 0) {
              groundShadow.moveTo(gp.dx + 1.8, gp.dy + 2.2);
            } else {
              groundShadow.lineTo(gp.dx + 1.8, gp.dy + 2.2);
            }
          }
          groundShadow.close();
          wallPaint.color = Colors.black.withValues(alpha: isFullSatellite ? 0.22 : 0.10);
          canvas.drawPath(groundShadow, wallPaint);
        }

        // Slender piers ONLY on long elevated flyovers / viaducts (never on small culverts)
        if (is3DMode && !isCompactRoadBridge && spanPx >= 110.0 && deckPts.length >= 6) {
          detailStrokePaint
            ..color = (isMetroViaduct
                    ? const Color(0xFF0369A1)
                    : (isRailBridge ? const Color(0xFF047857) : const Color(0xFF64748B)))
                .withValues(alpha: 0.55)
            ..strokeWidth = isMetroViaduct ? 2.4 : 2.0
            ..strokeCap = StrokeCap.round;
          final pierStep = max(2, deckPts.length ~/ 5);
          for (int pIdx = pierStep; pIdx < deckPts.length - 1; pIdx += pierStep) {
            canvas.drawLine(deckPts[pIdx], item.base[pIdx], detailStrokePaint);
          }
        }

        // Sleek semi-translucent road/viaduct deck surface
        roofPaint.color = isMetroViaduct
            ? (isDarkStyle
                ? const Color(0xFF1E3A8A).withValues(alpha: 0.80)
                : const Color(0xFF93C5FD).withValues(alpha: 0.72))
            : (isRailBridge
                ? (isDarkStyle
                    ? const Color(0xFF064E3B).withValues(alpha: 0.80)
                    : const Color(0xFF6EE7B7).withValues(alpha: 0.70))
                : (isDarkStyle
                    ? const Color(0xFF334155).withValues(alpha: isCompactRoadBridge ? 0.56 : 0.76)
                    : const Color(0xFFF1F5F9).withValues(alpha: isCompactRoadBridge ? 0.62 : 0.80)));
        // Thin modern architectural guardrail outline
        rimPaint
          ..color = (isMetroViaduct
                  ? const Color(0xFF0284C7)
                  : (isRailBridge ? const Color(0xFF059669) : const Color(0xFF64748B)))
              .withValues(alpha: isCompactRoadBridge ? 0.45 : 0.72)
          ..strokeWidth = isCompactRoadBridge ? 0.95 : 1.15
          ..strokeJoin = StrokeJoin.round;
        canvas.drawPath(deckPath, roofPaint);
        canvas.drawPath(deckPath, rimPaint);
        continue;
      }

      // Bucket 3: Buildings, Corporate Towers, Apartments, Schools, Transit Stations & Iconic Monuments
      final minLift = mh > 0 ? extrudeDelta(mh) : Offset.zero;
      final base = mh > 0
          ? item.base.map((p) => p + minLift).toList()
          : item.base;

      final bool isRrtsStation = k == 'rrts_station' || k.contains('rrts');
      final bool isMetroStation = !isRrtsStation &&
          (k == 'metro_station' || k.contains('subway') || k.contains('metro'));
      final bool isTrainStation = !isMetroStation &&
          !isRrtsStation &&
          (k == 'train_station' ||
              k.contains('station') ||
              k.contains('train') ||
              k.contains('platform') ||
              k.contains('transportation'));
      final bool isArchMonument = k == 'arch_monument';
      final bool isTajMausoleum = k == 'taj_mausoleum';
      final bool isTowerMinaret = k == 'tower_minaret';
      final bool isMosqueDome = k == 'mosque_dome';
      final bool isHistoricFort = k == 'historic_fort' ||
          k.contains('fort') ||
          k.contains('castle') ||
          k.contains('palace');
      final bool isTempleHeritage = k == 'temple_heritage' ||
          k.contains('temple') ||
          k.contains('worship') ||
          k.contains('church') ||
          k.contains('gurudwara');
      final bool isMonumentAttraction = k == 'monument_attraction' ||
          k.contains('monument') ||
          k.contains('museum') ||
          k.contains('attraction');
      final bool isSchoolCampus = k == 'school_campus' ||
          k.contains('school') ||
          k.contains('college') ||
          k.contains('university');
      final bool isMall = k == 'mall' ||
          k == 'retail' ||
          k == 'supermarket' ||
          k == 'marketplace';
      final bool isIndustrial = k == 'industrial' ||
          k == 'warehouse' ||
          k == 'factory' ||
          k == 'manufacture' ||
          k == 'shed' ||
          k == 'hangar' ||
          k == 'works' ||
          k == 'garage';
      final bool isSmallHouse = k == 'house' ||
          k == 'detached' ||
          k == 'bungalow' ||
          k == 'villa' ||
          k == 'cottage' ||
          k == 'terrace' ||
          k == 'hut' ||
          k == 'cabin';
      final bool isCorporateTower = !isRrtsStation &&
          !isMetroStation &&
          !isTrainStation &&
          !isArchMonument &&
          !isTajMausoleum &&
          !isTowerMinaret &&
          !isMosqueDome &&
          !isHistoricFort &&
          !isTempleHeritage &&
          !isMonumentAttraction &&
          !isSchoolCampus &&
          !isMall &&
          !isIndustrial &&
          !isSmallHouse &&
          (k == 'corporate_tower' ||
              k == 'commercial' ||
              k == 'office' ||
              k == 'hotel' ||
              mat.contains('glass'));
      final bool isApartments = !isCorporateTower &&
          !isSchoolCampus &&
          (k == 'apartments' || k == 'residential' || k == 'dormitory');
      final bool isCivicTransit = !isRrtsStation &&
          !isMetroStation &&
          !isTrainStation &&
          !isSchoolCampus &&
          (k.contains('hospital') ||
              k.contains('public') ||
              k.contains('civic'));
      final bool isBrick = mat.contains('brick') || mat.contains('terracotta');

      Color baseLight;
      Color baseDark;
      Color roofTop;
      Color roofBottom;
      Color roofRim;

      if (isRrtsStation) {
        baseLight = isDarkStyle ? const Color(0xFF0284C7) : const Color(0xFF22D3EE);
        baseDark = isDarkStyle ? const Color(0xFF075985) : const Color(0xFF0369A1);
        roofTop = isDarkStyle ? const Color(0xFF38BDF8) : const Color(0xFFCFFAFE);
        roofBottom = isDarkStyle ? const Color(0xFF0369A1) : const Color(0xFF67E8F9);
        roofRim = const Color(0xFF0284C7);
      } else if (isMetroStation) {
        baseLight = isDarkStyle ? const Color(0xFF1D4ED8) : const Color(0xFF38BDF8);
        baseDark = isDarkStyle ? const Color(0xFF0F2964) : const Color(0xFF1D4ED8);
        roofTop = isDarkStyle ? const Color(0xFF38BDF8) : const Color(0xFFBAE6FD);
        roofBottom = isDarkStyle ? const Color(0xFF1E40AF) : const Color(0xFF7DD3FC);
        roofRim = const Color(0xFF0284C7);
      } else if (isTrainStation) {
        baseLight = isDarkStyle ? const Color(0xFF0F766E) : const Color(0xFF34D399);
        baseDark = isDarkStyle ? const Color(0xFF064E3B) : const Color(0xFF047857);
        roofTop = isDarkStyle ? const Color(0xFF2DD4BF) : const Color(0xFFA7F3D0);
        roofBottom = isDarkStyle ? const Color(0xFF115E59) : const Color(0xFF6EE7B7);
        roofRim = const Color(0xFF059669);
      } else if (isArchMonument) {
        // India Gate: Pale Honey Agra/Bharatpur sandstone
        baseLight = isDarkStyle ? const Color(0xFFD4A373) : const Color(0xFFE6C29F);
        baseDark = isDarkStyle ? const Color(0xFF8B5E3C) : const Color(0xFFB08458);
        roofTop = isDarkStyle ? const Color(0xFFE9CFAF) : const Color(0xFFF3DEC0);
        roofBottom = isDarkStyle ? const Color(0xFFB08458) : const Color(0xFFD4A373);
        roofRim = const Color(0xFFB45309);
      } else if (isTajMausoleum) {
        // Taj Mahal / Humayun Marble Ivory
        baseLight = const Color(0xFFFAF8F5);
        baseDark = isDarkStyle ? const Color(0xFF94A3B8) : const Color(0xFFCBD5E1);
        roofTop = const Color(0xFFFFFFFF);
        roofBottom = const Color(0xFFE2E8F0);
        roofRim = const Color(0xFFF59E0B);
      } else if (isTowerMinaret) {
        // Qutub Minar: Fluted Red Sandstone & Buff Sandstone
        baseLight = isDarkStyle ? const Color(0xFFB85D43) : const Color(0xFFD17A5A);
        baseDark = isDarkStyle ? const Color(0xFF632B1D) : const Color(0xFF8C3E2B);
        roofTop = const Color(0xFFE9B896);
        roofBottom = const Color(0xFFC26D4A);
        roofRim = const Color(0xFF9A3412);
      } else if (isMosqueDome) {
        // Jama Masjid: Red Sandstone base + Crisp Marble domes
        baseLight = isDarkStyle ? const Color(0xFF9F4D36) : const Color(0xFFC86D51);
        baseDark = isDarkStyle ? const Color(0xFF532216) : const Color(0xFF7C3623);
        roofTop = const Color(0xFFF8FAFC);
        roofBottom = const Color(0xFFCBD5E1);
        roofRim = const Color(0xFFD97706);
      } else if (isHistoricFort) {
        baseLight = isDarkStyle ? const Color(0xFF9F4D36) : const Color(0xFFC86D51);
        baseDark = isDarkStyle ? const Color(0xFF532216) : const Color(0xFF7C3623);
        roofTop = isDarkStyle ? const Color(0xFFB85D42) : const Color(0xFFE49B7D);
        roofBottom = isDarkStyle ? const Color(0xFF7C3623) : const Color(0xFFC86D51);
        roofRim = isDarkStyle ? const Color(0xFFFDBA74) : const Color(0xFF9A3412);
      } else if (isTempleHeritage) {
        // Akshardham & Carved Temples: Rose/Cream Sandstone + Golden Shikhara
        baseLight = isDarkStyle ? const Color(0xFFB6986E) : const Color(0xFFF3DEC6);
        baseDark = isDarkStyle ? const Color(0xFF695335) : const Color(0xFFB69A72);
        roofTop = isDarkStyle ? const Color(0xFFF59E0B) : const Color(0xFFFDE047);
        roofBottom = isDarkStyle ? const Color(0xFFB45309) : const Color(0xFFF59E0B);
        roofRim = const Color(0xFFD97706);
      } else if (isMonumentAttraction) {
        baseLight = isDarkStyle ? const Color(0xFF94A3B8) : const Color(0xFFECEFF3);
        baseDark = isDarkStyle ? const Color(0xFF475569) : const Color(0xFF94A3B8);
        roofTop = isDarkStyle ? const Color(0xFF14B8A6) : const Color(0xFF5EEAD4);
        roofBottom = isDarkStyle ? const Color(0xFF0F766E) : const Color(0xFF2DD4BF);
        roofRim = const Color(0xFF0D9488);
      } else if (isSchoolCampus) {
        // Warm Academic Cream-Brick Walls + Indigo/Slate Educational Campus Roof
        baseLight = isDarkStyle ? const Color(0xFF8C6B5D) : const Color(0xFFF3E5D8);
        baseDark = isDarkStyle ? const Color(0xFF4B352D) : const Color(0xFFB38D79);
        roofTop = isDarkStyle ? const Color(0xFF6366F1) : const Color(0xFFA5B4FC);
        roofBottom = isDarkStyle ? const Color(0xFF4338CA) : const Color(0xFF818CF8);
        roofRim = const Color(0xFF4F46E5);
      } else if (isMall) {
        baseLight = isDarkStyle ? const Color(0xFF9D4B5A) : const Color(0xFFF2A679);
        baseDark = isDarkStyle ? const Color(0xFF562331) : const Color(0xFFB55D4B);
        roofTop = isDarkStyle ? const Color(0xFFF59E0B) : const Color(0xFFFDE68A);
        roofBottom = isDarkStyle ? const Color(0xFFBE4B64) : const Color(0xFFF7B29B);
        roofRim = isDarkStyle
            ? const Color(0xFFFBBF24).withValues(alpha: 0.85)
            : const Color(0xFFD97706).withValues(alpha: 0.90);
      } else if (isIndustrial) {
        baseLight = isDarkStyle ? const Color(0xFF475569) : const Color(0xFF8C99A6);
        baseDark = isDarkStyle ? const Color(0xFF1E293B) : const Color(0xFF52606D);
        roofTop = isDarkStyle ? const Color(0xFF64748B) : const Color(0xFFB0BCC7);
        roofBottom = isDarkStyle ? const Color(0xFF334155) : const Color(0xFF8996A3);
        roofRim = isDarkStyle
            ? const Color(0xFFF59E0B).withValues(alpha: 0.55)
            : const Color(0xFFD97706).withValues(alpha: 0.65);
      } else if (isSmallHouse) {
        baseLight = isDarkStyle ? const Color(0xFF6D584B) : const Color(0xFFE7DDD0);
        baseDark = isDarkStyle ? const Color(0xFF3E3028) : const Color(0xFFB5A492);
        roofTop = isDarkStyle ? const Color(0xFF9A4E3B) : const Color(0xFFD67858);
        roofBottom = isDarkStyle ? const Color(0xFF6E3527) : const Color(0xFFB5593E);
        roofRim = isDarkStyle
            ? const Color(0xFFFDBA74).withValues(alpha: 0.45)
            : Colors.white.withValues(alpha: 0.78);
      } else if (isCorporateTower) {
        // Sleek Curtain-Glass Corporate IT Tower
        baseLight = isDarkStyle ? const Color(0xFF1E4E79) : const Color(0xFF6BA3CE);
        baseDark = isDarkStyle ? const Color(0xFF0A1D37) : const Color(0xFF375C7D);
        roofTop = isDarkStyle ? const Color(0xFF38BDF8) : const Color(0xFFE0F2FE);
        roofBottom = isDarkStyle ? const Color(0xFF1D4ED8) : const Color(0xFF93C5FD);
        roofRim = isDarkStyle
            ? AppTheme.cyberBlue.withValues(alpha: 0.85)
            : Colors.white.withValues(alpha: 0.95);
      } else if (isApartments) {
        // Residential Apartments Complex
        baseLight = isDarkStyle ? const Color(0xFF4C5E78) : const Color(0xFFDAD5CC);
        baseDark = isDarkStyle ? const Color(0xFF283345) : const Color(0xFF948D82);
        roofTop = isDarkStyle ? const Color(0xFF64748B) : const Color(0xFFF3EFEA);
        roofBottom = isDarkStyle ? const Color(0xFF475569) : const Color(0xFFD6CFC4);
        roofRim = isDarkStyle
            ? const Color(0xFF94A3B8)
            : Colors.white.withValues(alpha: 0.90);
      } else if (isCivicTransit) {
        baseLight = isDarkStyle ? const Color(0xFF1F5768) : const Color(0xFF7EA9AD);
        baseDark = isDarkStyle ? const Color(0xFF0E2B36) : const Color(0xFF4A737A);
        roofTop = isDarkStyle ? const Color(0xFF2E7387) : const Color(0xFFD3E8EA);
        roofBottom = isDarkStyle ? const Color(0xFF184452) : const Color(0xFFB5D3D6);
        roofRim = isDarkStyle
            ? AppTheme.neonGreen.withValues(alpha: 0.58)
            : Colors.white.withValues(alpha: 0.88);
      } else if (isBrick) {
        baseLight = isDarkStyle ? const Color(0xFF6B423B) : const Color(0xFFB88878);
        baseDark = isDarkStyle ? const Color(0xFF3A221E) : const Color(0xFF7C5549);
        roofTop = isDarkStyle ? const Color(0xFF7A4B42) : const Color(0xFFD6A899);
        roofBottom = isDarkStyle ? const Color(0xFF53322B) : const Color(0xFFBD8C7D);
        roofRim = isDarkStyle
            ? const Color(0xFFFCA5A5).withValues(alpha: 0.45)
            : Colors.white.withValues(alpha: 0.82);
      } else {
        baseLight = isDarkStyle ? const Color(0xFF2A4066) : const Color(0xFFB9C4CF);
        baseDark = isDarkStyle ? const Color(0xFF14213B) : const Color(0xFF788796);
        roofTop = isDarkStyle ? const Color(0xFF385380) : const Color(0xFFE5EAF0);
        roofBottom = isDarkStyle ? const Color(0xFF243757) : const Color(0xFFCDD6DF);
        roofRim = isDarkStyle
            ? AppTheme.cyberBlue.withValues(alpha: 0.42)
            : Colors.white.withValues(alpha: 0.84);
      }

      if (b.wallColor != null) {
        baseLight = Color.lerp(b.wallColor!, Colors.white, isDarkStyle ? 0.08 : 0.18)!;
        baseDark = Color.lerp(b.wallColor!, Colors.black, isDarkStyle ? 0.48 : 0.34)!;
      }
      if (b.roofColor != null) {
        roofTop = Color.lerp(b.roofColor!, Colors.white, 0.20)!;
        roofBottom = Color.lerp(b.roofColor!, Colors.black, 0.14)!;
      }

      if (h <= 0.5) {
        final footprint = Path();
        for (int i = 0; i < base.length; i++) {
          if (i == 0) {
            footprint.moveTo(base[i].dx, base[i].dy);
          } else {
            footprint.lineTo(base[i].dx, base[i].dy);
          }
        }
        footprint.close();
        roofPaint.color = roofTop.withValues(alpha: isFullSatellite ? 0.24 : 0.84);
        rimPaint
          ..color = roofRim
          ..strokeWidth = 1.0;
        canvas.drawPath(footprint, roofPaint);
        canvas.drawPath(footprint, rimPaint);
        continue;
      }

      // Dedicated Tapered Cylindrical Rendering for Qutub Minar & Towers
      if (isTowerMinaret || roofShape == 'minar') {
        final baseCenter = Offset(item.centroidX, item.centroidY);
        final topCenter = baseCenter + extrudeDelta(h);
        final baseR = 9.5;
        badgeFillPaint.color = Colors.black.withValues(alpha: 0.18);
        canvas.drawOval(
          Rect.fromCenter(center: baseCenter.translate(h * 0.35, h * 0.18), width: baseR * 2.1, height: baseR * 1.4),
          badgeFillPaint,
        );
        for (int tier = 0; tier < 3; tier++) {
          final t0 = tier / 3.0;
          final t1 = (tier + 1) / 3.0;
          final p0 = Offset.lerp(baseCenter, topCenter, t0)!;
          final p1 = Offset.lerp(baseCenter, topCenter, t1)!;
          final r0 = baseR * (1.0 - t0 * 0.48);
          final r1 = baseR * (1.0 - t1 * 0.48);
          final tierPoly = Path()
            ..moveTo(p0.dx - r0, p0.dy)
            ..lineTo(p0.dx + r0, p0.dy)
            ..lineTo(p1.dx + r1, p1.dy)
            ..lineTo(p1.dx - r1, p1.dy)
            ..close();
          wallPaint.color = (tier == 1 ? const Color(0xFFD68C6B) : baseLight);
          canvas.drawPath(tierPoly, wallPaint);
          canvas.drawPath(tierPoly, wallEdgePaint);
          // Projecting sandstone balcony ring
          badgeFillPaint.color = roofTop;
          canvas.drawOval(
            Rect.fromCenter(center: p1, width: r1 * 2.6, height: r1 * 1.2),
            badgeFillPaint,
          );
        }
        badgeFillPaint.color = const Color(0xFFF59E0B);
        canvas.drawCircle(topCenter.translate(0, -4), 3.6, badgeFillPaint);
        continue;
      }

      final wallDelta = extrudeDelta(h - mh);
      final roof = base.map((p) => p + wallDelta).toList();

      // Skip ground shadow on tiny houses/dense clutter for crisp 60 FPS frame budget
      if (h >= 10.0 || item.priority || projected.length <= 180) {
        final shadowPath = Path();
        final sOffX = h * 0.38;
        final sOffY = h * 0.22;
        for (int i = 0; i < item.base.length; i++) {
          final gp = item.base[i];
          if (i == 0) {
            shadowPath.moveTo(gp.dx + sOffX, gp.dy + sOffY);
          } else {
            shadowPath.lineTo(gp.dx + sOffX, gp.dy + sOffY);
          }
        }
        shadowPath.close();
        canvas.drawPath(shadowPath, shadowPaint);
      }

      // Compute polygon signed area once for O(1) 3D back-face wall culling (~50% fewer draw calls)
      double signedArea2 = 0.0;
      for (int i = 0; i < base.length; i++) {
        final p1 = base[i];
        final p2 = base[(i + 1) % base.length];
        signedArea2 += (p1.dx * p2.dy) - (p2.dx * p1.dy);
      }
      final double windingSign = signedArea2 >= 0 ? 1.0 : -1.0;

      // Fast Lambertian shaded visible walls only
      for (int i = 0; i < base.length; i++) {
        final next = (i + 1) % base.length;
        final b1 = base[i];
        final b2 = base[next];
        final r1 = roof[i];
        final r2 = roof[next];

        final dx = b2.dx - b1.dx;
        final dy = b2.dy - b1.dy;
        final edgeLen = sqrt(dx * dx + dy * dy);
        if (edgeLen < 0.8) continue;

        final nx = (dy / edgeLen) * windingSign;
        final ny = (-dx / edgeLen) * windingSign;
        // Back-face cull walls occluded behind the building body
        if ((nx * wallDelta.dx + ny * wallDelta.dy) > 0.15) continue;

        final sunDot = ((-0.65 * nx) + (-0.76 * ny)).clamp(-1.0, 1.0);
        final litFactor = ((sunDot + 1.0) * 0.5).clamp(0.0, 1.0);

        wallPaint.color =
            Color.lerp(baseDark, baseLight, litFactor)!.withValues(alpha: wallAlpha);

        final wallPath = Path()
          ..moveTo(b1.dx, b1.dy)
          ..lineTo(b2.dx, b2.dy)
          ..lineTo(r2.dx, r2.dy)
          ..lineTo(r1.dx, r1.dy)
          ..close();

        canvas.drawPath(wallPath, wallPaint);

        if (drawDetailedWindows && h >= 14.0 && edgeLen >= 10.0 && !isSmallHouse) {
          final floors = (h / (isIndustrial ? 14.0 : 10.0)).floor().clamp(1, 7);
          for (int f = 1; f <= floors; f++) {
            final t = f / (floors + 1);
            final m1 = Offset.lerp(b1, r1, t)!;
            final m2 = Offset.lerp(b2, r2, t)!;
            canvas.drawLine(m1, m2, floorLinePaint);
            if (isCorporateTower ||
                isApartments ||
                isMall ||
                isMetroStation ||
                isRrtsStation ||
                (isDarkStyle && (f + i) % 2 == 0)) {
              final w1 = Offset.lerp(m1, m2, 0.14)!;
              final w2 = Offset.lerp(m1, m2, 0.86)!;
              final wPaint = (isCorporateTower || isMetroStation || isRrtsStation)
                  ? (windowGlowPaint..strokeWidth = 2.0)
                  : (warmWindowPaint..strokeWidth = isApartments ? 1.5 : (isMall ? 2.6 : 1.9));
              canvas.drawLine(w1, w2, wPaint);
            }
          }
          if ((isCorporateTower || isMall) && edgeLen >= 18.0) {
            final cols = (edgeLen / 12.0).floor().clamp(1, 5);
            for (int c = 1; c <= cols; c++) {
              final ct = c / (cols + 1);
              canvas.drawLine(
                Offset.lerp(b1, b2, ct)!,
                Offset.lerp(r1, r2, ct)!,
                mullionPaint,
              );
            }
          }
        }

        canvas.drawPath(wallPath, wallEdgePaint);
      }

      // Roof polygon
      final roofPath = Path();
      double rMinX = double.infinity, rMaxX = -double.infinity;
      double rMinY = double.infinity, rMaxY = -double.infinity;
      double rCx = 0, rCy = 0;
      for (int i = 0; i < roof.length; i++) {
        final rp = roof[i];
        rCx += rp.dx;
        rCy += rp.dy;
        if (rp.dx < rMinX) rMinX = rp.dx;
        if (rp.dx > rMaxX) rMaxX = rp.dx;
        if (rp.dy < rMinY) rMinY = rp.dy;
        if (rp.dy > rMaxY) rMaxY = rp.dy;
        if (i == 0) {
          roofPath.moveTo(rp.dx, rp.dy);
        } else {
          roofPath.lineTo(rp.dx, rp.dy);
        }
      }
      roofPath.close();
      rCx /= roof.length;
      rCy /= roof.length;

      final roofRect = Rect.fromLTRB(rMinX, rMinY, rMaxX, rMaxY);
      roofPaint.color = roofTop.withValues(alpha: roofAlpha);
      canvas.drawPath(roofPath, roofPaint);

      final bool isPitchedRoof = roofShape == 'gabled' ||
          roofShape == 'hipped' ||
          roofShape == 'pyramidal' ||
          roofShape == 'dome' ||
          roofShape == 'onion';
      if (isArchMonument || roofShape == 'arch') {
        // India Gate Arch Portal + Top Sandstone Canopy Dome
        final archCenter = Offset(rCx, rCy);
        final archVoid = Rect.fromCenter(
          center: Offset(item.centroidX, item.centroidY).translate(0, -h * 0.25),
          width: max(7.0, roofRect.width * 0.42),
          height: max(12.0, h * 0.56),
        );
        badgeFillPaint.color = const Color(0xFF3E2723).withValues(alpha: 0.72);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            archVoid,
            topLeft: const Radius.circular(12),
            topRight: const Radius.circular(12),
          ),
          badgeFillPaint,
        );
        // Summit dome cupola
        badgeFillPaint.color = roofRim;
        canvas.drawCircle(archCenter + extrudeDelta(6.0), max(4.0, roofRect.width * 0.16), badgeFillPaint);
      } else if (isTajMausoleum || roofShape == 'taj_dome') {
        // Taj Mahal: Central bulbous lotus onion dome + golden finial + 4 white minarets
        final center = Offset(rCx, rCy);
        final rad = max(7.0, min(roofRect.width, roofRect.height) * 0.34);
        final apex = center + extrudeDelta(min(15.0, h * 0.42));
        badgeFillPaint.color = Colors.white;
        canvas.drawCircle(apex, rad, badgeFillPaint);
        detailStrokePaint
          ..color = const Color(0xFFF59E0B)
          ..strokeWidth = 1.6;
        canvas.drawCircle(apex, rad, detailStrokePaint);
        canvas.drawLine(apex.translate(0, -rad), apex.translate(0, -rad - 6.0), detailStrokePaint);
        // Four slender corner minarets
        for (int i = 0; i < min(4, roof.length); i++) {
          final mp = roof[i];
          canvas.drawLine(mp, mp + extrudeDelta(h * 0.45), detailStrokePaint..color = Colors.white..strokeWidth = 2.6);
        }
      } else if (isMosqueDome || roofShape == 'mosque_dome') {
        // Jama Masjid: Triple white onion domes + flanking tall minarets
        final rad = max(5.5, min(roofRect.width, roofRect.height) * 0.24);
        final apexMid = Offset(rCx, rCy) + extrudeDelta(8.0);
        badgeFillPaint.color = Colors.white;
        canvas.drawCircle(apexMid.translate(-rad * 1.4, 2.0), rad * 0.72, badgeFillPaint);
        canvas.drawCircle(apexMid.translate(rad * 1.4, 2.0), rad * 0.72, badgeFillPaint);
        canvas.drawCircle(apexMid, rad, badgeFillPaint);
        detailStrokePaint
          ..color = roofRim
          ..strokeWidth = 1.3;
        canvas.drawCircle(apexMid, rad, detailStrokePaint);
      } else if (isTempleHeritage || roofShape == 'temple_shikhara') {
        // Akshardham / Mandirs: Tiered stepped shikhara spire + golden kalash finial
        final center = Offset(rCx, rCy);
        final stepTop = center + extrudeDelta(min(14.0, h * 0.40));
        for (int step = 0; step < 3; step++) {
          final t = 0.28 + step * 0.24;
          final tierPath = Path();
          for (int i = 0; i < roof.length; i++) {
            final tp = Offset.lerp(roof[i], stepTop, t)!;
            if (i == 0) {
              tierPath.moveTo(tp.dx, tp.dy);
            } else {
              tierPath.lineTo(tp.dx, tp.dy);
            }
          }
          tierPath.close();
          wallPaint.color = step == 2 ? roofTop : Color.lerp(baseLight, roofTop, t)!;
          canvas.drawPath(tierPath, wallPaint);
          canvas.drawPath(tierPath, rimPaint..color = roofRim..strokeWidth = 1.0);
        }
        badgeFillPaint.color = const Color(0xFFF59E0B);
        canvas.drawCircle(stepTop, 3.8, badgeFillPaint);
      } else if ((isMetroStation || isTrainStation || isRrtsStation || roofShape == 'vaulted') &&
          roofRect.width >= 10 &&
          roofRect.height >= 8) {
        detailStrokePaint
          ..color = (isRrtsStation
                  ? const Color(0xFF0284C7)
                  : (isMetroStation ? const Color(0xFF0284C7) : const Color(0xFF059669)))
              .withValues(alpha: isDarkStyle ? 0.65 : 0.55)
          ..strokeWidth = 1.4;
        for (int a = 1; a <= 3; a++) {
          final ax = rMinX + (roofRect.width * a) / 4;
          canvas.drawArc(
            Rect.fromCenter(
              center: Offset(ax, rCy),
              width: max(5.0, roofRect.width * 0.16),
              height: max(6.0, roofRect.height * 0.72),
            ),
            pi,
            pi,
            false,
            detailStrokePaint,
          );
        }
      } else if ((isHistoricFort || roofShape == 'battlement') &&
          roofRect.width >= 12 &&
          roofRect.height >= 12) {
        // Lal Quila / Purana Qila: Citadel rampart courtyard + 4 sandstone chhatri domes
        final center = Offset(rCx, rCy);
        final courtyard = Path();
        for (int i = 0; i < roof.length; i++) {
          final cp = Offset.lerp(roof[i], center, 0.34)!;
          if (i == 0) {
            courtyard.moveTo(cp.dx, cp.dy);
          } else {
            courtyard.lineTo(cp.dx, cp.dy);
          }
        }
        courtyard.close();
        wallPaint.color = baseDark.withValues(alpha: isFullSatellite ? 0.45 : 0.72);
        detailStrokePaint
          ..color = roofRim
          ..strokeWidth = 1.2;
        canvas.drawPath(courtyard, wallPaint);
        canvas.drawPath(courtyard, detailStrokePaint);
        for (int i = 0; i < min(4, roof.length); i++) {
          badgeFillPaint.color = roofTop;
          canvas.drawCircle(roof[i], 3.2, badgeFillPaint);
        }
      } else if (isMall && roofRect.width >= 14 && roofRect.height >= 12) {
        final center = Offset(rCx, rCy);
        final skyPath = Path();
        for (int i = 0; i < roof.length; i++) {
          final sp = Offset.lerp(roof[i], center, 0.42)!;
          if (i == 0) {
            skyPath.moveTo(sp.dx, sp.dy);
          } else {
            skyPath.lineTo(sp.dx, sp.dy);
          }
        }
        skyPath.close();
        badgeFillPaint.color =
            const Color(0xFF7DD3FC).withValues(alpha: isFullSatellite ? 0.55 : 0.74);
        detailStrokePaint
          ..color = roofRim
          ..strokeWidth = 1.1;
        canvas.drawPath(skyPath, badgeFillPaint);
        canvas.drawPath(skyPath, detailStrokePaint);
      } else if ((isIndustrial || roofShape == 'sawtooth') &&
          roofRect.width >= 14 &&
          roofRect.height >= 10) {
        final bayCount = (roofRect.width / 12.0).floor().clamp(2, 5);
        detailStrokePaint
          ..color = Colors.white.withValues(alpha: isDarkStyle ? 0.22 : 0.42)
          ..strokeWidth = 1.1;
        final insetY1 = rMinY + roofRect.height * 0.12;
        final insetY2 = rMaxY - roofRect.height * 0.12;
        for (int bIdx = 1; bIdx < bayCount; bIdx++) {
          final bx = rMinX + (roofRect.width * bIdx) / bayCount;
          canvas.drawLine(Offset(bx, insetY1), Offset(bx, insetY2), detailStrokePaint);
        }
      } else if (isPitchedRoof &&
          roof.length >= 4 &&
          roofRect.width >= 10 &&
          roofRect.height >= 10) {
        final apex = Offset(rCx, rCy) + extrudeDelta(min(11.0, h * 0.36));
        if (roofShape == 'dome' || roofShape == 'onion') {
          final rad = min(roofRect.width, roofRect.height) * 0.36;
          badgeFillPaint.color = roofBottom.withValues(alpha: min(0.95, roofAlpha + 0.08));
          canvas.drawCircle(apex, rad, badgeFillPaint);
          badgeFillPaint.color = roofTop.withValues(alpha: min(0.96, roofAlpha + 0.12));
          canvas.drawCircle(apex.translate(-rad * 0.15, -rad * 0.18), rad * 0.68, badgeFillPaint);
          badgeFillPaint.color = Colors.white.withValues(alpha: 0.72);
          canvas.drawCircle(apex.translate(0, -rad * 0.35), max(1.8, rad * 0.18), badgeFillPaint);
        } else {
          for (int i = 0; i < roof.length; i++) {
            final next = (i + 1) % roof.length;
            final rp1 = roof[i];
            final rp2 = roof[next];
            final slope = Path()
              ..moveTo(rp1.dx, rp1.dy)
              ..lineTo(rp2.dx, rp2.dy)
              ..lineTo(apex.dx, apex.dy)
              ..close();
            wallPaint.color = Color.lerp(roofTop, roofBottom, (i % 2 == 0) ? 0.2 : 0.78)!
                .withValues(alpha: isFullSatellite ? 0.44 : roofAlpha);
            canvas.drawPath(slope, wallPaint);
            canvas.drawPath(slope, wallEdgePaint);
          }
        }
      }

      rimPaint
        ..color = roofRim
        ..strokeWidth = (isMetroStation ||
                isTrainStation ||
                isRrtsStation ||
                isMall ||
                isHistoricFort ||
                isTempleHeritage ||
                isArchMonument ||
                isTajMausoleum ||
                isMosqueDome)
            ? 1.5
            : (isFullSatellite ? 1.25 : 1.05);
      canvas.drawPath(roofPath, rimPaint);

      // Cached zero-layout roof badges for Stations, Schools & Landmarks
      if ((isRrtsStation ||
              isMetroStation ||
              isTrainStation ||
              isHistoricFort ||
              isTempleHeritage ||
              isSchoolCampus) &&
          camera.zoom >= 13.4) {
        final emblemCenter = Offset(rCx, rCy);
        final Color badgeColor = isRrtsStation
            ? const Color(0xFF0284C7)
            : (isMetroStation
                ? const Color(0xFF1A73E8)
                : (isTrainStation
                    ? const Color(0xFF059669)
                    : (isHistoricFort
                        ? const Color(0xFF9A3412)
                        : (isSchoolCampus
                            ? const Color(0xFF4F46E5)
                            : const Color(0xFFD97706)))));
        final String emblemChar = isRrtsStation
            ? 'RRTS'
            : (isMetroStation
                ? 'M'
                : (isTrainStation
                    ? 'R'
                    : (isHistoricFort
                        ? 'F'
                        : (isSchoolCampus ? 'S' : 'T'))));
        final radius = isRrtsStation ? 11.0 : 8.5;
        badgeFillPaint.color = badgeColor;
        canvas.drawCircle(emblemCenter, radius, badgeFillPaint);
        canvas.drawCircle(emblemCenter, radius, badgeBorderPaint);
        final tp = _cachedBadgePainter(emblemChar, isRrtsStation ? 7.0 : 9.0);
        tp.paint(
          canvas,
          emblemCenter - Offset(tp.width * 0.5, tp.height * 0.5),
        );
      }

      // Crown / Helipad on tall Corporate Towers or Rooftop on Apartments
      if (!isPitchedRoof &&
          !isRrtsStation &&
          !isMetroStation &&
          !isTrainStation &&
          !isArchMonument &&
          !isTajMausoleum &&
          !isMosqueDome &&
          !isHistoricFort &&
          !isTempleHeritage &&
          !isMonumentAttraction &&
          !isMall &&
          !isIndustrial &&
          !isSmallHouse &&
          camera.zoom >= 15.2 &&
          h >= 24.0 &&
          roofRect.width >= 18 &&
          roofRect.height >= 18) {
        final roofCenter = Offset(rCx, rCy);
        final innerPath = Path();
        for (int i = 0; i < roof.length; i++) {
          final ip = Offset.lerp(roof[i], roofCenter, 0.24)!;
          if (i == 0) {
            innerPath.moveTo(ip.dx, ip.dy);
          } else {
            innerPath.lineTo(ip.dx, ip.dy);
          }
        }
        innerPath.close();
        detailStrokePaint
          ..color = isCorporateTower
              ? AppTheme.cyberBlue.withValues(alpha: 0.65)
              : roofBottom.withValues(alpha: isFullSatellite ? 0.36 : 0.55)
          ..strokeWidth = 0.95;
        canvas.drawPath(innerPath, detailStrokePaint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _Buildings3DPainter oldDelegate) =>
      oldDelegate.camera.center != camera.center ||
      oldDelegate.camera.zoom != camera.zoom ||
      oldDelegate.camera.rotation != camera.rotation ||
      oldDelegate.camera.nonRotatedSize != camera.nonRotatedSize ||
      oldDelegate.buildings != buildings ||
      oldDelegate.is3DMode != is3DMode ||
      oldDelegate.isDarkStyle != isDarkStyle ||
      oldDelegate.isFullSatellite != isFullSatellite ||
      oldDelegate.hasSatelliteRelief != hasSatelliteRelief;
}

/// Projects Sculta-generated watertight 3D landmark, heritage, transit & campus models
/// directly over their real OSM/Satellite footprints on the live map.
class _Sculta3DProjectionLayer extends StatelessWidget {
  final MapCamera camera;
  final List<Building3DFootprint> buildings;
  final bool isFullSatellite;
  final bool isDarkStyle;

  const _Sculta3DProjectionLayer({
    required this.camera,
    required this.buildings,
    required this.isFullSatellite,
    required this.isDarkStyle,
  });

  static final RegExp _reIndiaGate = RegExp(r'\bindia\s*gate\b');
  static final RegExp _reTajMahal = RegExp(r'\btaj\s*mahal\b');
  static final RegExp _reIconicFort = RegExp(
    r'\b(red\s*fort|lal\s*qila|lal\s*quila|purana\s*qila|purana\s*quila|agra\s*fort|amber\s*fort|mehrangarh|golconda\s*fort|jaisalmer\s*fort|chittorgarh\s*fort)\b',
  );
  static final RegExp _reIconicMinar = RegExp(
    r'\b(qutub\s*minar|qutb\s*minar|kutub\s*minar|charminar|chand\s*minar)\b',
  );
  static final RegExp _reIconicTemple = RegExp(
    r'\b(akshardham|akshar\s*dham|swaminarayan\s*akshardham|lotus\s*temple|birla\s*mandir|chhatarpur\s*temple|iskcon|kashi\s*vishwanath|somnath|kedarnath|badrinath|tirupati|meenakshi|jagannath|golden\s*temple)\b',
  );
  static final RegExp _reIconicMosque = RegExp(
    r'\b(jama\s*masjid|fatehpuri\s*masjid|moti\s*masjid|haji\s*ali|mecca\s*masjid)\b',
  );

  /// Strict real-world matching so stock hero sprites NEVER spam random
  /// neighborhood mandirs, cell towers, or banquet halls.
  static String? assetForBuilding(Building3DFootprint b, double zoom) {
    final nameLower = (b.name ?? '').toLowerCase().trim();
    if (nameLower.isEmpty) return null;

    // 1. Exact verified iconic monuments (visible from city zoom >= 13.4)
    if (_reIndiaGate.hasMatch(nameLower)) {
      return 'assets/3d/models/india_gate.png';
    }
    if (_reTajMahal.hasMatch(nameLower)) {
      return 'assets/3d/models/taj_mahal.png';
    }
    if (_reIconicFort.hasMatch(nameLower)) {
      return 'assets/3d/models/red_fort.png';
    }
    if (_reIconicMinar.hasMatch(nameLower)) {
      return 'assets/3d/models/qutub_minar.png';
    }
    if (_reIconicTemple.hasMatch(nameLower)) {
      return 'assets/3d/models/temple_heritage.png';
    }
    if (_reIconicMosque.hasMatch(nameLower)) {
      return 'assets/3d/models/mosque_dome.png';
    }

    // 2. Named transit stations only at street/district zoom (>= 14.8)
    final kindLower = (b.kind ?? '').toLowerCase();
    if (zoom >= 14.8) {
      if (kindLower == 'rrts_station') return 'assets/3d/models/rrts_station.png';
      if (kindLower == 'metro_station') return 'assets/3d/models/metro_station.png';
      if (kindLower == 'train_station') return 'assets/3d/models/train_station.png';
    }

    // 3. Close-up Satellite/3D accents only (>= 16.0)
    if (zoom >= 16.0) {
      if (kindLower == 'mall') return 'assets/3d/models/mall.png';
      if (kindLower == 'school_campus') return 'assets/3d/models/school_campus.png';
      if (kindLower == 'corporate_tower' && b.heightMeters >= 32.0) {
        return 'assets/3d/models/corporate_tower.png';
      }
    }
    return null;
  }

  static int _priorityForKind(String kindLower) {
    switch (kindLower) {
      case 'taj_mausoleum':
      case 'arch_monument':
      case 'historic_fort':
      case 'tower_minaret':
        return 0;
      case 'temple_heritage':
      case 'mosque_dome':
      case 'rrts_station':
        return 1;
      case 'metro_station':
      case 'train_station':
      case 'mall':
        return 2;
      case 'school_campus':
        return 3;
      default:
        return 4;
    }
  }

  static double _baseWidthForKind(String kindLower) {
    switch (kindLower) {
      case 'tower_minaret':
        return 46.0;
      case 'arch_monument':
        return 58.0;
      case 'taj_mausoleum':
      case 'historic_fort':
      case 'mosque_dome':
      case 'temple_heritage':
        return 76.0;
      case 'rrts_station':
      case 'train_station':
      case 'metro_station':
      case 'mall':
        return 66.0;
      case 'school_campus':
        return 60.0;
      default:
        return 50.0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final vb = camera.visibleBounds;
    final zoomScale = pow(2.0, (camera.zoom - 15.0).clamp(-1.3, 1.35)).toDouble();
    final List<({
      Offset screen,
      String asset,
      String kind,
      String? label,
      int priority,
      double widthPx,
    })> candidates = [];

    for (final b in buildings) {
      if (b.polygon.isEmpty) continue;
      final kind = (b.kind ?? '').toLowerCase();
      final asset = assetForBuilding(b, camera.zoom);
      if (asset == null) continue;

      double sumLat = 0;
      double sumLon = 0;
      for (final p in b.polygon) {
        sumLat += p.latitude;
        sumLon += p.longitude;
      }
      final cLat = sumLat / b.polygon.length;
      final cLon = sumLon / b.polygon.length;
      if (cLat < vb.south - 0.004 ||
          cLat > vb.north + 0.004 ||
          cLon < vb.west - 0.004 ||
          cLon > vb.east + 0.004) {
        continue;
      }

      final pt = camera.latLngToScreenPoint(LatLng(cLat, cLon));
      if (!pt.x.isFinite || !pt.y.isFinite) continue;

      candidates.add((
        screen: Offset(pt.x, pt.y),
        asset: asset,
        kind: kind,
        label: b.name,
        priority: _priorityForKind(kind),
        widthPx: (_baseWidthForKind(kind) * zoomScale).clamp(32.0, 128.0),
      ));
    }

    if (candidates.isEmpty) return const SizedBox.shrink();

    candidates.sort((a, b) {
      final p = a.priority.compareTo(b.priority);
      if (p != 0) return p;
      return a.screen.dy.compareTo(b.screen.dy);
    });

    // De-duplicate overlapping sprites so dense intersections stay crisp
    final List<({
      Offset screen,
      String asset,
      String kind,
      String? label,
      int priority,
      double widthPx,
    })> kept = [];
    final int maxSprites = kIsWeb ? 10 : 16;
    for (final c in candidates) {
      if (kept.length >= maxSprites) break;
      final tooClose = kept.any(
        (k) => (k.screen - c.screen).distance < (c.widthPx * 0.56),
      );
      if (!tooClose) kept.add(c);
    }

    // Painter's depth order (back/north first, front/south on top)
    kept.sort((a, b) => a.screen.dy.compareTo(b.screen.dy));

    return IgnorePointer(
      child: ClipRect(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
          for (final item in kept)
            Positioned(
              left: item.screen.dx - item.widthPx * 0.5,
              top: item.screen.dy - item.widthPx * 0.80,
              width: item.widthPx,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (camera.zoom >= 15.0 &&
                      item.label != null &&
                      item.label!.trim().isNotEmpty &&
                      item.priority <= 2)
                    Container(
                      margin: const EdgeInsets.only(bottom: 2),
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: isDarkStyle
                            ? Colors.black.withValues(alpha: 0.72)
                            : Colors.white.withValues(alpha: 0.90),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isFullSatellite
                              ? Colors.white.withValues(alpha: 0.35)
                              : AppTheme.logoAzure.withValues(alpha: 0.35),
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        item.label!.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w800,
                          color: isDarkStyle ? Colors.white : AppTheme.lightInkPrimary,
                          height: 1.05,
                        ),
                      ),
                    ),
                  Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      // Zero-blur elliptical contact shadow anchoring model on satellite imagery
                      ClipOval(
                        child: Container(
                          width: item.widthPx * 0.78,
                          height: item.widthPx * 0.22,
                          margin: EdgeInsets.only(bottom: item.widthPx * 0.03),
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              radius: 1.65,
                              colors: [
                                Colors.black.withValues(
                                  alpha: isFullSatellite ? 0.50 : 0.26,
                                ),
                                Colors.black.withValues(alpha: 0.0),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Image.asset(
                        item.asset,
                        width: item.widthPx,
                        cacheWidth: 192,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DockIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool isActive;
  final bool compact;

  const _DockIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.isActive = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final dim = compact ? 36.0 : 40.0;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: dim,
            height: dim,
            child: Icon(
              icon,
              color: isActive
                  ? AppTheme.crispAccent(context, AppTheme.logoAzure)
                  : AppTheme.inkPrimary(context),
              size: compact ? 18 : 20,
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveSpeedometerBadge extends StatelessWidget {
  final int speedKmH;
  final bool isLiveGps;
  final int? speedLimitKmH;
  final int? nextSpeedLimitKmH;
  final bool autoSyncActive;
  final bool compact;

  const _LiveSpeedometerBadge({
    required this.speedKmH,
    required this.isLiveGps,
    this.speedLimitKmH,
    this.nextSpeedLimitKmH,
    this.autoSyncActive = true,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final bool overLimit = speedLimitKmH != null && speedKmH > speedLimitKmH!;
    final Color rawAccent = overLimit
        ? AppTheme.signalRed
        : (isLiveGps ? AppTheme.neonGreen : AppTheme.logoAzure);
    final Color accentColor = AppTheme.crispAccent(context, rawAccent);

    return IgnorePointer(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 13,
              vertical: compact ? 7 : 9,
            ),
            decoration: AppTheme.glassCardDecoration(
              context: context,
              glowColor: accentColor,
              showGlow: overLimit || speedKmH > 0,
              borderRadius: 14,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "$speedKmH",
                  style: TextStyle(
                    color: overLimit
                        ? AppTheme.signalRed
                        : AppTheme.inkPrimary(context),
                    fontSize: compact ? 22 : 26,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: autoSyncActive
                            ? accentColor
                            : AppTheme.inkMuted(context),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      "KM/H",
                      style: TextStyle(
                        color: accentColor,
                        fontSize: compact ? 8.5 : 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (speedLimitKmH != null) ...[
            const SizedBox(width: 6),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (nextSpeedLimitKmH != null && nextSpeedLimitKmH != speedLimitKmH)
                  Container(
                    margin: const EdgeInsets.only(bottom: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: AppTheme.neonAmber.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      "Next $nextSpeedLimitKmH",
                      style: const TextStyle(
                        color: Colors.black,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                Container(
                  width: compact ? 36 : 42,
                  height: compact ? 36 : 42,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppTheme.signalRed,
                      width: compact ? 3.5 : 4.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      "$speedLimitKmH",
                      style: TextStyle(
                        color: Colors.black,
                        fontSize: compact ? 12 : 14,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TrafficSignalMapBadge extends StatelessWidget {
  final TrafficSignalNode signal;
  final Color statusColor;
  final bool isNext;

  const _TrafficSignalMapBadge({
    required this.signal,
    required this.statusColor,
    required this.isNext,
  });

  Widget _bulb(SignalLightState target, Color bulbColor) {
    final active = signal.currentState == target;
    return Container(
      width: isNext ? 6.5 : 5.5,
      height: isNext ? 6.5 : 5.5,
      decoration: BoxDecoration(
        color: active ? bulbColor : bulbColor.withValues(alpha: 0.22),
        shape: BoxShape.circle,
        border: active
            ? Border.all(color: Colors.white.withValues(alpha: 0.65), width: 0.6)
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.bottomCenter,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: isNext ? 7 : 5.5,
              vertical: isNext ? 4.5 : 3.5,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFF0A101D).withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: statusColor.withValues(alpha: isNext ? 0.95 : 0.80),
                width: isNext ? 1.8 : 1.3,
              ),
              // Keep GPU Gaussian blur solely on the single active next signal to prevent
              // Intel UHD D3D11 (igd10um64xe.DLL) blur-shader TDR/pagefault spikes.
              boxShadow: isNext
                  ? [
                      BoxShadow(
                        color: statusColor.withValues(alpha: 0.45),
                        blurRadius: 8,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 3-bulb mini signal head
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _bulb(SignalLightState.red, AppTheme.signalRed),
                      const SizedBox(height: 1.5),
                      _bulb(SignalLightState.yellow, AppTheme.neonAmber),
                      const SizedBox(height: 1.5),
                      _bulb(SignalLightState.green, AppTheme.neonGreen),
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  "${signal.remainingSeconds}s",
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w900,
                    fontSize: isNext ? 13 : 11,
                    height: 1.0,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                // Permitted movement direction arrows (Left / Straight / Right)
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: signal.laneSignals.isNotEmpty
                        ? signal.laneSignals.map((lane) {
                            IconData icon = Icons.arrow_upward_rounded;
                            if (lane.laneName.contains('Left')) {
                              icon = Icons.turn_left_rounded;
                            } else if (lane.laneName.contains('Right')) {
                              icon = Icons.turn_right_rounded;
                            }
                            final Color arrowColor;
                            if (lane.state == SignalLightState.green) {
                              arrowColor = AppTheme.neonGreen;
                            } else if (lane.state == SignalLightState.yellow) {
                              arrowColor = AppTheme.neonAmber;
                            } else {
                              arrowColor = Colors.white24;
                            }
                            return Icon(
                              icon,
                              size: isNext ? 11.5 : 10,
                              color: arrowColor,
                            );
                          }).toList()
                        : [
                            Icon(
                              signal.currentState == SignalLightState.red
                                  ? Icons.pan_tool_alt_rounded
                                  : Icons.arrow_upward_rounded,
                              size: isNext ? 11 : 9.5,
                              color: statusColor,
                            ),
                          ],
                  ),
                ),
              ],
            ),
          ),
          CustomPaint(
            size: const Size(10, 6),
            painter: _PinTipPainter(color: statusColor),
          ),
        ],
      ),
    );
  }
}
