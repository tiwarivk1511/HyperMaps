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
import '../../models/transit_and_ride.dart';
import '../../providers/navigation_provider.dart';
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
      return 'https://mt{s}.google.com/vt/lyrs=s&x={x}&y={y}&z={z}';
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
      if (bounds != null && allSigs.length > 60) {
        final padLat = max(0.008, (bounds.neLat - bounds.swLat).abs() * 0.25);
        final padLng = max(0.008, (bounds.neLng - bounds.swLng).abs() * 0.25);
        final sLat = bounds.swLat - padLat;
        final nLat = bounds.neLat + padLat;
        final wLng = bounds.swLng - padLng;
        final eLng = bounds.neLng + padLng;
        inView = allSigs.where((sig) {
          if (navProvider.isRouteSignal(sig.id)) return true;
          final lat = sig.location.latitude;
          final lng = sig.location.longitude;
          return lat >= sLat && lat <= nLat && lng >= wLng && lng <= eLng;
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

    final mapWidget = RepaintBoundary(
      child: FlutterMap(
        mapController: _mapController,
        options: MapOptions(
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
            evictErrorTileStrategy: EvictErrorTileStrategy.dispose,
            errorTileCallback: (_, _, _) {},
            tileBuilder: activeMatrix != null
                ? (context, tileWidget, tile) => ColorFiltered(
                      colorFilter: ColorFilter.matrix(activeMatrix),
                      child: tileWidget,
                    )
                : null,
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

                // Metro & Rail Transit Network Lines across the city in Transit Mode
                if (navProvider.showTransitOverlay && navProvider.viewportTransitLines.isNotEmpty)
                  for (final tLine in navProvider.viewportTransitLines) ...[
                    Polyline(
                      points: tLine.polyline,
                      color: Colors.black.withValues(alpha: 0.65),
                      strokeWidth: is3D ? 8.0 : 6.2,
                    ),
                    Polyline(
                      points: tLine.polyline,
                      color: tLine.color.withValues(alpha: 0.90),
                      strokeWidth: is3D ? 4.8 : 3.8,
                      borderColor: Colors.black87,
                      borderStrokeWidth: 1.0,
                    ),
                    Polyline(
                      points: tLine.polyline,
                      color: Colors.white.withValues(alpha: 0.40),
                      strokeWidth: 1.1,
                      pattern: StrokePattern.dashed(segments: const [8, 8]),
                    ),
                  ],

                // Metro & Train Transit Legs when Transit mode is active
                if (selectedTransit != null)
                  for (final leg in selectedTransit.legs)
                    if (leg.polyline.length >= 2)
                      Polyline(
                        points: leg.polyline,
                        color: leg.lineColor,
                        strokeWidth: leg.type == TransitLineType.walk ? 4.5 : 7.5,
                        borderColor: Colors.black87,
                        borderStrokeWidth: 1.5,
                        pattern: leg.type == TransitLineType.walk
                            ? StrokePattern.dotted(spacingFactor: 1.8)
                            : const StrokePattern.solid(),
                      ),

                if (route != null && selectedTransit == null) ...[
                  ...navProvider.availableRoutes
                      .where((r) => r.id != route.id)
                      .map(
                        (alt) => Polyline(
                          points: alt.allPoints,
                          color: const Color(0xFF64748B).withValues(alpha: 0.65),
                          strokeWidth: 5.5,
                          borderColor: Colors.black54,
                          borderStrokeWidth: 1.8,
                        ),
                      ),

                  Polyline(
                    points: navProvider.routePoints,
                    color: Colors.black.withValues(alpha: 0.55),
                    strokeWidth: isDriveMode ? 20.0 : 14.0,
                  ),

                  Polyline(
                    points: navProvider.routePoints,
                    color: AppTheme.primaryBlue.withValues(alpha: 0.32),
                    strokeWidth: isDriveMode ? 15.0 : 11.0,
                  ),

                  if (navProvider.showTrafficOverlay)
                    ...route.segments.map((segment) {
                      return Polyline(
                        points: segment.points,
                        color: segment.congestion.color,
                        strokeWidth: isDriveMode ? 9.5 : 7.0,
                        borderColor: Colors.black.withValues(alpha: 0.7),
                        borderStrokeWidth: 1.4,
                      );
                    })
                  else
                    Polyline(
                      points: navProvider.routePoints,
                      color: AppTheme.primaryBlue,
                      strokeWidth: isDriveMode ? 9.5 : 7.0,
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
                      ),
                    ),
                  ),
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

              if (route != null && selectedTransit == null)
                ...navProvider.availableRoutes
                    .where((r) => r.id != route.id && r.allPoints.length > 2)
                    .map((alt) {
                  final mid = alt.allPoints[alt.allPoints.length ~/ 2];
                  return Marker(
                    point: mid,
                    width: 132,
                    height: 34,
                    child: GestureDetector(
                      onTap: () => navProvider.selectRoute(alt),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white24, width: 1.0),
                          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8)],
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            "${alt.routeBadge} · ${alt.totalDurationMins}m (${alt.totalDistanceKm}km)",
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),

              // Transit Station Transfer Dots when Transit Route is selected
              if (selectedTransit != null)
                for (final leg in selectedTransit.legs)
                  if (leg.type != TransitLineType.walk && leg.polyline.isNotEmpty) ...[
                    Marker(
                      point: leg.polyline.first,
                      width: 120,
                      height: 36,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: leg.lineColor,
                              borderRadius: BorderRadius.circular(6),
                              boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4)],
                            ),
                            child: Text(
                              "${leg.lineCode} · ${leg.fromStation}",
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

              // Destination Flag Marker
              if (route != null && navProvider.routePoints.isNotEmpty)
                Marker(
                  point: navProvider.routePoints.last,
                  width: 44,
                  height: 44,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.signalRed,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2.2),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.signalRed.withValues(alpha: 0.55),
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

              // Transit Network Stations when Transit Mode is active
              if (navProvider.showTransitOverlay && navProvider.viewportTransitStations.isNotEmpty)
                ...navProvider.viewportTransitStations
                    .where((st) => !visiblePois.any((p) => p.id == st.id))
                    .take(80)
                    .map((station) {
                  final showTitle = navProvider.currentZoom >= 13.6;
                  return Marker(
                    point: station.location,
                    width: showTitle ? 132 : 30,
                    height: showTitle ? 48 : 30,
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
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0A101D).withValues(alpha: 0.92),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(color: station.color.withValues(alpha: 0.75)),
                                  ),
                                  child: Text(
                                    station.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color: station.color,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 1.8),
                                boxShadow: [
                                  BoxShadow(
                                    color: station.color.withValues(alpha: 0.55),
                                    blurRadius: 6,
                                  ),
                                ],
                              ),
                              child: Icon(station.icon, color: Colors.white, size: 12),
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
                    width: showLabel ? 148 : 42,
                    height: showLabel ? 64 : 46,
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
                  width: 170,
                  height: 78,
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
                                : const Color(0xFF1E293B))
                            .withValues(alpha: 0.42),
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
                  if (navProvider.showTransitOverlay &&
                      !navProvider.hasActiveRoute &&
                      (navProvider.viewportTransitLines.isNotEmpty ||
                          navProvider.viewportTransitStations.isNotEmpty)) ...[
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: navProvider.openTransitPlanner,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: AppTheme.glassCardDecoration(
                          glowColor: AppTheme.cyberBlue,
                          showGlow: true,
                          borderRadius: 10,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.directions_subway_rounded,
                              color: AppTheme.cyberBlue,
                              size: 13.5,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Transit Mode · ${navProvider.viewportTransitLines.length} Lines · ${navProvider.viewportTransitStations.length} Stations · Plan Route',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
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
                borderRadius: 14,
                opacity: 0.90,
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
                  _dockDivider(),
                  _DockIconButton(
                    icon: is3D ? Icons.view_in_ar_rounded : Icons.map_rounded,
                    tooltip: is3D ? "3D Buildings (On)" : "2D Flat Map",
                    isActive: is3D,
                    compact: isCompact,
                    onTap: navProvider.toggle3DView,
                  ),
                  _dockDivider(),
                  _DockIconButton(
                    icon: Icons.layers_rounded,
                    tooltip: navProvider.tr("Map Layers"),
                    isActive: navProvider.showMapLayersSheet,
                    compact: isCompact,
                    onTap: navProvider.toggleMapLayersSheet,
                  ),
                  _dockDivider(),
                  _DockIconButton(
                    icon: Icons.my_location_rounded,
                    tooltip: "Live GPS / Recenter",
                    isActive: navProvider.hasLiveGpsFix || navProvider.isLiveGpsTracking,
                    compact: isCompact,
                    onTap: () => navProvider.recenterOnLiveGps(zoom: 16.0),
                  ),
                  _dockDivider(),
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
                  _dockDivider(),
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

  Widget _dockDivider() {
    return Container(
      width: 24,
      height: 1,
      color: Colors.white.withValues(alpha: 0.08),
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
      decoration: AppTheme.glassCardDecoration(borderRadius: 12, opacity: 0.92),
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
          _divider(),
          _QuickToggleButton(
            icon: Icons.lightbulb_circle_rounded,
            label: navProvider.activeSignals.isNotEmpty
                ? '${navProvider.tr('Signals')} (${navProvider.activeSignals.length})'
                : navProvider.tr('Signals'),
            active: navProvider.showSignalsOverlay,
            color: AppTheme.neonAmber,
            onTap: navProvider.toggleSignalsOverlay,
          ),
          _divider(),
          _QuickToggleButton(
            icon: Icons.directions_subway_rounded,
            label: navProvider.tr('Metro & Trains'),
            active: transitActive,
            color: AppTheme.cyberBlue,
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
          _divider(),
          _QuickToggleButton(
            icon: Icons.attractions_rounded,
            label: navProvider.tr('Attractions'),
            active: attractionsActive,
            color: const Color(0xFFA78BFA),
            onTap: () => navProvider.selectPoiCategory(
              attractionsActive ? null : PoiCategory.attraction,
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider() {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: Colors.white12,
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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? color.withValues(alpha: 0.65) : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: active ? color : Colors.white60),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.white : Colors.white70,
                fontSize: 11,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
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

  const _Buildings3DPainter({
    required this.camera,
    required this.buildings,
    required this.is3DMode,
    required this.isDarkStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final zoomScale = pow(2.0, (camera.zoom - 15.0).clamp(-2.0, 3.0)).toDouble();
    final extrudeFactor = is3DMode ? 1.25 : 0.0;

    final List<({
      List<Offset> base,
      double heightPx,
      double centroidY,
      double rawHeight,
      String kind,
      double centroidX,
    })> projected = [];

    for (final b in buildings) {
      if (b.polygon.length < 3) continue;
      final basePts = <Offset>[];
      double sumX = 0;
      double sumY = 0;
      bool anyInViewport = false;
      for (final ll in b.polygon) {
        final pt = camera.latLngToScreenPoint(ll);
        final off = Offset(pt.x, pt.y);
        basePts.add(off);
        sumX += off.dx;
        sumY += off.dy;
        if (off.dx >= -110 &&
            off.dx <= size.width + 110 &&
            off.dy >= -110 &&
            off.dy <= size.height + 110) {
          anyInViewport = true;
        }
      }
      if (!anyInViewport) continue;

      final hPx = is3DMode
          ? (b.heightMeters * 1.22 * zoomScale * extrudeFactor).clamp(7.0, 170.0)
          : 0.0;
      projected.add((
        base: basePts,
        heightPx: hPx,
        centroidY: sumY / basePts.length,
        rawHeight: b.heightMeters,
        kind: (b.kind ?? '').toLowerCase(),
        centroidX: sumX / basePts.length,
      ));
    }

    projected.sort((a, b) {
      final dy = a.centroidY.compareTo(b.centroidY);
      if (dy != 0) return dy;
      return a.heightPx.compareTo(b.heightPx);
    });

    final aoShadowPaint = Paint()..color = Colors.black.withValues(alpha: 0.22);
    final castShadowPaint = Paint()..color = Colors.black.withValues(alpha: 0.34);
    final floorLinePaint = Paint()
      ..color = isDarkStyle
          ? AppTheme.cyberBlue.withValues(alpha: 0.16)
          : Colors.white.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;
    final windowGlowPaint = Paint()
      ..color = isDarkStyle
          ? const Color(0xFF93C5FD).withValues(alpha: 0.24)
          : Colors.white.withValues(alpha: 0.26);
    final warmWindowPaint = Paint()
      ..color = const Color(0xFFFDE68A).withValues(alpha: 0.22);

    for (final item in projected) {
      final base = item.base;
      final h = item.heightPx;
      final k = item.kind;

      final bool isGlassTower = k.contains('commercial') ||
          k.contains('office') ||
          k.contains('retail') ||
          k.contains('hotel') ||
          k.contains('mall') ||
          item.rawHeight >= 26.0;
      final bool isCivicTransit = k.contains('station') ||
          k.contains('train') ||
          k.contains('subway') ||
          k.contains('hospital') ||
          k.contains('public') ||
          k.contains('civic') ||
          k.contains('university') ||
          k.contains('school');

      final Color baseLight;
      final Color baseDark;
      final Color roofTop;
      final Color roofBottom;
      final Color roofRim;

      if (isGlassTower) {
        baseLight = isDarkStyle ? const Color(0xFF234272) : const Color(0xFF7CA4C4);
        baseDark = isDarkStyle ? const Color(0xFF10203D) : const Color(0xFF476987);
        roofTop = isDarkStyle ? const Color(0xFF345E99) : const Color(0xFFD5E6F5);
        roofBottom = isDarkStyle ? const Color(0xFF213F6B) : const Color(0xFFB5CEE3);
        roofRim = isDarkStyle
            ? AppTheme.cyberBlue.withValues(alpha: 0.62)
            : Colors.white.withValues(alpha: 0.88);
      } else if (isCivicTransit) {
        baseLight = isDarkStyle ? const Color(0xFF1B4A58) : const Color(0xFF7EA9AD);
        baseDark = isDarkStyle ? const Color(0xFF0E2934) : const Color(0xFF4A737A);
        roofTop = isDarkStyle ? const Color(0xFF2A697B) : const Color(0xFFD3E8EA);
        roofBottom = isDarkStyle ? const Color(0xFF184452) : const Color(0xFFB5D3D6);
        roofRim = isDarkStyle
            ? AppTheme.neonGreen.withValues(alpha: 0.52)
            : Colors.white.withValues(alpha: 0.85);
      } else {
        baseLight = isDarkStyle ? const Color(0xFF21314F) : const Color(0xFFA7B3BE);
        baseDark = isDarkStyle ? const Color(0xFF111B30) : const Color(0xFF6B7B8B);
        roofTop = isDarkStyle ? const Color(0xFF2C4166) : const Color(0xFFE0E6EC);
        roofBottom = isDarkStyle ? const Color(0xFF1E2F4C) : const Color(0xFFC6D0DA);
        roofRim = isDarkStyle
            ? AppTheme.cyberBlue.withValues(alpha: 0.36)
            : Colors.white.withValues(alpha: 0.78);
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
        canvas.drawPath(footprint, Paint()..color = roofTop.withValues(alpha: 0.86));
        canvas.drawPath(
          footprint,
          Paint()
            ..color = roofRim
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
        continue;
      }

      final extrudeDx = -h * 0.32;
      final extrudeDy = -h * 0.94;
      final roof = base.map((p) => Offset(p.dx + extrudeDx, p.dy + extrudeDy)).toList();

      // Dual-stage ambient occlusion + directional sun shadow (SE)
      final aoPath = Path();
      final shadowPath = Path();
      for (int i = 0; i < base.length; i++) {
        final aop = Offset(base[i].dx + h * 0.14, base[i].dy + h * 0.09);
        final sp = Offset(base[i].dx + h * 0.38, base[i].dy + h * 0.22);
        if (i == 0) {
          aoPath.moveTo(aop.dx, aop.dy);
          shadowPath.moveTo(sp.dx, sp.dy);
        } else {
          aoPath.lineTo(aop.dx, aop.dy);
          shadowPath.lineTo(sp.dx, sp.dy);
        }
      }
      aoPath.close();
      shadowPath.close();
      canvas.drawPath(shadowPath, castShadowPaint);
      canvas.drawPath(aoPath, aoShadowPaint);

      final wallEdgePaint = Paint()
        ..color = isDarkStyle
            ? Colors.black.withValues(alpha: 0.35)
            : Colors.black.withValues(alpha: 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7;

      // Render walls with smooth Lambertian sun shading + vertical ambient gradient + windows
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

        final nx = dy / edgeLen;
        final ny = -dx / edgeLen;
        final sunDot = ((-0.65 * nx) + (-0.76 * ny)).clamp(-1.0, 1.0);
        final litFactor = ((sunDot + 1.0) * 0.5).clamp(0.0, 1.0);

        final wallTopColor = Color.lerp(baseDark, baseLight, litFactor)!.withValues(alpha: 0.94);
        final wallBaseColor =
            Color.lerp(wallTopColor, Colors.black, isDarkStyle ? 0.38 : 0.22)!
                .withValues(alpha: 0.96);

        final wallPath = Path()
          ..moveTo(b1.dx, b1.dy)
          ..lineTo(b2.dx, b2.dy)
          ..lineTo(r2.dx, r2.dy)
          ..lineTo(r1.dx, r1.dy)
          ..close();

        final bounds = wallPath.getBounds();
        final wallShader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [wallTopColor, wallBaseColor],
        ).createShader(bounds);

        canvas.drawPath(wallPath, Paint()..shader = wallShader);

        // Architectural floor slabs & glass window bands when zoomed in
        if (camera.zoom >= 14.8 && h >= 14.0 && edgeLen >= 10.0) {
          canvas.save();
          canvas.clipPath(wallPath);
          final floors = (h / 10.5).floor().clamp(1, 7);
          for (int f = 1; f <= floors; f++) {
            final t = f / (floors + 1);
            final m1 = Offset.lerp(b1, r1, t)!;
            final m2 = Offset.lerp(b2, r2, t)!;
            canvas.drawLine(m1, m2, floorLinePaint);
            if (isGlassTower || (isDarkStyle && (f + i) % 2 == 0)) {
              final w1 = Offset.lerp(m1, m2, 0.16)!;
              final w2 = Offset.lerp(m1, m2, 0.84)!;
              canvas.drawLine(
                w1,
                w2,
                Paint()
                  ..color = (isGlassTower ? windowGlowPaint : warmWindowPaint).color
                  ..strokeWidth = 2.0,
              );
            }
          }
          canvas.restore();
        }

        canvas.drawPath(wallPath, wallEdgePaint);
      }

      // Roof polygon with sunlit gradient + parapet trim + rooftop penthouse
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
      final roofShader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [roofTop.withValues(alpha: 0.94), roofBottom.withValues(alpha: 0.92)],
      ).createShader(roofRect);
      canvas.drawPath(roofPath, Paint()..shader = roofShader);
      canvas.drawPath(
        roofPath,
        Paint()
          ..color = roofRim
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1,
      );

      // Rooftop parapet & mechanical penthouse on taller structures
      if (camera.zoom >= 15.0 && h >= 24.0 && roofRect.width >= 16 && roofRect.height >= 16) {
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
        canvas.drawPath(
          innerPath,
          Paint()
            ..color = roofBottom.withValues(alpha: 0.55)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.85,
        );
        if (h >= 34.0) {
          final ph = Rect.fromCenter(
            center: roofCenter.translate(-1.5, -2.5),
            width: (roofRect.width * 0.24).clamp(4.0, 14.0),
            height: (roofRect.height * 0.24).clamp(4.0, 14.0),
          );
          canvas.drawRect(ph, Paint()..color = baseLight.withValues(alpha: 0.90));
          canvas.drawRect(
            ph,
            Paint()
              ..color = roofRim.withValues(alpha: 0.65)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.7,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Buildings3DPainter oldDelegate) =>
      oldDelegate.camera != camera ||
      oldDelegate.buildings != buildings ||
      oldDelegate.is3DMode != is3DMode ||
      oldDelegate.isDarkStyle != isDarkStyle;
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
              color: isActive ? AppTheme.cyberBlue : Colors.white.withValues(alpha: 0.88),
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
    final Color accentColor = overLimit
        ? AppTheme.signalRed
        : (isLiveGps ? AppTheme.neonGreen : AppTheme.cyberBlue);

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
                    color: overLimit ? AppTheme.signalRed : Colors.white,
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
                        color: autoSyncActive ? accentColor : Colors.white38,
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
        boxShadow: active
            ? [
                BoxShadow(
                  color: bulbColor.withValues(alpha: 0.85),
                  blurRadius: 5,
                  spreadRadius: 0.5,
                ),
              ]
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
                color: statusColor.withValues(alpha: isNext ? 0.95 : 0.78),
                width: isNext ? 1.8 : 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: isNext ? statusColor.withValues(alpha: 0.45) : Colors.black54,
                  blurRadius: isNext ? 10 : 6,
                ),
              ],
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
