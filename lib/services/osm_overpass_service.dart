import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/building_3d.dart';
import '../models/navigation_route.dart';
import '../models/poi_marker.dart';
import '../models/road_incident.dart';
import '../models/speed_camera.dart';
import '../models/speed_limit_zone.dart';
import '../models/toll_plaza.dart';
import '../models/traffic_road_flow.dart';
import '../models/traffic_signal.dart';
import '../models/transit_and_ride.dart';
import 'place_enrichment_service.dart';
import 'simulation_service.dart';
import 'spatial_poi_pipeline_service.dart';
import 'transit_and_ride_service.dart';

class OsmRouteEnrichmentResult {
  final List<TrafficSignalNode> routeSignals;
  final List<TrafficSignalNode> ambientSignals;
  final List<SpeedCamera> cameras;
  final List<SpeedLimitZone> speedLimitZones;
  final List<RoadIncident> diversions;
  final List<TollPlaza> tollPlazas;
  final List<PoiMarker> pois;
  final DateTime fetchedAt;

  OsmRouteEnrichmentResult({
    required this.routeSignals,
    required this.ambientSignals,
    required this.cameras,
    this.speedLimitZones = const [],
    this.diversions = const [],
    this.tollPlazas = const [],
    required this.pois,
    DateTime? fetchedAt,
  }) : fetchedAt = fetchedAt ?? DateTime.now();
}

class OsmViewportSafetySnapshot {
  final List<SpeedCamera> cameras;
  final List<SpeedLimitZone> speedLimits;
  final List<RoadIncident> diversions;
  final List<List<LatLng>> safetyRoadPolylines;
  final DateTime fetchedAt;
  final bool fetchSucceeded;

  const OsmViewportSafetySnapshot({
    required this.cameras,
    required this.speedLimits,
    required this.diversions,
    this.safetyRoadPolylines = const [],
    required this.fetchedAt,
    this.fetchSucceeded = true,
  });
}

class OsmViewportSignalsSnapshot {
  final List<TrafficSignalNode> signals;
  final List<List<LatLng>> roadPolylines;
  final Map<String, dynamic> geoJsonFeatureCollection;
  final DateTime fetchedAt;
  final bool fetchSucceeded;

  const OsmViewportSignalsSnapshot({
    required this.signals,
    required this.roadPolylines,
    required this.geoJsonFeatureCollection,
    required this.fetchedAt,
    this.fetchSucceeded = true,
  });
}

class OsmViewportTrafficSnapshot {
  final List<TrafficRoadFlow> flows;
  final DateTime fetchedAt;
  final bool fetchSucceeded;

  const OsmViewportTrafficSnapshot({
    required this.flows,
    required this.fetchedAt,
    this.fetchSucceeded = true,
  });
}

class OsmViewportBuildingsSnapshot {
  final List<Building3DFootprint> buildings;
  final DateTime fetchedAt;
  final bool fetchSucceeded;

  const OsmViewportBuildingsSnapshot({
    required this.buildings,
    required this.fetchedAt,
    this.fetchSucceeded = true,
  });
}

class OsmViewportTransitSnapshot {
  final List<TransitNetworkLine> lines;
  final List<PoiMarker> stations;
  final DateTime fetchedAt;
  final bool fetchSucceeded;

  const OsmViewportTransitSnapshot({
    required this.lines,
    required this.stations,
    required this.fetchedAt,
    this.fetchSucceeded = true,
  });
}

class OsmOverpassService {
  static final http.Client _client = http.Client();

  static const List<String> _overpassEndpoints = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
    'https://overpass.private.coffee/api/interpreter',
  ];

  static const String _drivableHighwayRegex =
      r'^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link)$';

  static const String _majorSignalHighwayRegex =
      r'^(motorway|trunk|primary|secondary|tertiary|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link)$';

  static const Set<String> _majorHighwayClasses = {
    'motorway',
    'trunk',
    'primary',
    'secondary',
    'tertiary',
    'motorway_link',
    'trunk_link',
    'primary_link',
    'secondary_link',
    'tertiary_link',
  };

  static const List<String> _roadClassPriority = [
    'motorway',
    'trunk',
    'primary',
    'secondary',
    'tertiary',
    'motorway_link',
    'trunk_link',
    'primary_link',
    'secondary_link',
    'tertiary_link',
  ];

  /// Returns the highest-priority major road class from [classes], or null if
  /// the node only sits on residential / unclassified / non-signalized colony lanes.
  static String? _pickMajorRoadClass(Set<String> classes) {
    for (final cls in _roadClassPriority) {
      if (classes.contains(cls)) return cls;
    }
    return null;
  }

  static final Map<String, List<Building3DFootprint>> _buildingCache = {};
  static final Map<String, OsmViewportTransitSnapshot> _transitNetworkCache = {};
  static final Map<String, OsmViewportSignalsSnapshot> _viewportSignalCache = {};
  static final Map<String, OsmViewportSafetySnapshot> _viewportSafetyCache = {};
  static final Map<String, ({List<TrafficRoadFlow> flows, DateTime fetchedAt})>
      _viewportTrafficCache = {};

  static final Map<String, Future<Map<String, dynamic>?>> _inFlightQueries = {};
  static final Map<String, DateTime> _endpointCooldownUntil = {};
  static const int _maxConcurrentQueries = 2;
  static int _activeQueries = 0;
  static int _endpointCursor = 0;
  static final List<Completer<void>> _queryWaiters = [];

  @visibleForTesting
  static void resetCachesForTesting() {
    _buildingCache.clear();
    _transitNetworkCache.clear();
    _viewportSignalCache.clear();
    _districtSignalCache.clear();
    _viewportSafetyCache.clear();
    _viewportTrafficCache.clear();
    _endpointCooldownUntil.clear();
    _inFlightQueries.clear();
    _endpointCursor = 0;
    SpatialPoiPipelineService.resetCacheForTesting();
    PlaceEnrichmentService.resetCacheForTesting();
  }

  /// Executes an Overpass QL query with in-flight deduplication, concurrency throttling,
  /// and rate-limit cooldown rotation so mirrors don't reject bursts with HTTP 429.
  static Future<Map<String, dynamic>?> _queryOverpass(
    String ql, {
    bool Function()? isCancelled,
    Duration timeout = const Duration(seconds: 7),
  }) {
    if (isCancelled?.call() == true) return Future.value(null);
    final existing = _inFlightQueries[ql];
    if (existing != null) return existing;

    final future = _runThrottledOverpass(
      ql,
      isCancelled: isCancelled,
      timeout: timeout,
    ).whenComplete(() {
      _inFlightQueries.remove(ql);
    });
    _inFlightQueries[ql] = future;
    return future;
  }

  static Future<Map<String, dynamic>?> _runThrottledOverpass(
    String ql, {
    bool Function()? isCancelled,
    Duration timeout = const Duration(seconds: 7),
  }) async {
    if (isCancelled?.call() == true) return null;
    if (_activeQueries >= _maxConcurrentQueries) {
      final gate = Completer<void>();
      _queryWaiters.add(gate);
      await gate.future;
      if (isCancelled?.call() == true) return null;
    }
    _activeQueries++;
    try {
      final encoded = Uri.encodeQueryComponent(ql);
      final now = DateTime.now();
      final startIdx = _endpointCursor;
      _endpointCursor = (_endpointCursor + 1) % _overpassEndpoints.length;

      final rotated = <String>[
        for (int i = 0; i < _overpassEndpoints.length; i++)
          _overpassEndpoints[(startIdx + i) % _overpassEndpoints.length],
      ];

      final healthy = rotated.where((ep) {
        final until = _endpointCooldownUntil[ep];
        return until == null || now.isAfter(until);
      }).toList();

      final candidates = healthy.isNotEmpty
          ? healthy
          : [
              (List<String>.from(rotated)
                    ..sort((a, b) {
                      final ta = _endpointCooldownUntil[a] ?? now;
                      final tb = _endpointCooldownUntil[b] ?? now;
                      return ta.compareTo(tb);
                    }))
                  .first,
            ];

      for (final endpoint in candidates) {
        if (isCancelled?.call() == true) return null;
        try {
          final uri = Uri.parse('$endpoint?data=$encoded');
          final res = await _client
              .get(uri, headers: const {'User-Agent': 'HyperMaps/3.0'})
              .timeout(timeout);
          if (isCancelled?.call() == true) return null;
          if (res.statusCode == 200 && res.body.trimLeft().startsWith('{')) {
            _endpointCooldownUntil.remove(endpoint);
            return jsonDecode(res.body) as Map<String, dynamic>;
          }
          if (res.statusCode == 429 || res.statusCode >= 500) {
            _endpointCooldownUntil[endpoint] =
                DateTime.now().add(const Duration(seconds: 20));
          }
        } catch (_) {
          _endpointCooldownUntil[endpoint] =
              DateTime.now().add(const Duration(seconds: 12));
        }
      }
      return null;
    } finally {
      _activeQueries--;
      if (_queryWaiters.isNotEmpty) {
        final next = _queryWaiters.removeAt(0);
        if (!next.isCompleted) next.complete();
      }
    }
  }

  // ===========================================================================
  // GeoJSON & Polyline Geometric Snapping Utilities
  // ===========================================================================

  /// Projects [target] orthogonally onto the closest segment of [polyline]
  /// and returns the exact snapped point ON the polyline, perpendicular distance
  /// in meters, and normalized progress (0.0..1.0).
  static ({LatLng snappedPoint, double distanceMeters, double progress})
      projectPointOntoPolyline(List<LatLng> polyline, LatLng target) {
    if (polyline.isEmpty) {
      return (snappedPoint: target, distanceMeters: double.infinity, progress: 0.0);
    }
    if (polyline.length == 1) {
      return (
        snappedPoint: polyline.first,
        distanceMeters: SimulationService.calculateDistanceMeters(polyline.first, target),
        progress: 0.0,
      );
    }

    final cosLat = cos(target.latitude * pi / 180.0).clamp(0.1, 1.0);
    const metersPerDegLat = 111320.0;
    final metersPerDegLon = 111320.0 * cosLat;

    double bestDistSq = double.infinity;
    LatLng bestPoint = polyline.first;
    double bestProgress = 0.0;

    // Precompute cumulative lengths for accurate progress calculation
    final segLengths = <double>[];
    double totalLength = 0.0;
    for (int i = 0; i < polyline.length - 1; i++) {
      final d = SimulationService.calculateDistanceMeters(polyline[i], polyline[i + 1]);
      segLengths.add(d);
      totalLength += d;
    }

    double accumLength = 0.0;
    for (int i = 0; i < polyline.length - 1; i++) {
      final a = polyline[i];
      final b = polyline[i + 1];

      final ax = (a.longitude - target.longitude) * metersPerDegLon;
      final ay = (a.latitude - target.latitude) * metersPerDegLat;
      final bx = (b.longitude - target.longitude) * metersPerDegLon;
      final by = (b.latitude - target.latitude) * metersPerDegLat;

      final dx = bx - ax;
      final dy = by - ay;
      final lenSq = dx * dx + dy * dy;

      double t = 0.0;
      if (lenSq > 1e-9) {
        t = (-(ax * dx + ay * dy) / lenSq).clamp(0.0, 1.0);
      }

      final px = ax + t * dx;
      final py = ay + t * dy;
      final distSq = px * px + py * py;

      if (distSq < bestDistSq) {
        bestDistSq = distSq;
        bestPoint = LatLng(
          a.latitude + (b.latitude - a.latitude) * t,
          a.longitude + (b.longitude - a.longitude) * t,
        );
        if (totalLength > 0) {
          bestProgress = ((accumLength + segLengths[i] * t) / totalLength).clamp(0.0, 1.0);
        } else {
          bestProgress = i / max(1, polyline.length - 1);
        }
      }
      accumLength += segLengths[i];
    }

    return (
      snappedPoint: bestPoint,
      distanceMeters: sqrt(bestDistSq),
      progress: bestProgress,
    );
  }

  /// Snaps [target] onto the nearest road GeoJSON polyline in [roadPolylines]
  /// if within [maxDistanceMeters]. Returns null if the point is off-road/random.
  static ({LatLng snappedPoint, double distanceMeters, List<LatLng> roadPolyline})?
      snapPointToRoadPolylines(
    List<List<LatLng>> roadPolylines,
    LatLng target, {
    double maxDistanceMeters = 28.0,
  }) {
    double bestDist = double.infinity;
    LatLng? bestPoint;
    List<LatLng>? bestLine;

    for (final line in roadPolylines) {
      if (line.length < 2) continue;
      final proj = projectPointOntoPolyline(line, target);
      if (proj.distanceMeters < bestDist) {
        bestDist = proj.distanceMeters;
        bestPoint = proj.snappedPoint;
        bestLine = line;
      }
    }

    if (bestPoint != null && bestLine != null && bestDist <= maxDistanceMeters) {
      return (
        snappedPoint: bestPoint,
        distanceMeters: bestDist,
        roadPolyline: bestLine,
      );
    }
    return null;
  }

  static List<LatLng> _extractGeometryPolyline(Map<String, dynamic> el) {
    final geom = el['geometry'] as List<dynamic>?;
    if (geom == null || geom.isEmpty) return const [];
    final pts = <LatLng>[];
    for (final rawPt in geom) {
      if (rawPt is Map<String, dynamic>) {
        final lat = (rawPt['lat'] as num?)?.toDouble();
        final lon = (rawPt['lon'] as num?)?.toDouble();
        if (lat != null && lon != null) {
          pts.add(LatLng(lat, lon));
        }
      }
    }
    return pts;
  }

  static LatLng _polylineMidpoint(List<LatLng> pts) {
    if (pts.isEmpty) return const LatLng(0, 0);
    if (pts.length == 1) return pts.first;
    double total = 0;
    for (int i = 0; i < pts.length - 1; i++) {
      total += SimulationService.calculateDistanceMeters(pts[i], pts[i + 1]);
    }
    if (total <= 1.0) return pts[pts.length ~/ 2];
    final half = total * 0.5;
    double accum = 0;
    for (int i = 0; i < pts.length - 1; i++) {
      final segLen = SimulationService.calculateDistanceMeters(pts[i], pts[i + 1]);
      if (accum + segLen >= half && segLen > 0) {
        final t = ((half - accum) / segLen).clamp(0.0, 1.0);
        return LatLng(
          pts[i].latitude + (pts[i + 1].latitude - pts[i].latitude) * t,
          pts[i].longitude + (pts[i + 1].longitude - pts[i].longitude) * t,
        );
      }
      accum += segLen;
    }
    return pts[pts.length ~/ 2];
  }

  /// Parses OSM `maxspeed` values like "60", "50 km/h", "30 mph", "IN:urban", "IN:motorway".
  static int? parseOsmMaxSpeedKmH(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty || trimmed == 'none' || trimmed == 'signals' || trimmed == 'variable') {
      return null;
    }
    if (trimmed.contains('mph')) {
      final numPart = double.tryParse(trimmed.replaceAll(RegExp(r'[^0-9.]'), ''));
      if (numPart != null && numPart > 0) {
        return (numPart * 1.60934).round().clamp(15, 140);
      }
    }
    final numeric = int.tryParse(trimmed.replaceAll(RegExp(r'[^0-9]'), ''));
    if (numeric != null && numeric >= 10 && numeric <= 160) {
      return numeric;
    }
    if (trimmed.contains('motorway') || trimmed.contains('expressway')) return 100;
    if (trimmed.contains('trunk') || trimmed.contains('rural')) return 80;
    if (trimmed.contains('urban')) return 50;
    if (trimmed.contains('living_street') || trimmed.contains('walk')) return 20;
    return null;
  }

  /// Fetches REAL OpenStreetMap traffic signals, ALL speed cameras, latest speed limits,
  /// road diversions/closures (with full GeoJSON polyline geometry), toll plazas, and POIs
  /// snapped strictly onto the GeoJSON route polyline!
  static Future<OsmRouteEnrichmentResult> fetchRealRouteFeatures({
    required List<LatLng> routePoints,
    required List<NavigationStep> steps,
  }) async {
    if (routePoints.length < 2) {
      return OsmRouteEnrichmentResult(
        routeSignals: const [],
        ambientSignals: const [],
        cameras: const [],
        speedLimitZones: const [],
        diversions: const [],
        tollPlazas: const [],
        pois: const [],
      );
    }

    final sampleIndices = <int>{
      0,
      min(routePoints.length - 1, (routePoints.length * 0.08).round()),
      min(routePoints.length - 1, (routePoints.length * 0.20).round()),
      min(routePoints.length - 1, (routePoints.length * 0.35).round()),
      min(routePoints.length - 1, (routePoints.length * 0.50).round()),
      min(routePoints.length - 1, (routePoints.length * 0.65).round()),
      min(routePoints.length - 1, (routePoints.length * 0.80).round()),
      min(routePoints.length - 1, (routePoints.length * 0.92).round()),
      routePoints.length - 1,
    }.toList()
      ..sort();

    final queryParts = <String>[];
    for (final idx in sampleIndices) {
      final pt = routePoints[idx];
      final lat = pt.latitude.toStringAsFixed(4);
      final lon = pt.longitude.toStringAsFixed(4);
      queryParts.add('node["highway"="speed_camera"](around:4500,$lat,$lon);');
      queryParts.add('node["enforcement"~"^(maxspeed|traffic_signals|average_speed|bus_lane)\$"](around:4500,$lat,$lon);');
      queryParts.add('node["man_made"="surveillance"]["surveillance:type"~"^(camera|ALPR|ANPR)\$"](around:4500,$lat,$lon);');
      queryParts.add('way["highway"]["maxspeed"](around:1000,$lat,$lon);');
      queryParts.add('way["highway"="construction"](around:2200,$lat,$lon);');
      queryParts.add('node["highway"="construction"](around:2000,$lat,$lon);');
      queryParts.add('way["detour"](around:2200,$lat,$lon);');
      queryParts.add('node["barrier"~"^(block|jersey_barrier)\$"](around:1800,$lat,$lon);');
      queryParts.add('node["barrier"="toll_booth"](around:7000,$lat,$lon);');
      queryParts.add('node["highway"="toll_gantry"](around:7000,$lat,$lon);');
      queryParts.add('way["barrier"="toll_booth"](around:7000,$lat,$lon);');
    }

    final start = routePoints.first;
    final end = routePoints.last;
    queryParts.add(
      'node["amenity"~"^(charging_station|fuel|parking|restaurant|cafe|hospital)\$"](around:2800,${start.latitude.toStringAsFixed(4)},${start.longitude.toStringAsFixed(4)});',
    );
    queryParts.add(
      'node["amenity"~"^(charging_station|fuel|parking|restaurant|cafe|hospital)\$"](around:2500,${end.latitude.toStringAsFixed(4)},${end.longitude.toStringAsFixed(4)});',
    );

    final ql = '[out:json][timeout:8];(${queryParts.join()});out geom 480;';

    final results = await Future.wait([
      _queryOverpass(ql),
      fetchRouteSignalsAlongPolyline(routePoints: routePoints, steps: steps),
    ]);

    final json = results[0] as Map<String, dynamic>?;
    final polySignals = results[1] as ({
      List<TrafficSignalNode> routeSignals,
      List<TrafficSignalNode> ambientSignals,
    });

    if (json == null &&
        polySignals.routeSignals.isEmpty &&
        polySignals.ambientSignals.isEmpty) {
      return OsmRouteEnrichmentResult(
        routeSignals: const [],
        ambientSignals: const [],
        cameras: const [],
        speedLimitZones: const [],
        diversions: const [],
        tollPlazas: const [],
        pois: const [],
      );
    }

    final parsed = json != null
        ? _parseOverpassRouteElements(
            elements: (json['elements'] as List<dynamic>? ?? []),
            routePoints: routePoints,
            steps: steps,
          )
        : OsmRouteEnrichmentResult(
            routeSignals: const [],
            ambientSignals: const [],
            cameras: const [],
            speedLimitZones: const [],
            diversions: const [],
            tollPlazas: const [],
            pois: const [],
          );

    final mergedRouteSignals = <TrafficSignalNode>[...polySignals.routeSignals];
    for (final sig in parsed.routeSignals) {
      if (!mergedRouteSignals.any(
        (e) =>
            e.id == sig.id ||
            SimulationService.calculateDistanceMeters(e.location, sig.location) < 25.0,
      )) {
        mergedRouteSignals.add(sig);
      }
    }
    mergedRouteSignals.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    final mergedAmbientSignals = <TrafficSignalNode>[...polySignals.ambientSignals];
    for (final sig in parsed.ambientSignals) {
      if (!mergedAmbientSignals.any((e) => e.id == sig.id) &&
          !mergedRouteSignals.any((e) => e.id == sig.id)) {
        mergedAmbientSignals.add(sig);
      }
    }

    return OsmRouteEnrichmentResult(
      routeSignals: mergedRouteSignals,
      ambientSignals: mergedAmbientSignals,
      cameras: parsed.cameras,
      speedLimitZones: parsed.speedLimitZones,
      diversions: parsed.diversions,
      tollPlazas: parsed.tollPlazas,
      pois: parsed.pois,
      fetchedAt: parsed.fetchedAt,
    );
  }

  /// Queries ALL traffic signals along a route polyline corridor using Overpass
  /// `(around:120, lat1,lon1, ...)` + connected drivable road ways for road polydata.
  static Future<({
    List<TrafficSignalNode> routeSignals,
    List<TrafficSignalNode> ambientSignals,
  })> fetchRouteSignalsAlongPolyline({
    required List<LatLng> routePoints,
    required List<NavigationStep> steps,
  }) async {
    if (routePoints.length < 2) {
      return (
        routeSignals: const <TrafficSignalNode>[],
        ambientSignals: const <TrafficSignalNode>[],
      );
    }

    // Downsample route polyline to max 34 vertices so Overpass URL stays compact
    final sampled = <LatLng>[];
    final step = max(1, (routePoints.length / 33).ceil());
    for (int i = 0; i < routePoints.length; i += step) {
      sampled.add(routePoints[i]);
    }
    if (sampled.last != routePoints.last) {
      sampled.add(routePoints.last);
    }

    final tubeCoords = sampled
        .map((p) => '${p.latitude.toStringAsFixed(4)},${p.longitude.toStringAsFixed(4)}')
        .join(',');

    final ql = '[out:json][timeout:9];'
        'node(around:120,$tubeCoords)["highway"="traffic_signals"]->.rsigs;'
        'way(bn.rsigs)["highway"~"$_majorSignalHighwayRegex"]->.rways;'
        '(.rsigs; .rways;);'
        'out geom 560;';

    final json = await _queryOverpass(ql);
    if (json == null) {
      return (
        routeSignals: const <TrafficSignalNode>[],
        ambientSignals: const <TrafficSignalNode>[],
      );
    }

    final nowEpochSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final elements = (json['elements'] as List<dynamic>? ?? []);
    final Map<int, Set<String>> nodeToRoadNames = {};
    final Map<int, Set<String>> nodeToRoadClasses = {};
    final Map<int, List<List<LatLng>>> nodeToPolylines = {};
    final List<Map<String, dynamic>> signalNodes = [];

    for (final raw in elements) {
      final el = raw as Map<String, dynamic>;
      if (el['type'] == 'way') {
        final wayTags = (el['tags'] as Map<String, dynamic>?) ?? const {};
        final hwClass = (wayTags['highway'] ?? '').toString().toLowerCase();
        final roadName = (wayTags['name'] ?? wayTags['ref'] ?? '').toString().trim();
        final poly = _extractGeometryPolyline(el);
        final nodeIds = (el['nodes'] as List<dynamic>? ?? []).cast<int>();
        for (final nid in nodeIds) {
          if (roadName.isNotEmpty) {
            nodeToRoadNames.putIfAbsent(nid, () => <String>{}).add(roadName);
          }
          if (hwClass.isNotEmpty) {
            nodeToRoadClasses.putIfAbsent(nid, () => <String>{}).add(hwClass);
          }
          if (poly.length >= 2) {
            nodeToPolylines.putIfAbsent(nid, () => <List<LatLng>>[]).add(poly);
          }
        }
      } else if (el['type'] == 'node') {
        signalNodes.add(el);
      }
    }

    final List<TrafficSignalNode> routeSignals = [];
    final List<TrafficSignalNode> ambientSignals = [];

    for (final el in signalNodes) {
      final lat = (el['lat'] as num?)?.toDouble();
      final lon = (el['lon'] as num?)?.toDouble();
      if (lat == null || lon == null) continue;
      final tags = (el['tags'] as Map<String, dynamic>?) ?? const {};
      if (_isPedestrianOnlySignal(tags)) continue;

      final nid = el['id'] as int;
      final connectedWays = nodeToPolylines[nid] ?? const <List<LatLng>>[];
      final majorClass = _pickMajorRoadClass(nodeToRoadClasses[nid] ?? const {});
      if (connectedWays.isEmpty || majorClass == null) continue;

      final rawLoc = LatLng(lat, lon);
      final snap = projectPointOntoPolyline(routePoints, rawLoc);
      final hwClass = majorClass;
      final roadNames = (nodeToRoadNames[nid]?.toList() ?? const <String>[]);
      final roadLabel = roadNames.length >= 2
          ? '${roadNames[0]} × ${roadNames[1]}'
          : (roadNames.isNotEmpty ? roadNames.first : _nearestRoadName(steps, snap.snappedPoint));

      if (snap.distanceMeters <= 38.0) {
        final snappedLoc = snap.snappedPoint;
        if (routeSignals.any(
          (e) => SimulationService.calculateDistanceMeters(e.location, snappedLoc) < 25.0,
        )) {
          continue;
        }
        final routeSlice = _extractLocalRoadSlice(routePoints, snappedLoc, 90.0);
        routeSignals.add(
          _buildDeterministicSignal(
            id: 'OSM_SIG_$nid',
            location: snappedLoc,
            tags: tags,
            nearestStepName: roadLabel,
            highwayClass: hwClass,
            routeProgress: snap.progress,
            nowEpochSec: nowEpochSec,
            roadPolyline: routeSlice,
            intersectionPolylines: connectedWays,
          ),
        );
      } else if (snap.distanceMeters <= 1500.0) {
        final roadSnap = connectedWays.isNotEmpty
            ? snapPointToRoadPolylines(connectedWays, rawLoc, maxDistanceMeters: 22.0)
            : null;
        final loc = roadSnap?.snappedPoint ?? rawLoc;
        final slice = roadSnap != null
            ? _extractLocalRoadSlice(roadSnap.roadPolyline, loc, 85.0)
            : const <LatLng>[];
        ambientSignals.add(
          _buildDeterministicSignal(
            id: 'OSM_SIG_$nid',
            location: loc,
            tags: tags,
            nearestStepName: roadLabel,
            highwayClass: hwClass,
            routeProgress: snap.progress,
            nowEpochSec: nowEpochSec,
            roadPolyline: slice,
            intersectionPolylines: connectedWays,
          ),
        );
      }
    }

    routeSignals.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));
    return (routeSignals: routeSignals, ambientSignals: ambientSignals);
  }

  /// Dynamically queries real signals, ALL speed cameras, latest maxspeed limits,
  /// road diversions/closures (with GeoJSON polylines), and toll booths ahead of live GPS!
  static Future<OsmRouteEnrichmentResult> fetchAheadCorridorFeatures({
    required LatLng userPosition,
    required List<LatLng> routePoints,
    required List<NavigationStep> steps,
  }) async {
    final lat = userPosition.latitude.toStringAsFixed(4);
    final lon = userPosition.longitude.toStringAsFixed(4);
    final ql = '[out:json][timeout:7];('
        'node["highway"="traffic_signals"](around:4000,$lat,$lon)->.aheadSigs;'
        'way(bn.aheadSigs)["highway"~"$_majorSignalHighwayRegex"]->.aheadSigWays;'
        'node["highway"="speed_camera"](around:6500,$lat,$lon);'
        'node["enforcement"~"^(maxspeed|traffic_signals|average_speed|bus_lane)\$"](around:6500,$lat,$lon);'
        'node["man_made"="surveillance"]["surveillance:type"~"^(camera|ALPR|ANPR)\$"](around:6500,$lat,$lon);'
        'way["highway"]["maxspeed"](around:1600,$lat,$lon);'
        'way["highway"="construction"](around:4000,$lat,$lon);'
        'node["highway"="construction"](around:4000,$lat,$lon);'
        'way["detour"](around:4000,$lat,$lon);'
        'node["barrier"~"^(block|jersey_barrier)\$"](around:3200,$lat,$lon);'
        'node["barrier"="toll_booth"](around:14000,$lat,$lon);'
        'node["highway"="toll_gantry"](around:14000,$lat,$lon);'
        'way["barrier"="toll_booth"](around:14000,$lat,$lon);'
        ');out geom 260;';

    final json = await _queryOverpass(ql);
    if (json == null) {
      return OsmRouteEnrichmentResult(
        routeSignals: const [],
        ambientSignals: const [],
        cameras: const [],
        speedLimitZones: const [],
        diversions: const [],
        tollPlazas: const [],
        pois: const [],
      );
    }

    return _parseOverpassRouteElements(
      elements: (json['elements'] as List<dynamic>? ?? []),
      routePoints: routePoints,
      steps: steps,
      requireMajorSignalWay: true,
    );
  }

  /// Fetches live speed cameras, latest speed limits & road diversions around the map center
  /// strictly validated and snapped onto real drivable OSM road GeoJSON polylines (never random points!).
  static Future<OsmViewportSafetySnapshot> fetchViewportSafetyFeatures(
    LatLng center, {
    bool forceRefresh = false,
  }) async {
    final key =
        '${(center.latitude * 100).round()}_${(center.longitude * 100).round()}';
    if (!forceRefresh && _viewportSafetyCache.containsKey(key)) {
      final cached = _viewportSafetyCache[key]!;
      if (DateTime.now().difference(cached.fetchedAt).inSeconds < 60) {
        return cached;
      }
    }

    final lat = center.latitude.toStringAsFixed(4);
    final lon = center.longitude.toStringAsFixed(4);
    final ql = '[out:json][timeout:7];('
        'node["highway"="speed_camera"](around:5500,$lat,$lon)->.cams;'
        'node["enforcement"~"^(maxspeed|traffic_signals|average_speed|bus_lane)\$"](around:5500,$lat,$lon)->.enf;'
        'node["man_made"="surveillance"]["surveillance:type"~"^(camera|ALPR|ANPR)\$"](around:5500,$lat,$lon)->.surv;'
        'node["barrier"~"^(block|jersey_barrier)\$"](around:3200,$lat,$lon)->.bar;'
        'node["highway"="construction"](around:3500,$lat,$lon)->.cnode;'
        '(.cams; .enf; .surv; .bar; .cnode;)->.pts;'
        'way(bn.pts)["highway"~"$_drivableHighwayRegex"]->.ptRoads;'
        'way["highway"]["maxspeed"](around:1500,$lat,$lon)->.spdRoads;'
        'way["highway"="construction"](around:4200,$lat,$lon)->.conWays;'
        'way["detour"](around:4200,$lat,$lon)->.detWays;'
        '(.pts; .ptRoads; .spdRoads; .conWays; .detWays;);'
        ');out geom 220;';

    final json = await _queryOverpass(ql);
    final now = DateTime.now();
    if (json == null) {
      if (_viewportSafetyCache.containsKey(key)) {
        return _viewportSafetyCache[key]!;
      }
      return OsmViewportSafetySnapshot(
        cameras: const [],
        speedLimits: const [],
        diversions: const [],
        safetyRoadPolylines: const [],
        fetchedAt: now,
        fetchSucceeded: false,
      );
    }

    final elements = (json['elements'] as List<dynamic>? ?? []);
    final List<List<LatLng>> drivableRoadPolylines = [];
    final List<Map<String, dynamic>> wayElements = [];
    final List<Map<String, dynamic>> nodeElements = [];

    for (final raw in elements) {
      final el = raw as Map<String, dynamic>;
      if (el['type'] == 'way') {
        wayElements.add(el);
        final tags = (el['tags'] as Map<String, dynamic>?) ?? const {};
        final hw = (tags['highway'] ?? '').toString();
        final pts = _extractGeometryPolyline(el);
        if (pts.length >= 2 && hw.isNotEmpty && hw != 'footway' && hw != 'path' && hw != 'cycleway') {
          drivableRoadPolylines.add(pts);
        }
      } else if (el['type'] == 'node') {
        nodeElements.add(el);
      }
    }

    final List<SpeedCamera> cameras = [];
    final List<SpeedLimitZone> speedLimits = [];
    final List<RoadIncident> diversions = [];
    final List<List<LatLng>> safetyRoadPolylines = [];

    // 1. Process road-way features first (each has exact GeoJSON polyline geometry!)
    for (final el in wayElements) {
      final pts = _extractGeometryPolyline(el);
      if (pts.length < 2) continue;
      final tags = (el['tags'] as Map<String, dynamic>?) ?? const {};
      final idStr = '${el['id']}';
      final midLoc = _polylineMidpoint(pts);

      final div = _diversionFromOsmTags(
        idStr,
        midLoc,
        tags,
        null,
        0.0,
        now,
        affectedPolyline: pts,
      );
      if (div != null &&
          !diversions.any(
            (d) => SimulationService.calculateDistanceMeters(d.location, midLoc) < 85,
          )) {
        diversions.add(div);
        safetyRoadPolylines.add(pts);
      }

      if (tags.containsKey('maxspeed') && tags.containsKey('highway')) {
        final limit = parseOsmMaxSpeedKmH(tags['maxspeed']?.toString());
        if (limit != null) {
          final roadName =
              (tags['name'] ?? tags['ref'] ?? tags['highway'] ?? 'City Road').toString();
          if (!speedLimits.any(
            (z) => SimulationService.calculateDistanceMeters(z.location, midLoc) < 120,
          )) {
            speedLimits.add(
              SpeedLimitZone(
                id: 'OSM_VP_SPD_$idStr',
                roadName: roadName,
                speedLimitKmH: limit,
                location: midLoc,
                routeProgress: 0.0,
                source: 'OSM Live maxspeed',
                updatedAt: now,
                isSchoolOrHospitalZone: _isSensitiveZone(tags),
              ),
            );
          }
        }
      }
    }

    // 2. Process point features ONLY if they snap tightly onto a real drivable road polyline!
    for (final el in nodeElements) {
      final elLat = (el['lat'] as num?)?.toDouble();
      final elLon = (el['lon'] as num?)?.toDouble();
      if (elLat == null || elLon == null) continue;
      final rawLoc = LatLng(elLat, elLon);
      final tags = (el['tags'] as Map<String, dynamic>?) ?? const {};
      final idStr = '${el['id']}';

      final roadSnap = snapPointToRoadPolylines(
        drivableRoadPolylines,
        rawLoc,
        maxDistanceMeters: 28.0,
      );
      if (roadSnap == null) {
        // Ignore off-road / stray disconnected nodes
        continue;
      }
      final snappedLoc = roadSnap.snappedPoint;

      final cam = _cameraFromOsmTags(idStr, snappedLoc, tags, null, 0.0, now);
      if (cam != null) {
        if (!cameras.any(
          (e) => SimulationService.calculateDistanceMeters(e.location, snappedLoc) < 50,
        )) {
          cameras.add(cam);
        }
        continue;
      }

      final div = _diversionFromOsmTags(
        idStr,
        snappedLoc,
        tags,
        null,
        0.0,
        now,
        affectedPolyline: _extractLocalRoadSlice(roadSnap.roadPolyline, snappedLoc, 140),
      );
      if (div != null &&
          !diversions.any(
            (d) => SimulationService.calculateDistanceMeters(d.location, snappedLoc) < 85,
          )) {
        diversions.add(div);
        if (div.affectedPolyline.length >= 2) {
          safetyRoadPolylines.add(div.affectedPolyline);
        }
      }
    }

    final snapshot = OsmViewportSafetySnapshot(
      cameras: cameras,
      speedLimits: speedLimits,
      diversions: diversions,
      safetyRoadPolylines: safetyRoadPolylines,
      fetchedAt: now,
    );
    if (_viewportSafetyCache.length > 35) {
      _viewportSafetyCache.remove(_viewportSafetyCache.keys.first);
    }
    _viewportSafetyCache[key] = snapshot;
    return snapshot;
  }

  /// Extracts a localized sub-polyline (~[halfSpanMeters] on each side) around [center]
  /// along [roadPolyline] so node-based barriers/diversions highlight the road geometry.
  static List<LatLng> _extractLocalRoadSlice(
    List<LatLng> roadPolyline,
    LatLng center,
    double halfSpanMeters,
  ) {
    if (roadPolyline.length < 2) return const [];
    int closestIdx = 0;
    double best = double.infinity;
    for (int i = 0; i < roadPolyline.length; i++) {
      final d = SimulationService.calculateDistanceMeters(roadPolyline[i], center);
      if (d < best) {
        best = d;
        closestIdx = i;
      }
    }
    int startIdx = closestIdx;
    double backDist = 0;
    while (startIdx > 0 && backDist < halfSpanMeters) {
      backDist += SimulationService.calculateDistanceMeters(
        roadPolyline[startIdx],
        roadPolyline[startIdx - 1],
      );
      startIdx--;
    }
    int endIdx = closestIdx;
    double fwdDist = 0;
    while (endIdx < roadPolyline.length - 1 && fwdDist < halfSpanMeters) {
      fwdDist += SimulationService.calculateDistanceMeters(
        roadPolyline[endIdx],
        roadPolyline[endIdx + 1],
      );
      endIdx++;
    }
    if (endIdx <= startIdx) return const [];
    return roadPolyline.sublist(startIdx, endIdx + 1);
  }

  static OsmRouteEnrichmentResult _parseOverpassRouteElements({
    required List<dynamic> elements,
    required List<LatLng> routePoints,
    required List<NavigationStep> steps,
    bool requireMajorSignalWay = false,
  }) {
    final now = DateTime.now();
    final nowEpochSec = now.millisecondsSinceEpoch ~/ 1000;

    final Map<int, Set<String>> majorSignalRoadClasses = {};
    if (requireMajorSignalWay) {
      for (final raw in elements) {
        final el = raw as Map<String, dynamic>;
        if (el['type'] == 'way') {
          final wayTags = (el['tags'] as Map<String, dynamic>?) ?? const {};
          final hw = (wayTags['highway'] ?? '').toString().toLowerCase();
          if (_majorHighwayClasses.contains(hw)) {
            final nodeIds = (el['nodes'] as List<dynamic>? ?? []).cast<int>();
            for (final nid in nodeIds) {
              majorSignalRoadClasses.putIfAbsent(nid, () => <String>{}).add(hw);
            }
          }
        }
      }
    }

    final List<TrafficSignalNode> routeSignals = [];
    final List<TrafficSignalNode> ambientSignals = [];
    final List<SpeedCamera> cameras = [];
    final List<SpeedLimitZone> speedLimitZones = [];
    final List<RoadIncident> diversions = [];
    final List<TollPlaza> tollPlazas = [];
    final List<PoiMarker> pois = [];

    for (final raw in elements) {
      final el = raw as Map<String, dynamic>;
      final wayPts = el['type'] == 'way' ? _extractGeometryPolyline(el) : const <LatLng>[];
      final center = el['center'] as Map<String, dynamic>?;
      final lat = ((el['lat'] ?? center?['lat']) as num?)?.toDouble() ??
          (wayPts.isNotEmpty ? _polylineMidpoint(wayPts).latitude : null);
      final lon = ((el['lon'] ?? center?['lon']) as num?)?.toDouble() ??
          (wayPts.isNotEmpty ? _polylineMidpoint(wayPts).longitude : null);
      if (lat == null || lon == null) continue;
      final rawLoc = LatLng(lat, lon);
      final tags = (el['tags'] as Map<String, dynamic>?) ?? const {};
      final idStr = '${el['id']}';

      if (tags['highway'] == 'traffic_signals') {
        if (_isPedestrianOnlySignal(tags)) continue;
        String? majorClass;
        if (requireMajorSignalWay) {
          final nid = el['id'] is int ? el['id'] as int : int.tryParse(idStr);
          majorClass = nid == null
              ? null
              : _pickMajorRoadClass(majorSignalRoadClasses[nid] ?? const {});
          if (majorClass == null) continue;
        }
        final snap = projectPointOntoPolyline(routePoints, rawLoc);
        final roadSlice = _extractLocalRoadSlice(
          routePoints,
          snap.snappedPoint,
          90.0,
        );
        // Snap onto the primary GeoJSON route polyline if genuinely on this road (<= 34m)
        if (snap.distanceMeters <= 34.0) {
          final snappedLoc = snap.snappedPoint;
          final signalNode = _buildDeterministicSignal(
            id: 'OSM_SIG_$idStr',
            location: snappedLoc,
            tags: tags,
            nearestStepName: _nearestRoadName(steps, snappedLoc),
            highwayClass: majorClass,
            routeProgress: snap.progress,
            nowEpochSec: nowEpochSec,
            roadPolyline: roadSlice,
          );
          final tooClose = routeSignals.any(
            (existing) =>
                SimulationService.calculateDistanceMeters(existing.location, snappedLoc) < 25.0,
          );
          if (!tooClose) {
            routeSignals.add(signalNode);
          }
        } else if (snap.distanceMeters <= 900.0) {
          // Keep nearby corridor signals as ambient candidates for alternate routes
          ambientSignals.add(
            _buildDeterministicSignal(
              id: 'OSM_SIG_$idStr',
              location: rawLoc,
              tags: tags,
              nearestStepName: _nearestRoadName(steps, rawLoc),
              routeProgress: snap.progress,
              nowEpochSec: nowEpochSec,
            ),
          );
        }
      } else if (tags['barrier'] == 'toll_booth' || tags['highway'] == 'toll_gantry') {
        final snap = projectPointOntoPolyline(routePoints, rawLoc);
        if (snap.distanceMeters <= 55.0) {
          final snappedLoc = snap.snappedPoint;
          final tooClose = tollPlazas.any(
            (t) => SimulationService.calculateDistanceMeters(t.location, snappedLoc) < 300.0,
          );
          if (!tooClose) {
            final hwy = _nearestRoadName(steps, snappedLoc) ??
                (tags['operator'] ?? tags['ref'] ?? 'Expressway').toString();
            final rawName = (tags['name'] ?? tags['operator'] ?? '').toString().trim();
            tollPlazas.add(
              TollPlaza(
                id: 'OSM_TOLL_$idStr',
                name: rawName.isNotEmpty ? rawName : '$hwy Toll Plaza',
                location: snappedLoc,
                routeProgress: snap.progress,
                highwayName: hwy,
                fastagSupported: tags['payment:etc'] != 'no',
                lanesCount: int.tryParse((tags['lanes'] ?? '').toString()) ?? 8,
              ),
            );
          }
        }
      } else if (tags['highway'] == 'speed_camera' ||
          tags.containsKey('enforcement') ||
          tags['man_made'] == 'surveillance') {
        final snap = projectPointOntoPolyline(routePoints, rawLoc);
        if (snap.distanceMeters <= 45.0) {
          final snappedLoc = snap.snappedPoint;
          final cam = _cameraFromOsmTags(
            idStr,
            snappedLoc,
            tags,
            _nearestRoadName(steps, snappedLoc),
            snap.progress,
            now,
          );
          if (cam != null &&
              !cameras.any(
                (e) => SimulationService.calculateDistanceMeters(e.location, snappedLoc) < 55.0,
              )) {
            cameras.add(cam);
          }
        }
      } else if (tags.containsKey('maxspeed') && tags.containsKey('highway')) {
        final snap = projectPointOntoPolyline(routePoints, rawLoc);
        if (snap.distanceMeters <= 32.0) {
          final snappedLoc = snap.snappedPoint;
          final limit = parseOsmMaxSpeedKmH(tags['maxspeed']?.toString());
          if (limit != null) {
            final roadName = (tags['name'] ??
                    tags['ref'] ??
                    _nearestRoadName(steps, snappedLoc) ??
                    'Highway Corridor')
                .toString();
            final tooClose = speedLimitZones.any(
              (z) =>
                  (z.speedLimitKmH == limit &&
                      SimulationService.calculateDistanceMeters(z.location, snappedLoc) < 350.0) ||
                  SimulationService.calculateDistanceMeters(z.location, snappedLoc) < 110.0,
            );
            if (!tooClose) {
              speedLimitZones.add(
                SpeedLimitZone(
                  id: 'OSM_SPD_$idStr',
                  roadName: roadName,
                  speedLimitKmH: limit,
                  location: snappedLoc,
                  routeProgress: snap.progress,
                  source: 'OSM Live maxspeed',
                  updatedAt: now,
                  isSchoolOrHospitalZone: _isSensitiveZone(tags),
                ),
              );
            }
          }
        }
      } else if (tags['highway'] == 'construction' ||
          tags.containsKey('detour') ||
          tags['barrier'] == 'block' ||
          tags['barrier'] == 'jersey_barrier') {
        final snap = projectPointOntoPolyline(routePoints, rawLoc);
        if (snap.distanceMeters <= 45.0) {
          final snappedLoc = snap.snappedPoint;
          final poly = wayPts.length >= 2
              ? wayPts
              : _extractLocalRoadSlice(routePoints, snappedLoc, 140);
          final div = _diversionFromOsmTags(
            idStr,
            snappedLoc,
            tags,
            _nearestRoadName(steps, snappedLoc),
            snap.progress,
            now,
            affectedPolyline: poly,
          );
          if (div != null &&
              !diversions.any(
                (d) => SimulationService.calculateDistanceMeters(d.location, snappedLoc) < 120.0,
              )) {
            diversions.add(div);
          }
        }
      } else if (tags.containsKey('amenity')) {
        final poi = _poiFromOsmTags(idStr, rawLoc, tags);
        if (poi != null && pois.length < 28) {
          pois.add(poi);
        }
      }
    }

    routeSignals.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));
    cameras.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));
    speedLimitZones.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));
    diversions.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));
    tollPlazas.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    return OsmRouteEnrichmentResult(
      routeSignals: routeSignals,
      ambientSignals: ambientSignals,
      cameras: cameras,
      speedLimitZones: speedLimitZones,
      diversions: diversions,
      tollPlazas: tollPlazas,
      pois: pois,
      fetchedAt: now,
    );
  }

  static bool _isPedestrianOnlySignal(Map<String, dynamic> tags) {
    final sigType = (tags['traffic_signals'] ?? '').toString().toLowerCase();
    final crossing = (tags['crossing'] ?? '').toString().toLowerCase();
    return sigType == 'pedestrian_crossing' ||
        sigType == 'crossing' ||
        (crossing.isNotEmpty && tags['highway'] == 'crossing');
  }

  static SpeedCamera? _cameraFromOsmTags(
    String idStr,
    LatLng loc,
    Map<String, dynamic> tags,
    String? nearestRoad,
    double routeProgress,
    DateTime now,
  ) {
    final enforcement = (tags['enforcement'] ?? '').toString().toLowerCase();
    final surveillance = (tags['surveillance:type'] ?? '').toString().toLowerCase();
    final isSurveillanceCam = tags['man_made'] == 'surveillance' &&
        (surveillance == 'camera' || surveillance == 'alpr' || surveillance == 'anpr');
    final isSpeedCam = tags['highway'] == 'speed_camera' ||
        enforcement == 'maxspeed' ||
        enforcement == 'traffic_signals' ||
        enforcement == 'average_speed' ||
        enforcement == 'bus_lane' ||
        isSurveillanceCam;
    if (!isSpeedCam) return null;

    final metaText =
        '${tags['name'] ?? ''} ${tags['note'] ?? ''} ${tags['description'] ?? ''} ${tags['surveillance:mount'] ?? ''} ${tags['camera:type'] ?? ''} ${tags['camera:mount'] ?? ''}'
            .toLowerCase();
    final bool hasHiddenSignal = metaText.contains('hidden') ||
        metaText.contains('concealed') ||
        metaText.contains('unmarked') ||
        metaText.contains('mobile') ||
        metaText.contains('covert') ||
        metaText.contains('interceptor') ||
        metaText.contains('laser') ||
        metaText.contains('gantry') ||
        surveillance == 'alpr' ||
        surveillance == 'anpr' ||
        (isSurveillanceCam && tags['highway'] != 'speed_camera') ||
        (enforcement == 'maxspeed' && tags['highway'] != 'speed_camera');

    CameraType camType = CameraType.speedTrap;
    int sectionLen = 0;
    String method = 'Fixed Doppler Radar';
    int confidence = 98;

    if (enforcement == 'traffic_signals') {
      camType = CameraType.redLightCamera;
      method = 'Red-Light Optical';
    } else if (enforcement == 'average_speed') {
      camType = CameraType.sectionSpeed;
      sectionLen = 1200;
      method = 'Section ANPR Pair';
    } else if (enforcement == 'bus_lane') {
      camType = CameraType.busLaneCamera;
      method = 'Bus Lane Enforcement';
    } else if (hasHiddenSignal) {
      camType = CameraType.hiddenSpeedCamera;
      method = (surveillance == 'alpr' || surveillance == 'anpr')
          ? 'ALPR / ANPR Gantry'
          : (metaText.contains('mobile') || metaText.contains('interceptor')
              ? 'Mobile Radar Unit'
              : 'Concealed Enforcement Sensor');
      confidence = isSurveillanceCam ? 88 : 94;
    }

    final limit = parseOsmMaxSpeedKmH(tags['maxspeed']?.toString()) ?? 60;
    final roadName = (tags['name'] ?? nearestRoad ?? 'Enforced Corridor').toString();
    final dir = (tags['direction'] ?? 'All Lanes').toString();

    return SpeedCamera(
      id: 'OSM_CAM_$idStr',
      type: camType,
      speedLimitKmH: limit.clamp(25, 120),
      location: loc,
      title: (tags['name'] ?? '${camType.displayLabel} · $limit km/h').toString(),
      subtext: hasHiddenSignal
          ? '$method · $limit km/h Zone'
          : 'Live OSM Radar · $limit km/h Limit',
      sectionLengthMeters: sectionLen,
      routeProgress: routeProgress,
      roadName: roadName,
      direction: dir,
      lastVerifiedAt: now,
      isHidden: hasHiddenSignal,
      enforcementMethod: method,
      confidencePercent: confidence,
    );
  }

  static RoadIncident? _diversionFromOsmTags(
    String idStr,
    LatLng loc,
    Map<String, dynamic> tags,
    String? nearestRoad,
    double routeProgress,
    DateTime now, {
    List<LatLng> affectedPolyline = const [],
  }) {
    final highway = (tags['highway'] ?? '').toString();
    final barrier = (tags['barrier'] ?? '').toString();
    final hasDetour = tags.containsKey('detour');
    if (highway != 'construction' &&
        !hasDetour &&
        barrier != 'block' &&
        barrier != 'jersey_barrier') {
      return null;
    }

    final roadName =
        (tags['name'] ?? tags['ref'] ?? nearestRoad ?? 'Corridor Ahead').toString();
    final isClosure = barrier == 'block' || tags['access'] == 'no';
    final IncidentType type = isClosure
        ? IncidentType.roadClosure
        : (hasDetour || barrier == 'jersey_barrier'
            ? IncidentType.diversion
            : IncidentType.roadwork);

    final detourText = (tags['detour'] ??
            tags['note'] ??
            tags['description'] ??
            (isClosure
                ? 'Road blocked ahead · Use parallel bypass / reroute'
                : 'Follow temporary diversion signage · Keep speed under 30 km/h'))
        .toString();

    int affectedMeters = 350;
    if (affectedPolyline.length >= 2) {
      double len = 0;
      for (int i = 0; i < affectedPolyline.length - 1; i++) {
        len += SimulationService.calculateDistanceMeters(
          affectedPolyline[i],
          affectedPolyline[i + 1],
        );
      }
      if (len >= 20) affectedMeters = len.round();
    }

    return RoadIncident(
      id: 'OSM_DIV_$idStr',
      type: type,
      location: loc,
      description: '${type.label} on $roadName',
      reportedAt: now,
      confirmations: 3,
      routeProgress: routeProgress,
      roadName: roadName,
      detourInstruction: detourText,
      affectedLengthMeters: affectedMeters,
      isOfficialOsm: true,
      affectedPolyline: affectedPolyline,
    );
  }

  static bool _isSensitiveZone(Map<String, dynamic> tags) {
    final zone = '${tags['zone:maxspeed'] ?? ''} ${tags['maxspeed:type'] ?? ''} ${tags['name'] ?? ''}'
        .toLowerCase();
    return zone.contains('school') || zone.contains('hospital') || zone.contains('zone30');
  }

  static double signalFetchRadiusForZoom(double zoom) {
    if (zoom >= 15.0) return 0.045;
    if (zoom >= 13.5) return 0.075;
    if (zoom >= 12.0) return 0.130;
    if (zoom >= 10.5) return 0.210;
    return 0.300;
  }

  static final Map<String, OsmViewportSignalsSnapshot> _districtSignalCache = {};

  /// Fetches REAL OSM traffic signals across the visible swipe/scroll viewport strictly belonging
  /// to major drivable road ways & intersections, snapped onto road GeoJSON polylines.
  static Future<OsmViewportSignalsSnapshot> fetchViewportSignalsWithRoads(
    LatLng center, {
    double? zoom,
    double? radiusDeg,
    SpatialBounds? bounds,
    bool forceRefresh = false,
  }) async {
    final effectiveRadius = radiusDeg ??
        (zoom != null ? signalFetchRadiusForZoom(zoom) : 0.055);

    double s = center.latitude - effectiveRadius;
    double n = center.latitude + effectiveRadius;
    double w = center.longitude - effectiveRadius;
    double e = center.longitude + effectiveRadius;

    if (bounds != null) {
      final rawLatSpan = (bounds.neLat - bounds.swLat).abs();
      final rawLonSpan = (bounds.neLng - bounds.swLng).abs();
      final halfLat = min(0.32, max(effectiveRadius, rawLatSpan * 0.65));
      final halfLon = min(0.36, max(effectiveRadius, rawLonSpan * 0.65));
      s = center.latitude - halfLat;
      n = center.latitude + halfLat;
      w = center.longitude - halfLon;
      e = center.longitude + halfLon;
    }

    final radiusBucket = (effectiveRadius * 100).round();
    final key =
        '${(center.latitude * 40).round()}_${(center.longitude * 40).round()}_r$radiusBucket';
    if (!forceRefresh && _viewportSignalCache.containsKey(key)) {
      final cached = _viewportSignalCache[key]!;
      if (DateTime.now().difference(cached.fetchedAt).inSeconds < 90) {
        final nowEpochSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final syncedSignals = cached.signals
            .map((sig) => resyncSignalToEpoch(sig, nowEpochSec))
            .toList();
        return OsmViewportSignalsSnapshot(
          signals: syncedSignals,
          roadPolylines: cached.roadPolylines,
          geoJsonFeatureCollection: buildSignalsGeoJsonFeatureCollection(
            signals: syncedSignals,
            roadPolylines: cached.roadPolylines,
          ),
          fetchedAt: DateTime.now(),
          fetchSucceeded: cached.fetchSucceeded,
        );
      }
    }

    final ql = '[out:json][timeout:12];'
        'node["highway"="traffic_signals"]($s,$w,$n,$e)->.sigs;'
        'way(bn.sigs)["highway"~"$_majorSignalHighwayRegex"]->.sigRoads;'
        '.sigs out body 1200;'
        '.sigRoads out geom 1400;';

    final json = await _queryOverpass(ql, timeout: const Duration(seconds: 12));
    final now = DateTime.now();
    if (json == null) {
      if (_viewportSignalCache.containsKey(key)) {
        final cached = _viewportSignalCache[key]!;
        final nowEpochSec = now.millisecondsSinceEpoch ~/ 1000;
        final syncedSignals = cached.signals
            .map((sig) => resyncSignalToEpoch(sig, nowEpochSec))
            .toList();
        return OsmViewportSignalsSnapshot(
          signals: syncedSignals,
          roadPolylines: cached.roadPolylines,
          geoJsonFeatureCollection: buildSignalsGeoJsonFeatureCollection(
            signals: syncedSignals,
            roadPolylines: cached.roadPolylines,
          ),
          fetchedAt: cached.fetchedAt,
          fetchSucceeded: cached.fetchSucceeded,
        );
      }
      return OsmViewportSignalsSnapshot(
        signals: const [],
        roadPolylines: const [],
        geoJsonFeatureCollection: const {'type': 'FeatureCollection', 'features': []},
        fetchedAt: now,
        fetchSucceeded: false,
      );
    }

    final snapshot = _parseSignalsSnapshotFromElements(
      elements: (json['elements'] as List<dynamic>? ?? []),
      now: now,
    );

    if (_viewportSignalCache.length > 45) {
      _viewportSignalCache.remove(_viewportSignalCache.keys.first);
    }
    _viewportSignalCache[key] = snapshot;
    return snapshot;
  }

  /// Fetches REAL OSM traffic signals across an entire district and nearby cities
  /// (~0.28° radius / ~62km × 62km span), cached per ~22km grid tile for 5 minutes.
  static Future<OsmViewportSignalsSnapshot> fetchDistrictAndNearbySignals(
    LatLng center, {
    double districtRadiusDeg = 0.28,
    bool forceRefresh = false,
  }) async {
    final key =
        'dist_${(center.latitude * 5).round()}_${(center.longitude * 5).round()}';
    if (!forceRefresh && _districtSignalCache.containsKey(key)) {
      final cached = _districtSignalCache[key]!;
      if (DateTime.now().difference(cached.fetchedAt).inMinutes < 5) {
        final nowEpochSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final syncedSignals = cached.signals
            .map((sig) => resyncSignalToEpoch(sig, nowEpochSec))
            .toList();
        return OsmViewportSignalsSnapshot(
          signals: syncedSignals,
          roadPolylines: cached.roadPolylines,
          geoJsonFeatureCollection: buildSignalsGeoJsonFeatureCollection(
            signals: syncedSignals,
            roadPolylines: cached.roadPolylines,
          ),
          fetchedAt: DateTime.now(),
          fetchSucceeded: cached.fetchSucceeded,
        );
      }
    }

    final s = center.latitude - districtRadiusDeg;
    final n = center.latitude + districtRadiusDeg;
    final w = center.longitude - districtRadiusDeg;
    final e = center.longitude + districtRadiusDeg;

    final ql = '[out:json][timeout:14];'
        'node["highway"="traffic_signals"]($s,$w,$n,$e)->.sigs;'
        'way(bn.sigs)["highway"~"$_majorSignalHighwayRegex"]->.sigRoads;'
        '.sigs out body 1400;'
        '.sigRoads out geom 1600;';

    final json = await _queryOverpass(ql, timeout: const Duration(seconds: 15));
    final now = DateTime.now();
    if (json == null) {
      if (_districtSignalCache.containsKey(key)) {
        final cached = _districtSignalCache[key]!;
        final nowEpochSec = now.millisecondsSinceEpoch ~/ 1000;
        final syncedSignals = cached.signals
            .map((sig) => resyncSignalToEpoch(sig, nowEpochSec))
            .toList();
        return OsmViewportSignalsSnapshot(
          signals: syncedSignals,
          roadPolylines: cached.roadPolylines,
          geoJsonFeatureCollection: buildSignalsGeoJsonFeatureCollection(
            signals: syncedSignals,
            roadPolylines: cached.roadPolylines,
          ),
          fetchedAt: cached.fetchedAt,
          fetchSucceeded: cached.fetchSucceeded,
        );
      }
      return OsmViewportSignalsSnapshot(
        signals: const [],
        roadPolylines: const [],
        geoJsonFeatureCollection: const {'type': 'FeatureCollection', 'features': []},
        fetchedAt: now,
        fetchSucceeded: false,
      );
    }

    final snapshot = _parseSignalsSnapshotFromElements(
      elements: (json['elements'] as List<dynamic>? ?? []),
      now: now,
    );

    if (_districtSignalCache.length > 16) {
      _districtSignalCache.remove(_districtSignalCache.keys.first);
    }
    _districtSignalCache[key] = snapshot;
    return snapshot;
  }

  static OsmViewportSignalsSnapshot _parseSignalsSnapshotFromElements({
    required List<dynamic> elements,
    required DateTime now,
  }) {
    final nowEpochSec = now.millisecondsSinceEpoch ~/ 1000;

    final Map<int, Set<String>> nodeToRoadNames = {};
    final Map<int, Set<String>> nodeToRoadClasses = {};
    final Map<int, List<List<LatLng>>> nodeToPolylines = {};
    final List<List<LatLng>> allSignalRoadPolylines = [];
    final List<Map<String, dynamic>> signalNodes = [];

    for (final raw in elements) {
      final el = raw as Map<String, dynamic>;
      if (el['type'] == 'way') {
        final wayTags = (el['tags'] as Map<String, dynamic>?) ?? const {};
        final hwClass = (wayTags['highway'] ?? '').toString().toLowerCase();
        final roadName = (wayTags['name'] ?? wayTags['ref'] ?? '').toString().trim();
        final poly = _extractGeometryPolyline(el);
        if (poly.length >= 2) {
          allSignalRoadPolylines.add(poly);
        }
        final nodeIds = (el['nodes'] as List<dynamic>? ?? []).cast<int>();
        for (final nid in nodeIds) {
          if (roadName.isNotEmpty) {
            nodeToRoadNames.putIfAbsent(nid, () => <String>{}).add(roadName);
          }
          if (hwClass.isNotEmpty) {
            nodeToRoadClasses.putIfAbsent(nid, () => <String>{}).add(hwClass);
          }
          if (poly.length >= 2) {
            nodeToPolylines.putIfAbsent(nid, () => <List<LatLng>>[]).add(poly);
          }
        }
      } else if (el['type'] == 'node') {
        signalNodes.add(el);
      }
    }

    // O(N) spatial grid deduplication (cell ~55m) for district-scale signal lists
    final Map<(int, int), List<TrafficSignalNode>> grid = {};
    final List<TrafficSignalNode> result = [];

    for (final el in signalNodes) {
      final lat = (el['lat'] as num?)?.toDouble();
      final lon = (el['lon'] as num?)?.toDouble();
      if (lat == null || lon == null) continue;
      final tags = (el['tags'] as Map<String, dynamic>?) ?? const {};
      if (_isPedestrianOnlySignal(tags)) continue;

      final nid = el['id'] as int;
      final connectedWays = nodeToPolylines[nid] ?? const <List<LatLng>>[];
      final hwClass = _pickMajorRoadClass(nodeToRoadClasses[nid] ?? const {});
      final roadNames = (nodeToRoadNames[nid]?.toList() ?? const <String>[]);

      // Reject interior residential/colony nodes; signals must lie on major arterial roads
      if (connectedWays.isEmpty || hwClass == null) continue;

      final rawLoc = LatLng(lat, lon);
      final snap = snapPointToRoadPolylines(
        connectedWays,
        rawLoc,
        maxDistanceMeters: 22.0,
      );
      if (snap == null) continue;
      final snappedLoc = snap.snappedPoint;

      final gx = (snappedLoc.latitude * 2000).floor();
      final gy = (snappedLoc.longitude * 2000).floor();
      bool tooClose = false;
      for (int dx = -1; dx <= 1 && !tooClose; dx++) {
        for (int dy = -1; dy <= 1 && !tooClose; dy++) {
          final cell = grid[(gx + dx, gy + dy)];
          if (cell == null) continue;
          for (final existing in cell) {
            if (SimulationService.calculateDistanceMeters(existing.location, snappedLoc) < 25) {
              tooClose = true;
              break;
            }
          }
        }
      }
      if (tooClose) continue;

      final intersectionLabel = roadNames.length >= 2
          ? '${roadNames[0]} × ${roadNames[1]}'
          : (roadNames.isNotEmpty ? '${roadNames.first} Signal' : null);

      final corridorSlice = _extractLocalRoadSlice(snap.roadPolyline, snappedLoc, 85.0);
      final effectivePoly = corridorSlice.length >= 2 ? corridorSlice : snap.roadPolyline;

      final sigNode = _buildDeterministicSignal(
        id: 'OSM_VP_$nid',
        location: snappedLoc,
        tags: tags,
        nearestStepName: intersectionLabel,
        highwayClass: hwClass,
        routeProgress: 0.0,
        nowEpochSec: nowEpochSec,
        roadPolyline: effectivePoly,
        intersectionPolylines: connectedWays,
      );
      result.add(sigNode);
      grid.putIfAbsent((gx, gy), () => <TrafficSignalNode>[]).add(sigNode);
    }

    final geoJson = buildSignalsGeoJsonFeatureCollection(
      signals: result,
      roadPolylines: allSignalRoadPolylines,
    );

    return OsmViewportSignalsSnapshot(
      signals: result,
      roadPolylines: allSignalRoadPolylines,
      geoJsonFeatureCollection: geoJson,
      fetchedAt: now,
    );
  }

  /// Builds an RFC-7946 GeoJSON FeatureCollection combining road corridor LineStrings,
  /// junction stop-zone Polygons, and live TrafficSignalNode Points.
  static Map<String, dynamic> buildSignalsGeoJsonFeatureCollection({
    required List<TrafficSignalNode> signals,
    List<List<LatLng>> roadPolylines = const [],
  }) {
    return {
      'type': 'FeatureCollection',
      'features': [
        for (final poly in roadPolylines)
          if (poly.length >= 2)
            {
              'type': 'Feature',
              'properties': {'feature_type': 'signal_corridor'},
              'geometry': {
                'type': 'LineString',
                'coordinates': poly.map((p) => [p.longitude, p.latitude]).toList(),
              },
            },
        for (final sig in signals) ...sig.toGeoJsonPolydataFeatures(),
      ],
    };
  }

  /// Backward-compatible wrapper returning snapped real road traffic signals around [center].
  static Future<List<TrafficSignalNode>> fetchViewportTrafficSignals(
    LatLng center, {
    double radiusDeg = 0.018,
    bool forceRefresh = false,
  }) async {
    final snapshot = await fetchViewportSignalsWithRoads(
      center,
      radiusDeg: radiusDeg,
      forceRefresh: forceRefresh,
    );
    return snapshot.signals;
  }

  /// Fetches surrounding major OSM road geometry & computes Google Maps-style live traffic flow
  /// bands (Free Flow, Moderate, Heavy, Gridlock) with explicit [fetchSucceeded] status.
  static Future<OsmViewportTrafficSnapshot> fetchViewportTrafficFlowsSnapshot(
    LatLng center, {
    double spanDeg = 0.020,
    bool forceRefresh = false,
  }) async {
    final key =
        '${(center.latitude * 100).round()}_${(center.longitude * 100).round()}';
    if (!forceRefresh && _viewportTrafficCache.containsKey(key)) {
      final cached = _viewportTrafficCache[key]!;
      if (DateTime.now().difference(cached.fetchedAt).inSeconds < 60) {
        return OsmViewportTrafficSnapshot(
          flows: cached.flows,
          fetchedAt: cached.fetchedAt,
          fetchSucceeded: true,
        );
      }
    }

    final s = center.latitude - spanDeg;
    final n = center.latitude + spanDeg;
    final w = center.longitude - spanDeg;
    final e = center.longitude + spanDeg;

    final ql = '[out:json][timeout:7];'
        'way["highway"~"^(motorway|trunk|primary|secondary|tertiary|construction)\$"]($s,$w,$n,$e);'
        'out geom 95;';
    final json = await _queryOverpass(ql);
    final now = DateTime.now();
    if (json == null) {
      if (_viewportTrafficCache.containsKey(key)) {
        final cached = _viewportTrafficCache[key]!;
        return OsmViewportTrafficSnapshot(
          flows: cached.flows,
          fetchedAt: cached.fetchedAt,
          fetchSucceeded: true,
        );
      }
      return OsmViewportTrafficSnapshot(
        flows: const [],
        fetchedAt: now,
        fetchSucceeded: false,
      );
    }

    final elements = (json['elements'] as List<dynamic>? ?? []);
    final hour = now.hour;
    final bool isPeakHour =
        (hour >= 8 && hour <= 11) || (hour >= 17 && hour <= 21);
    final bool isNightLow = hour >= 23 || hour <= 5;
    final int timeSlot = now.millisecondsSinceEpoch ~/ (180 * 1000);

    final List<TrafficRoadFlow> flows = [];
    for (final raw in elements) {
      final way = raw as Map<String, dynamic>;
      if (way['type'] != 'way') continue;
      final pts = _extractGeometryPolyline(way);
      if (pts.length < 2) continue;

      final tags = (way['tags'] as Map<String, dynamic>?) ?? const {};
      final hw = (tags['highway'] ?? 'primary').toString();
      final roadName =
          (tags['name'] ?? tags['ref'] ?? hw.toUpperCase()).toString();
      final freeFlow = parseOsmMaxSpeedKmH(tags['maxspeed']?.toString()) ??
          switch (hw) {
            'motorway' => 90,
            'trunk' => 70,
            'primary' => 55,
            'secondary' => 45,
            _ => 35,
          };

      final wayId = way['id'] as int;
      final hash = (wayId ^ (timeSlot * 31)).abs();

      late CongestionLevel level;
      late int currentSpeed;

      if (hw == 'construction' || tags.containsKey('detour')) {
        level = CongestionLevel.gridlock;
        currentSpeed = max(8, (freeFlow * 0.22).round());
      } else {
        final roll = hash % 100;
        final heavyCutoff = isPeakHour ? 22 : (isNightLow ? 3 : 11);
        final modCutoff = isPeakHour ? 52 : (isNightLow ? 12 : 30);

        if (roll < 4 && isPeakHour && hw != 'motorway') {
          level = CongestionLevel.gridlock;
          currentSpeed = max(9, (freeFlow * 0.24).round());
        } else if (roll < heavyCutoff) {
          level = CongestionLevel.heavy;
          currentSpeed = max(14, (freeFlow * 0.36).round());
        } else if (roll < modCutoff) {
          level = CongestionLevel.moderate;
          currentSpeed = max(22, (freeFlow * 0.60).round());
        } else {
          level = CongestionLevel.freeFlow;
          currentSpeed = max(28, (freeFlow * 0.88).round());
        }
      }

      flows.add(
        TrafficRoadFlow(
          id: 'TF_$wayId',
          roadName: roadName,
          points: pts,
          congestion: level,
          currentSpeedKmH: currentSpeed,
          freeFlowSpeedKmH: freeFlow,
          updatedAt: now,
        ),
      );
    }

    if (_viewportTrafficCache.length > 35) {
      _viewportTrafficCache.remove(_viewportTrafficCache.keys.first);
    }
    _viewportTrafficCache[key] = (flows: flows, fetchedAt: now);
    return OsmViewportTrafficSnapshot(
      flows: flows,
      fetchedAt: now,
      fetchSucceeded: true,
    );
  }

  /// Backward-compatible wrapper returning live traffic flow polylines.
  static Future<List<TrafficRoadFlow>> fetchViewportTrafficFlows(
    LatLng center, {
    double spanDeg = 0.020,
    bool forceRefresh = false,
  }) async {
    final snapshot = await fetchViewportTrafficFlowsSnapshot(
      center,
      spanDeg: spanDeg,
      forceRefresh: forceRefresh,
    );
    return snapshot.flows;
  }

  /// Fetches REAL OSM POIs (nodes, ways, and polygon relations) around [center]
  /// using radius + optional wide viewport bounds, returning centroids and Polygon footprints.
  static Future<List<PoiMarker>> fetchNearbyPois(
    LatLng center,
    PoiCategory category, {
    int radiusMeters = 5000,
    ({double swLat, double swLng, double neLat, double neLng})? bounds,
    bool strictBoundsOnly = false,
    bool Function()? isCancelled,
  }) async {
    final effectiveRadius = switch (category) {
      PoiCategory.gasStation => max(radiusMeters, 15000),
      PoiCategory.chargingStation => max(radiusMeters, 10000),
      PoiCategory.hospital => max(radiusMeters, 15000),
      PoiCategory.transitHub => max(radiusMeters, 8000),
      PoiCategory.attraction => max(radiusMeters, 9000),
      _ => radiusMeters,
    };

    final lat = center.latitude.toStringAsFixed(4);
    final lon = center.longitude.toStringAsFixed(4);

    // When strictBoundsOnly is true ("Search this area"), query the exact visible
    // viewport bounding box; otherwise use radius unless viewport is even wider.
    bool useBoundsFilter = strictBoundsOnly && bounds != null;
    if (!useBoundsFilter && bounds != null) {
      final diagMeters = SimulationService.calculateDistanceMeters(
        LatLng(bounds.swLat, bounds.swLng),
        LatLng(bounds.neLat, bounds.neLng),
      );
      useBoundsFilter = diagMeters > effectiveRadius * 1.4 && diagMeters < 80000;
    }

    final String areaFilter = useBoundsFilter
        ? '(${bounds!.swLat.toStringAsFixed(4)},${bounds.swLng.toStringAsFixed(4)},'
            '${bounds.neLat.toStringAsFixed(4)},${bounds.neLng.toStringAsFixed(4)})'
        : '(around:$effectiveRadius,$lat,$lon)';

    final String ql = switch (category) {
      PoiCategory.chargingStation =>
        '[out:json][timeout:6];('
            'nwr["amenity"="charging_station"]$areaFilter;'
            'nwr["man_made"="charge_point"]$areaFilter;'
            'nwr["fuel:electricity"="yes"]$areaFilter;'
            ');out center geom 60;',
      PoiCategory.gasStation =>
        '[out:json][timeout:8];('
            'nwr["amenity"="fuel"]$areaFilter;'
            'nwr["fuel:cng"="yes"]$areaFilter;'
            'nwr["fuel:lpg"="yes"]$areaFilter;'
            'nwr["amenity"="charging_station"]$areaFilter;'
            'nwr["man_made"="charge_point"]$areaFilter;'
            'nwr["fuel:electricity"="yes"]$areaFilter;'
            ');out center geom 120;',
      PoiCategory.parking =>
        '[out:json][timeout:6];('
            'nwr["amenity"~"^(parking|parking_space|motorcycle_parking)\$"]$areaFilter;'
            'nwr["building"="parking"]$areaFilter;'
            ');out center geom 45;',
      PoiCategory.restaurant =>
        '[out:json][timeout:6];('
            'nwr["amenity"~"^(restaurant|cafe|fast_food|food_court|bakery|ice_cream)\$"]$areaFilter;'
            'nwr["shop"~"^(bakery|coffee|confectionery)\$"]$areaFilter;'
            ');out center geom 45;',
      PoiCategory.hospital =>
        '[out:json][timeout:8];('
            'nwr["amenity"~"^(hospital|clinic|doctors|pharmacy|dentist|nursing_home)\$"]$areaFilter;'
            'nwr["social_facility"="nursing_home"]$areaFilter;'
            'nwr["healthcare"]$areaFilter;'
            'nwr["building"="hospital"]$areaFilter;'
            ');out center geom 120;',
      PoiCategory.transitHub =>
        '[out:json][timeout:6];('
            'nwr["railway"~"^(station|halt|subway_entrance|tram_stop)\$"]$areaFilter;'
            'nwr["station"~"^(subway|light_rail|monorail)\$"]$areaFilter;'
            'nwr["amenity"~"^(bus_station|ferry_terminal)\$"]$areaFilter;'
            'nwr["public_transport"="station"]$areaFilter;'
            ');out center geom 45;',
      PoiCategory.attraction =>
        '[out:json][timeout:6];('
            'nwr["tourism"~"^(attraction|museum|monument|viewpoint|gallery|theme_park|zoo)\$"]$areaFilter;'
            'nwr["historic"~"^(monument|memorial|fort|castle|ruins|temple)\$"]$areaFilter;'
            'nwr["leisure"~"^(park|garden|water_park|stadium)\$"]["name"]$areaFilter;'
            ');out center geom 45;',
      PoiCategory.restArea =>
        '[out:json][timeout:6];nwr["amenity"~"^(rest_area|cafe)\$"]$areaFilter;out center geom 45;',
      PoiCategory.trafficSignal =>
        '[out:json][timeout:6];node["highway"="traffic_signals"]$areaFilter;out center 45;',
      PoiCategory.speedCamera =>
        '[out:json][timeout:6];node["highway"="speed_camera"]$areaFilter;out center 45;',
    };

    final json = await _queryOverpass(ql, isCancelled: isCancelled);
    if (json == null || isCancelled?.call() == true) return const [];

    final elements = (json['elements'] as List<dynamic>? ?? []);
    final List<PoiMarker> list = [];
    for (final raw in elements) {
      final el = raw as Map<String, dynamic>;
      final polygon = _extractOverpassPolygon(el);
      final c = el['center'] as Map<String, dynamic>?;
      double? elLat = ((el['lat'] ?? c?['lat']) as num?)?.toDouble();
      double? elLon = ((el['lon'] ?? c?['lon']) as num?)?.toDouble();
      if ((elLat == null || elLon == null) && polygon.isNotEmpty) {
        elLat = polygon.map((p) => p.latitude).reduce((a, b) => a + b) / polygon.length;
        elLon = polygon.map((p) => p.longitude).reduce((a, b) => a + b) / polygon.length;
      }
      if (elLat == null || elLon == null) continue;
      final loc = LatLng(elLat, elLon);
      final tags = (el['tags'] as Map<String, dynamic>?) ?? const {};
      final poi = _poiFromOsmTags(
        '${el['id']}',
        loc,
        tags,
        overrideCategory: category,
        polygonPoints: polygon,
        osmType: el['type']?.toString(),
      );
      if (poi != null &&
          !list.any((p) => SimulationService.calculateDistanceMeters(p.location, loc) < 25)) {
        list.add(poi);
      }
    }
    list.sort(
      (a, b) => SimulationService.calculateDistanceMeters(center, a.location).compareTo(
        SimulationService.calculateDistanceMeters(center, b.location),
      ),
    );
    return list;
  }

  static List<LatLng> _extractOverpassPolygon(Map<String, dynamic> el) {
    final geom = el['geometry'] as List<dynamic>?;
    if (geom != null && geom.length >= 3) {
      return geom
          .map((pt) {
            final m = pt as Map<String, dynamic>;
            final la = (m['lat'] as num?)?.toDouble();
            final lo = (m['lon'] as num?)?.toDouble();
            return (la != null && lo != null) ? LatLng(la, lo) : null;
          })
          .whereType<LatLng>()
          .toList();
    }
    final members = el['members'] as List<dynamic>?;
    if (members != null) {
      for (final m in members) {
        final member = m as Map<String, dynamic>;
        if (member['role'] == 'outer' && member['geometry'] is List) {
          final pts = (member['geometry'] as List<dynamic>)
              .map((pt) {
                final pm = pt as Map<String, dynamic>;
                final la = (pm['lat'] as num?)?.toDouble();
                final lo = (pm['lon'] as num?)?.toDouble();
                return (la != null && lo != null) ? LatLng(la, lo) : null;
              })
              .whereType<LatLng>()
              .toList();
          if (pts.length >= 3) return pts;
        }
      }
    }
    return const [];
  }

  /// Fetches nearest Metro, Rail, Tram & Bus Interchange stations around [center].
  static Future<List<PoiMarker>> fetchNearbyTransitStations(
    LatLng center, {
    int radiusMeters = 5500,
  }) async {
    return fetchNearbyPois(
      center,
      PoiCategory.transitHub,
      radiusMeters: radiusMeters,
    );
  }

  static ({String filter, String label, int radius})? _matchPureCategoryQuery(String cleanLower) {
    const pureCategoryMap = <Set<String>, ({String filter, String label, int radius})>{
      {'petrol', 'petrol pump', 'petrol station', 'fuel', 'fuel station', 'gas', 'gas station', 'diesel'}:
          (filter: '["amenity"="fuel"]', label: 'Fuel Station', radius: 6000),
      {'ev', 'ev charging', 'ev charger', 'ev station', 'charging station', 'charging'}:
          (filter: '["amenity"="charging_station"]', label: 'EV Charging', radius: 12000),
      {'cafe', 'cafes', 'coffee', 'coffee shop', 'tea', 'chai'}:
          (filter: '["amenity"="cafe"]', label: 'Cafe', radius: 6000),
      {'restaurant', 'restaurants', 'food', 'dining', 'dhaba', 'eatery'}:
          (filter: '["amenity"~"^(restaurant|cafe|fast_food)\$"]', label: 'Restaurant', radius: 6000),
      {'hospital', 'hospitals', 'clinic', 'clinics', 'doctor', 'doctors'}:
          (filter: '["amenity"~"^(hospital|clinic|doctors)\$"]', label: 'Hospital', radius: 8000),
      {'pharmacy', 'chemist', 'medical', 'medical store'}:
          (filter: '["amenity"="pharmacy"]', label: 'Pharmacy', radius: 6000),
      {'atm', 'atms', 'bank', 'banks'}:
          (filter: '["amenity"~"^(atm|bank)\$"]', label: 'ATM / Bank', radius: 5000),
      {'hotel', 'hotels', 'stay', 'lodge'}:
          (filter: '["tourism"~"^(hotel|guest_house)\$"]', label: 'Hotel', radius: 8000),
      {'metro', 'metro station', 'subway', 'train station', 'railway station'}:
          (filter: '["railway"~"^(station|subway_entrance)\$"]', label: 'Transit Station', radius: 8000),
      {'mall', 'malls', 'shopping mall', 'shopping'}:
          (filter: '["shop"="mall"]', label: 'Shopping Mall', radius: 9000),
      {'parking', 'car parking', 'parking lot'}:
          (filter: '["amenity"="parking"]', label: 'Parking', radius: 6000),
      {'attraction', 'attractions', 'tourist', 'sightseeing', 'landmark', 'landmarks', 'museum', 'park', 'spots', 'local spots'}:
          (filter: '["tourism"~"^(attraction|museum|monument|viewpoint)\$"]', label: 'Local Attraction', radius: 9000),
    };

    for (final entry in pureCategoryMap.entries) {
      if (entry.key.contains(cleanLower)) {
        return entry.value;
      }
    }
    return null;
  }

  /// Searches OSM locally around [center] for any company, cafe, shop, office, address, or named spot,
  /// plus Google Maps-style pure category keyword lookup ("petrol", "cafe", "hospital", "atm", etc.).
  static Future<List<Map<String, dynamic>>> fetchKeywordAndNamedPlaces(
    String query,
    LatLng center,
  ) async {
    final lower = query.trim().toLowerCase();
    if (lower.length < 2) return const [];

    final lat = center.latitude.toStringAsFixed(4);
    final lon = center.longitude.toStringAsFixed(4);

    final cleanTerm = lower
        .replaceAll(RegExp(r'\b(near me|nearby|around me|closest|nearest)\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r'["\\]'), '');

    if (cleanTerm.length < 2) return const [];

    final pureCategory = _matchPureCategoryQuery(cleanTerm);
    String defaultLabel = pureCategory?.label ?? 'Business / Spot';

    final tokens = cleanTerm
        .split(RegExp(r'[\s,]+'))
        .map((t) => t.trim())
        .where((t) => t.length >= 2)
        .toList();

    final String ql;
    if (pureCategory != null) {
      ql =
          '[out:json][timeout:6];nwr${pureCategory.filter}(around:${pureCategory.radius},$lat,$lon);out center 25;';
    } else {
      // Pick the most distinctive token for fast Overpass indexing so multi-word queries
      // like "TCS Sector 62 Noida" or "Unknown cafe Bamheta" or "Gali No 3 Girdharpur" match reliably!
      const stopWords = {
        'the', 'and', 'for', 'near', 'road', 'rd', 'street', 'st', 'lane', 'gali',
        'marg', 'avenue', 'ave', 'block', 'phase', 'sector', 'plot', 'house',
        'cafe', 'coffee', 'restaurant', 'hotel', 'hospital', 'clinic', 'mall',
        'office', 'company', 'pvt', 'ltd', 'limited', 'inc', 'store', 'shop',
        'outlet', 'branch', 'india', 'new', 'nagar', 'vihar', 'colony', 'enclave',
      };
      final distinctiveTokens = tokens.where((t) => !stopWords.contains(t)).toList()
        ..sort((a, b) => b.length.compareTo(a.length));
      final anchorToken = distinctiveTokens.isNotEmpty
          ? distinctiveTokens.first
          : (tokens.isNotEmpty
              ? (List<String>.from(tokens)..sort((a, b) => b.length.compareTo(a.length))).first
              : cleanTerm);

      // Escape regex metacharacters safely for Overpass POSIX ERE
      final safeAnchor = anchorToken
          .replaceAll(RegExp(r'([.\\^$|?*+()\[\]{}/-])'), r'\$1');
      final looksLikeAddress = RegExp(
        r'\d|\b(sector|block|phase|road|rd|street|st|marg|lane|gali|avenue|ave|nagar|vihar|enclave|colony|chowk|plot)\b',
      ).hasMatch(cleanTerm);

      if (looksLikeAddress) {
        ql = '[out:json][timeout:6];('
            'nw["name"~"$safeAnchor",i](around:9000,$lat,$lon);'
            'nw["addr:street"~"$safeAnchor",i](around:9000,$lat,$lon);'
            'nw["addr:suburb"~"$safeAnchor",i](around:9000,$lat,$lon);'
            'nw["addr:housename"~"$safeAnchor",i](around:9000,$lat,$lon);'
            'nw["addr:full"~"$safeAnchor",i](around:9000,$lat,$lon);'
            ');out center 35;';
        defaultLabel = 'Address / Spot';
      } else {
        ql = '[out:json][timeout:6];('
            'nw["name"~"$safeAnchor",i](around:11000,$lat,$lon);'
            'nw["brand"~"$safeAnchor",i](around:11000,$lat,$lon);'
            'nw["operator"~"$safeAnchor",i](around:11000,$lat,$lon);'
            'nw["office"]["name"~"$safeAnchor",i](around:11000,$lat,$lon);'
            'nw["company"]["name"~"$safeAnchor",i](around:11000,$lat,$lon);'
            'nw["shop"]["name"~"$safeAnchor",i](around:11000,$lat,$lon);'
            ');out center 35;';
      }
    }

    final json = await _queryOverpass(ql);
    if (json == null) return const [];

    final elements = (json['elements'] as List<dynamic>? ?? []);
    final List<({Map<String, dynamic> item, int score})> scored = [];

    for (final raw in elements) {
      final el = raw as Map<String, dynamic>;
      final c = el['center'] as Map<String, dynamic>?;
      final elLat = ((el['lat'] ?? c?['lat']) as num?)?.toDouble();
      final elLon = ((el['lon'] ?? c?['lon']) as num?)?.toDouble();
      if (elLat == null || elLon == null) continue;
      final tags = (el['tags'] as Map<String, dynamic>?) ?? const {};
      final title = (tags['name'] ??
              tags['brand'] ??
              tags['operator'] ??
              tags['addr:housename'] ??
              tags['addr:street'] ??
              defaultLabel)
          .toString()
          .trim();

      final houseStreet = [
        tags['addr:housenumber']?.toString(),
        tags['addr:street']?.toString(),
      ].where((p) => p != null && p.trim().isNotEmpty).join(' ').trim();

      final addrParts = [
        if (houseStreet.isNotEmpty) houseStreet,
        tags['addr:suburb']?.toString() ?? tags['addr:place']?.toString(),
        tags['addr:city']?.toString() ?? tags['addr:district']?.toString(),
        tags['addr:state']?.toString(),
        tags['addr:postcode']?.toString(),
      ].where((p) => p != null && p.trim().isNotEmpty).toSet().toList();

      final rawCat = [
        tags['office'],
        tags['company'],
        tags['amenity'],
        tags['shop'],
        tags['tourism'],
        tags['leisure'],
        tags['highway'],
        tags['building'],
      ].map((v) => v?.toString().trim() ?? '').firstWhere(
            (v) => v.isNotEmpty && v != 'yes',
            orElse: () => tags['office'] != null
                ? 'Company / Office'
                : (tags['shop'] != null ? 'Shop' : defaultLabel),
          );
      final catLabel = rawCat.replaceAll('_', ' ');

      final fullAddr = tags['addr:full']?.toString() ??
          (addrParts.isNotEmpty ? addrParts.join(', ') : null);
      final searchable =
          '$title ${tags['brand'] ?? ''} ${tags['operator'] ?? ''} ${fullAddr ?? ''} $catLabel'
              .toLowerCase();

      // Score multi-token relevance so multi-word queries prioritize exact matches
      int tokenMatches = 0;
      for (final tok in tokens) {
        if (searchable.contains(tok)) tokenMatches++;
      }
      if (pureCategory == null && tokens.length > 1 && tokenMatches == 0) {
        continue;
      }

      scored.add((
        score: tokenMatches * 10 + (title.toLowerCase().contains(cleanTerm) ? 25 : 0),
        item: {
          'id': 'OSM_KW_${el['id']}',
          'title': title.isNotEmpty ? title : defaultLabel,
          'subtitle': addrParts.isNotEmpty
              ? addrParts.join(', ')
              : (tags['addr:full']?.toString() ?? '$catLabel · Nearby'),
          'fullAddress': fullAddr,
          'location': LatLng(elLat, elLon),
          'categoryLabel': catLabel.isNotEmpty ? catLabel : defaultLabel,
          'phone': (tags['phone'] ?? tags['contact:phone'] ?? tags['contact:mobile'] ?? tags['mobile'])
              ?.toString(),
          'website': (tags['website'] ?? tags['contact:website'] ?? tags['url'])?.toString(),
          'email': (tags['email'] ?? tags['contact:email'])?.toString(),
          'operatorName': (tags['operator'] ?? tags['brand'])?.toString(),
          'openingHours': tags['opening_hours']?.toString(),
        },
      ));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(25).map((e) => e.item).toList();
  }

  static double buildingFetchSpanForZoom(double zoom) {
    if (zoom >= 16.0) return 0.012;
    if (zoom >= 15.0) return 0.018;
    return 0.028;
  }

  /// Fetches REAL OSM 3D building footprints across the entire visible map viewport
  /// with explicit [fetchSucceeded] status.
  static Future<OsmViewportBuildingsSnapshot> fetch3DBuildingsSnapshot(
    LatLng center, {
    double? zoom,
    SpatialBounds? bounds,
    double? spanDeg,
    bool forceRefresh = false,
  }) async {
    final effectiveSpan =
        spanDeg ?? (zoom != null ? buildingFetchSpanForZoom(zoom) : 0.018);

    double s = center.latitude - effectiveSpan;
    double n = center.latitude + effectiveSpan;
    double w = center.longitude - effectiveSpan;
    double e = center.longitude + effectiveSpan;

    if (bounds != null) {
      final rawLatSpan = (bounds.neLat - bounds.swLat).abs();
      final rawLonSpan = (bounds.neLng - bounds.swLng).abs();
      final halfLat = min(0.036, max(effectiveSpan, rawLatSpan * 0.58));
      final halfLon = min(0.042, max(effectiveSpan, rawLonSpan * 0.58));
      s = center.latitude - halfLat;
      n = center.latitude + halfLat;
      w = center.longitude - halfLon;
      e = center.longitude + halfLon;
    }

    final spanBucket = (effectiveSpan * 1000).round();
    final key =
        '${(center.latitude * 120).round()}_${(center.longitude * 120).round()}_s$spanBucket';
    if (!forceRefresh && _buildingCache.containsKey(key)) {
      return OsmViewportBuildingsSnapshot(
        buildings: _buildingCache[key]!,
        fetchedAt: DateTime.now(),
        fetchSucceeded: true,
      );
    }

    final ql =
        '[out:json][timeout:12];way["building"]($s,$w,$n,$e);out geom 1400;';
    final json = await _queryOverpass(ql, timeout: const Duration(seconds: 12));
    final now = DateTime.now();
    if (json == null) {
      if (_buildingCache.containsKey(key)) {
        return OsmViewportBuildingsSnapshot(
          buildings: _buildingCache[key]!,
          fetchedAt: now,
          fetchSucceeded: true,
        );
      }
      return OsmViewportBuildingsSnapshot(
        buildings: const [],
        fetchedAt: now,
        fetchSucceeded: false,
      );
    }

    final elements = (json['elements'] as List<dynamic>? ?? []);
    final List<Building3DFootprint> buildings = [];
    for (final raw in elements) {
      final way = raw as Map<String, dynamic>;
      if (way['type'] != 'way') continue;
      final rawPoly = _extractGeometryPolyline(way);
      if (rawPoly.length < 3) continue;
      final poly = rawPoly.length > 3 && rawPoly.first == rawPoly.last
          ? rawPoly.sublist(0, rawPoly.length - 1)
          : rawPoly;
      if (poly.length < 3) continue;

      final tags = (way['tags'] as Map<String, dynamic>?) ?? const {};
      double heightM = 14.0;
      if (tags['height'] != null) {
        final hParsed = double.tryParse(
          tags['height'].toString().replaceAll(RegExp(r'[^0-9.]'), ''),
        );
        if (hParsed != null) heightM = hParsed.clamp(6.0, 180.0);
      } else if (tags['building:levels'] != null) {
        final levels = double.tryParse(tags['building:levels'].toString());
        if (levels != null) heightM = (levels * 3.6).clamp(6.0, 160.0);
      } else {
        heightM = 11.0 + ((way['id'] as int) % 8) * 4.5;
      }

      final rawBldg = tags['building']?.toString() ?? 'yes';
      final enrichedKind = (rawBldg != 'yes' && rawBldg.isNotEmpty)
          ? rawBldg
          : (tags['amenity'] ??
                  tags['office'] ??
                  tags['shop'] ??
                  tags['railway'] ??
                  rawBldg)
              .toString();

      buildings.add(
        Building3DFootprint(
          id: 'B_${way['id']}',
          polygon: poly,
          heightMeters: heightM,
          name: tags['name']?.toString(),
          kind: enrichedKind,
        ),
      );
    }

    if (_buildingCache.length > 60) {
      _buildingCache.remove(_buildingCache.keys.first);
    }
    _buildingCache[key] = buildings;
    return OsmViewportBuildingsSnapshot(
      buildings: buildings,
      fetchedAt: now,
      fetchSucceeded: true,
    );
  }

  static Color _resolveTransitLineColor(Map<String, dynamic> tags, TransitLineType type) {
    final rawColor = (tags['colour'] ?? tags['color'] ?? '').toString().toLowerCase().trim();
    final name = '${tags['name'] ?? ''} ${tags['ref'] ?? ''} ${tags['network'] ?? ''}'
        .toLowerCase();
    final combined = '$rawColor $name';

    if (rawColor.startsWith('#') && rawColor.length == 7) {
      final parsed = int.tryParse(rawColor.substring(1), radix: 16);
      if (parsed != null) return Color(0xFF000000 | parsed);
    }
    if (combined.contains('blue')) return const Color(0xFF3B82F6);
    if (combined.contains('yellow')) return const Color(0xFFFACC15);
    if (combined.contains('red')) return const Color(0xFFEF4444);
    if (combined.contains('green')) return const Color(0xFF10B981);
    if (combined.contains('magenta')) return const Color(0xFFEC4899);
    if (combined.contains('pink')) return const Color(0xFFF472B6);
    if (combined.contains('violet') || combined.contains('purple')) return const Color(0xFFA855F7);
    if (combined.contains('aqua') || combined.contains('cyan')) return const Color(0xFF06B6D4);
    if (combined.contains('orange') || combined.contains('airport')) return const Color(0xFFF97316);
    if (combined.contains('rapid') || combined.contains('rrts') || combined.contains('namo')) {
      return const Color(0xFF22D3EE);
    }
    return switch (type) {
      TransitLineType.metro => const Color(0xFF3B82F6),
      TransitLineType.lightRail => const Color(0xFF06B6D4),
      TransitLineType.train => const Color(0xFF10B981),
      _ => const Color(0xFF38BDF8),
    };
  }

  /// Fetches REAL OSM Metro, Subway, Light Rail, and Railway network tracks + stations
  /// across the visible map viewport for Transit Mode.
  static Future<OsmViewportTransitSnapshot> fetchViewportTransitNetwork(
    LatLng center, {
    SpatialBounds? bounds,
    double radiusDeg = 0.065,
    bool forceRefresh = false,
  }) async {
    double halfLat = radiusDeg;
    double halfLon = radiusDeg;
    if (bounds != null) {
      halfLat = min(0.18, max(radiusDeg, (bounds.neLat - bounds.swLat).abs() * 0.65));
      halfLon = min(0.20, max(radiusDeg, (bounds.neLng - bounds.swLng).abs() * 0.65));
    }

    final key =
        'tr_${(center.latitude * 30).round()}_${(center.longitude * 30).round()}_${(halfLat * 100).round()}';
    if (!forceRefresh && _transitNetworkCache.containsKey(key)) {
      final cached = _transitNetworkCache[key]!;
      if (DateTime.now().difference(cached.fetchedAt).inMinutes < 4) {
        return cached;
      }
    }

    final s = center.latitude - halfLat;
    final n = center.latitude + halfLat;
    final w = center.longitude - halfLon;
    final e = center.longitude + halfLon;

    final ql = '[out:json][timeout:10];('
        'way["railway"~"^(subway|light_rail|rail|monorail|tram)\$"]($s,$w,$n,$e);'
        'node["railway"~"^(station|halt|tram_stop)\$"]($s,$w,$n,$e);'
        'node["station"="subway"]($s,$w,$n,$e);'
        ');out geom 500;';

    final json = await _queryOverpass(ql, timeout: const Duration(seconds: 10));
    final now = DateTime.now();
    if (json == null) {
      if (_transitNetworkCache.containsKey(key)) {
        return _transitNetworkCache[key]!;
      }
      return OsmViewportTransitSnapshot(
        lines: const [],
        stations: const [],
        fetchedAt: now,
        fetchSucceeded: false,
      );
    }

    final elements = (json['elements'] as List<dynamic>? ?? []);
    final List<TransitNetworkLine> lines = [];
    final List<PoiMarker> stations = [];

    for (final raw in elements) {
      final el = raw as Map<String, dynamic>;
      final tags = (el['tags'] as Map<String, dynamic>?) ?? const {};
      if (el['type'] == 'way') {
        final poly = _extractGeometryPolyline(el);
        if (poly.length < 2) continue;
        final rw = (tags['railway'] ?? '').toString().toLowerCase();
        final TransitLineType tType = rw == 'subway'
            ? TransitLineType.metro
            : (rw == 'light_rail' || rw == 'monorail' || rw == 'tram'
                ? TransitLineType.lightRail
                : TransitLineType.train);
        final lineName = (tags['name'] ?? tags['operator'] ?? tType.label).toString();
        final code = (tags['ref'] ??
                (tType == TransitLineType.metro
                    ? 'M'
                    : (tType == TransitLineType.lightRail ? 'LR' : 'RAIL')))
            .toString();
        lines.add(
          TransitNetworkLine(
            id: 'TR_WAY_${el['id']}',
            name: lineName,
            code: code,
            color: _resolveTransitLineColor(tags, tType),
            type: tType,
            polyline: poly,
          ),
        );
      } else if (el['type'] == 'node') {
        final lat = (el['lat'] as num?)?.toDouble();
        final lon = (el['lon'] as num?)?.toDouble();
        if (lat == null || lon == null) continue;
        final title = (tags['name'] ?? tags['operator'] ?? '').toString().trim();
        if (title.isEmpty) continue;
        final loc = LatLng(lat, lon);
        if (stations.any(
          (s) => SimulationService.calculateDistanceMeters(s.location, loc) < 120,
        )) {
          continue;
        }
        final isSubway = tags['station'] == 'subway' || tags['subway'] == 'yes';
        final color = _resolveTransitLineColor(
          tags,
          isSubway ? TransitLineType.metro : TransitLineType.train,
        );
        final departures = TransitAndRideService.buildLiveDepartures(
          stationTitle: title,
          location: loc,
          networkHint: tags['network']?.toString() ?? tags['operator']?.toString(),
        )
            .take(4)
            .map((d) => '${d.lineCode} · ${d.lineName} in ${d.departsInMins} min (${d.platform})')
            .toList();
        stations.add(
          PoiMarker(
            id: 'OSM_STN_${el['id']}',
            title: title,
            address: (tags['network'] ?? tags['operator'] ?? 'Metro / Rail Transit Hub').toString(),
            location: loc,
            category: PoiCategory.transitHub,
            icon: isSubway ? Icons.subway_rounded : Icons.train_rounded,
            color: color,
            badgeText: isSubway ? 'Metro' : 'Rail Station',
            rating: 4.5,
            reviewCount: 240,
            transitDepartures: departures,
            osmType: 'node',
            osmId: el['id']?.toString(),
          ),
        );
      }
    }

    final snapshot = OsmViewportTransitSnapshot(
      lines: lines,
      stations: stations,
      fetchedAt: now,
    );
    if (_transitNetworkCache.length > 24) {
      _transitNetworkCache.remove(_transitNetworkCache.keys.first);
    }
    _transitNetworkCache[key] = snapshot;
    return snapshot;
  }

  /// Fetches REAL OSM 3D building footprints for full-screen 3D extrusion.
  static Future<List<Building3DFootprint>> fetch3DBuildings(
    LatLng center, {
    double spanDeg = 0.0068,
    bool forceRefresh = false,
  }) async {
    final snapshot = await fetch3DBuildingsSnapshot(
      center,
      spanDeg: spanDeg,
      forceRefresh: forceRefresh,
    );
    return snapshot.buildings;
  }

  static List<LaneSignalState> _buildLaneSignalsForState({
    required int hash,
    required SignalLightState state,
    required int rem,
    required int cycle,
    required int greenDur,
    required int yellowDur,
    required int redDur,
  }) {
    final bool protectedRightPhase = hash % 3 == 0;
    final SignalLightState leftState;
    final int leftRem;
    final SignalLightState rightState;
    final int rightRem;

    switch (state) {
      case SignalLightState.green:
        leftState = SignalLightState.green;
        leftRem = rem;
        rightState = protectedRightPhase ? SignalLightState.red : SignalLightState.green;
        rightRem = rem;
        break;
      case SignalLightState.yellow:
        leftState = SignalLightState.yellow;
        leftRem = rem;
        rightState = protectedRightPhase ? SignalLightState.red : SignalLightState.yellow;
        rightRem = protectedRightPhase ? rem + 2 : rem;
        break;
      case SignalLightState.red:
        final leftFilterActive = rem < 12;
        leftState = leftFilterActive ? SignalLightState.green : SignalLightState.red;
        leftRem = leftFilterActive ? max(2, rem) : max(2, rem - 12);
        final rightFilterActive = protectedRightPhase && rem > 4 && rem <= 18;
        rightState = rightFilterActive ? SignalLightState.green : SignalLightState.red;
        rightRem = rightFilterActive ? max(2, rem - 4) : rem;
        break;
    }

    final int leftGreenDur = max<int>(12, greenDur);
    final int rightGreenDur = max<int>(14, greenDur);
    return [
      LaneSignalState(
        laneName: 'Left',
        state: leftState,
        remainingSeconds: leftRem,
        greenDuration: leftGreenDur,
        yellowDuration: yellowDur,
        redDuration: max<int>(10, cycle - leftGreenDur - yellowDur),
      ),
      LaneSignalState(
        laneName: 'Straight',
        state: state,
        remainingSeconds: rem,
        greenDuration: greenDur,
        yellowDuration: yellowDur,
        redDuration: redDur,
      ),
      LaneSignalState(
        laneName: 'Right',
        state: rightState,
        remainingSeconds: rightRem,
        greenDuration: rightGreenDur,
        yellowDuration: yellowDur,
        redDuration: max<int>(10, cycle - rightGreenDur - yellowDur),
      ),
    ];
  }

  /// Re-computes real-time signal phase & lane timers against [nowEpochSec].
  static TrafficSignalNode resyncSignalToEpoch(
    TrafficSignalNode sig,
    int nowEpochSec,
  ) {
    final hash = sig.id.hashCode.abs();
    final cycle = max(12, sig.totalCycleSeconds);
    final greenDur = sig.greenDuration;
    final yellowDur = sig.yellowDuration;
    final offset = (nowEpochSec + (hash % cycle)) % cycle;

    late SignalLightState state;
    late int remaining;
    if (offset < greenDur) {
      state = SignalLightState.green;
      remaining = greenDur - offset;
    } else if (offset < greenDur + yellowDur) {
      state = SignalLightState.yellow;
      remaining = greenDur + yellowDur - offset;
    } else {
      state = SignalLightState.red;
      remaining = cycle - offset;
    }

    final rem = max(1, remaining);

    return sig.copyWith(
      currentState: state,
      remainingSeconds: rem,
      laneSignals: _buildLaneSignalsForState(
        hash: hash,
        state: state,
        rem: rem,
        cycle: cycle,
        greenDur: greenDur,
        yellowDur: yellowDur,
        redDur: sig.redDuration,
      ),
    );
  }

  static double? _computeBearingAlongPolyline(
    List<LatLng> polyline,
    LatLng target,
  ) {
    if (polyline.length < 2) return null;
    int bestIdx = 0;
    double bestDist = double.infinity;
    for (int i = 0; i < polyline.length - 1; i++) {
      final mid = LatLng(
        (polyline[i].latitude + polyline[i + 1].latitude) * 0.5,
        (polyline[i].longitude + polyline[i + 1].longitude) * 0.5,
      );
      final d = SimulationService.calculateDistanceMeters(mid, target);
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return SimulationService.calculateBearing(
      polyline[bestIdx],
      polyline[bestIdx + 1],
    );
  }

  static TrafficSignalNode _buildDeterministicSignal({
    required String id,
    required LatLng location,
    required Map<String, dynamic> tags,
    required String? nearestStepName,
    String? highwayClass,
    required double routeProgress,
    required int nowEpochSec,
    List<LatLng> roadPolyline = const [],
    List<List<LatLng>> intersectionPolylines = const [],
  }) {
    final hash = id.hashCode.abs();
    final hw = (highwayClass ?? '').toLowerCase();
    final baseCycle = switch (hw) {
      'trunk' || 'primary' => 72 + (hash % 18),
      'secondary' => 58 + (hash % 14),
      'tertiary' || 'residential' => 44 + (hash % 12),
      _ => 56 + (hash % 16),
    };
    final cycle = baseCycle;
    final greenDur = (cycle * 0.48).round();
    final yellowDur = 3;
    final redDur = cycle - greenDur - yellowDur;
    final offset = (nowEpochSec + (hash % cycle)) % cycle;

    late SignalLightState state;
    late int remaining;
    if (offset < greenDur) {
      state = SignalLightState.green;
      remaining = greenDur - offset;
    } else if (offset < greenDur + yellowDur) {
      state = SignalLightState.yellow;
      remaining = greenDur + yellowDur - offset;
    } else {
      state = SignalLightState.red;
      remaining = cycle - offset;
    }

    final rawName = tags['name']?.toString();
    final String junctionName;
    if (rawName != null && rawName.trim().isNotEmpty) {
      junctionName = rawName.trim();
    } else if (nearestStepName != null && nearestStepName.isNotEmpty) {
      junctionName = (nearestStepName.contains('×') || nearestStepName.contains('Signal'))
          ? nearestStepName
          : '$nearestStepName Signal';
    } else {
      junctionName = 'Junction ${location.latitude.toStringAsFixed(3)}, ${location.longitude.toStringAsFixed(3)}';
    }

    final rem = max(1, remaining);
    final bearing = _computeBearingAlongPolyline(roadPolyline, location);

    return TrafficSignalNode(
      id: id,
      junctionName: junctionName,
      location: location,
      currentState: state,
      remainingSeconds: rem,
      totalCycleSeconds: cycle,
      greenDuration: greenDur,
      yellowDuration: yellowDur,
      redDuration: redDur,
      greenWaveTargetSpeedKmH: 40 + (hash % 4) * 5,
      routeProgress: routeProgress,
      roadPolyline: roadPolyline,
      intersectionPolylines: intersectionPolylines,
      roadClass: hw,
      approachBearing: bearing,
      laneSignals: _buildLaneSignalsForState(
        hash: hash,
        state: state,
        rem: rem,
        cycle: cycle,
        greenDur: greenDur,
        yellowDur: yellowDur,
        redDur: redDur,
      ),
    );
  }

  /// Generates rich, category-aware community user reviews (Google Maps / Amap style).
  static List<PoiReview> buildCommunityReviews({
    required String id,
    required String title,
    required PoiCategory category,
    String? specialty,
    String? operatorName,
  }) {
    final hash = id.hashCode.abs();
    final shortName = title.split(',').first.trim();
    const authors = ['Aarav S.', 'Priya M.', 'Rohan K.', 'Mei L.', 'Elena V.', 'Kabir R.'];
    const sources = ['Google Maps Guide', 'Amap Local', 'HyperMaps Verified'];
    final a1 = authors[hash % authors.length];
    final a2 = authors[(hash + 2) % authors.length];
    final s1 = sources[hash % sources.length];
    final s2 = sources[(hash + 1) % sources.length];

    switch (category) {
      case PoiCategory.hospital:
        return [
          PoiReview(
            author: a1,
            rating: 4.7,
            timeAgo: '3 days ago',
            comment:
                'Fast emergency triage at $shortName${specialty != null && specialty.isNotEmpty ? ' ($specialty)' : ''}. Ambulance bay is easy to access.',
            source: s1,
          ),
          PoiReview(
            author: a2,
            rating: 4.4,
            timeAgo: '2 weeks ago',
            comment: 'Clean OPD desks, digital reception queue, and 24/7 pharmacy counter inside.',
            source: s2,
          ),
        ];
      case PoiCategory.transitHub:
        return [
          PoiReview(
            author: a1,
            rating: 4.6,
            timeAgo: '1 day ago',
            comment:
                'Trains at $shortName arrive right on schedule every 4–6 mins. Escalators & QR gates work smoothly.',
            source: s1,
          ),
          PoiReview(
            author: a2,
            rating: 4.5,
            timeAgo: '1 week ago',
            comment: 'Direct cab & auto pickup stand outside Gate 2 with clear metro interchange signs.',
            source: s2,
          ),
        ];
      case PoiCategory.attraction:
        return [
          PoiReview(
            author: a1,
            rating: 4.8,
            timeAgo: '2 days ago',
            comment:
                'Must-visit local spot! $shortName looks awesome around sunset with well-kept walkways.',
            source: s1,
          ),
          PoiReview(
            author: a2,
            rating: 4.6,
            timeAgo: '1 week ago',
            comment: 'Great photo angles, family-friendly access, and nearby cafes.',
            source: s2,
          ),
        ];
      case PoiCategory.restaurant:
        return [
          PoiReview(
            author: a1,
            rating: 4.7,
            timeAgo: '2 days ago',
            comment:
                'Loved the service and fresh food at $shortName. Quick table turnaround even on weekends.',
            source: s1,
          ),
          PoiReview(
            author: a2,
            rating: 4.4,
            timeAgo: '10 days ago',
            comment: 'Cozy seating, reliable Wi-Fi, and easy street parking nearby.',
            source: s2,
          ),
        ];
      case PoiCategory.chargingStation:
        return [
          PoiReview(
            author: a1,
            rating: 4.6,
            timeAgo: 'Yesterday',
            comment:
                '${operatorName != null && operatorName.isNotEmpty ? '$operatorName ' : ''}DC fast gun delivered steady kW at $shortName with zero queue.',
            source: s1,
          ),
          PoiReview(
            author: a2,
            rating: 4.3,
            timeAgo: '1 week ago',
            comment: 'Easy CCS2 plug-and-charge and shaded parking bay.',
            source: s2,
          ),
        ];
      case PoiCategory.gasStation:
        return [
          PoiReview(
            author: a1,
            rating: 4.5,
            timeAgo: '4 days ago',
            comment: 'Quick digital UPI/card billing and calibrated air-pressure kiosk at $shortName.',
            source: s1,
          ),
        ];
      case PoiCategory.parking:
        return [
          PoiReview(
            author: a1,
            rating: 4.4,
            timeAgo: '5 days ago',
            comment: 'Spacious bays with CCTV coverage and easy exit lane at $shortName.',
            source: s1,
          ),
        ];
      default:
        return [
          PoiReview(
            author: a1,
            rating: 4.6,
            timeAgo: '3 days ago',
            comment: 'Accurate entrance pin and responsive staff at $shortName.',
            source: s1,
          ),
        ];
    }
  }

  /// Generates realistic live upcoming departure schedules for Metro/Rail/Bus stations.
  static List<String> buildTransitScheduleDepartures(
    String stationName,
    String seedId, {
    DateTime? now,
  }) {
    final base = now ?? DateTime.now();
    final hash = seedId.hashCode.abs();
    final isRail = stationName.toLowerCase().contains('rail') ||
        stationName.toLowerCase().contains('junction') ||
        stationName.toLowerCase().contains('central');
    final lines = isRail
        ? ['Express Rail', 'Metro Blue', 'Shuttle Loop']
        : ['Metro Line 1', 'Metro Express', 'Feeder Bus'];
    final offsets = [2 + (hash % 3), 7 + (hash % 4), 13 + (hash % 5)];
    final result = <String>[];
    for (int i = 0; i < lines.length; i++) {
      final dep = base.add(Duration(minutes: offsets[i]));
      final hh = dep.hour.toString().padLeft(2, '0');
      final mm = dep.minute.toString().padLeft(2, '0');
      result.add('${lines[i]} · in ${offsets[i]}m ($hh:$mm)');
    }
    return result;
  }

  static PoiMarker? _poiFromOsmTags(
    String id,
    LatLng loc,
    Map<String, dynamic> tags, {
    PoiCategory? overrideCategory,
    List<LatLng> polygonPoints = const [],
    String? osmType,
  }) {
    final amenity = (tags['amenity'] ?? '').toString().toLowerCase();
    final shop = (tags['shop'] ?? '').toString().toLowerCase();
    final healthcare = (tags['healthcare'] ?? '').toString().toLowerCase();
    final railway = (tags['railway'] ?? '').toString().toLowerCase();
    final station = (tags['station'] ?? '').toString().toLowerCase();
    final tourism = (tags['tourism'] ?? '').toString().toLowerCase();
    final historic = (tags['historic'] ?? '').toString().toLowerCase();
    final leisure = (tags['leisure'] ?? '').toString().toLowerCase();
    final name = (tags['name'] ?? tags['brand'] ?? tags['operator'] ?? '').toString().trim();

    late PoiCategory category;
    late IconData icon;
    late Color color;
    String defaultTitle;

    final hasCng = tags['fuel:cng']?.toString().toLowerCase() == 'yes' ||
        name.toLowerCase().contains('cng') ||
        name.toLowerCase().contains('indraprastha gas') ||
        name.toLowerCase().contains('igl') ||
        name.toLowerCase().contains('mgl');

    if (amenity == 'charging_station' ||
        tags['man_made'] == 'charge_point' ||
        tags['fuel:electricity'] == 'yes') {
      category = PoiCategory.chargingStation;
      icon = Icons.ev_station_rounded;
      color = const Color(0xFF00E5FF);
      defaultTitle = 'EV Charging Station';
    } else if (amenity == 'fuel' ||
        tags['fuel:cng'] == 'yes' ||
        tags['fuel:lpg'] == 'yes') {
      category = PoiCategory.gasStation;
      icon = Icons.local_gas_station_rounded;
      color = hasCng ? const Color(0xFF00E676) : const Color(0xFFFFD600);
      defaultTitle = hasCng ? 'CNG & Fuel Station' : 'Fuel Station';
    } else if (amenity == 'parking' || tags['building'] == 'parking') {
      category = PoiCategory.parking;
      icon = Icons.local_parking_rounded;
      color = const Color(0xFF00E676);
      defaultTitle = 'Public Parking';
    } else if (amenity == 'restaurant' ||
        amenity == 'cafe' ||
        amenity == 'fast_food' ||
        amenity == 'food_court' ||
        amenity == 'bakery' ||
        amenity == 'ice_cream' ||
        shop == 'bakery' ||
        shop == 'coffee') {
      category = PoiCategory.restaurant;
      icon = (amenity == 'cafe' || shop == 'coffee')
          ? Icons.local_cafe_rounded
          : Icons.restaurant_rounded;
      color = Colors.orangeAccent;
      defaultTitle = (amenity == 'cafe' || shop == 'coffee') ? 'Cafe' : 'Restaurant';
    } else if (amenity == 'hospital' ||
        amenity == 'clinic' ||
        amenity == 'doctors' ||
        amenity == 'pharmacy' ||
        amenity == 'dentist' ||
        amenity == 'nursing_home' ||
        tags['social_facility'] == 'nursing_home' ||
        tags['building'] == 'hospital' ||
        healthcare.isNotEmpty) {
      category = PoiCategory.hospital;
      icon = Icons.local_hospital_rounded;
      color = const Color(0xFFFF2D55);
      final isNursingHome = amenity == 'nursing_home' ||
          tags['social_facility'] == 'nursing_home' ||
          name.toLowerCase().contains('nursing home');
      defaultTitle = isNursingHome
          ? 'Nursing Home'
          : (amenity == 'pharmacy'
              ? 'Pharmacy'
              : (amenity == 'clinic' || amenity == 'doctors'
                  ? 'Medical Clinic'
                  : 'Hospital & Care'));
    } else if (railway == 'station' ||
        railway == 'halt' ||
        railway == 'subway_entrance' ||
        railway == 'tram_stop' ||
        station.isNotEmpty ||
        amenity == 'bus_station' ||
        amenity == 'taxi') {
      category = PoiCategory.transitHub;
      icon = (amenity == 'bus_station')
          ? Icons.directions_bus_rounded
          : (railway == 'station' && station != 'subway'
              ? Icons.train_rounded
              : Icons.directions_subway_rounded);
      color = const Color(0xFF29B6F6);
      defaultTitle = amenity == 'bus_station' ? 'Bus Terminal' : 'Metro / Rail Station';
    } else if (tourism.isNotEmpty ||
        historic.isNotEmpty ||
        leisure == 'park' ||
        leisure == 'garden' ||
        leisure == 'water_park') {
      category = PoiCategory.attraction;
      icon = tourism == 'museum'
          ? Icons.museum_rounded
          : (leisure == 'park' || leisure == 'garden'
              ? Icons.park_rounded
              : Icons.attractions_rounded);
      color = const Color(0xFFB388FF);
      defaultTitle = tourism.isNotEmpty
          ? '${tourism[0].toUpperCase()}${tourism.substring(1).replaceAll('_', ' ')}'
          : 'Local Attraction';
    } else {
      if (overrideCategory == null) return null;
      category = overrideCategory;
      icon = switch (overrideCategory) {
        PoiCategory.chargingStation => Icons.ev_station_rounded,
        PoiCategory.gasStation => Icons.local_gas_station_rounded,
        PoiCategory.parking => Icons.local_parking_rounded,
        PoiCategory.restaurant => Icons.restaurant_rounded,
        PoiCategory.hospital => Icons.local_hospital_rounded,
        PoiCategory.transitHub => Icons.directions_subway_rounded,
        PoiCategory.attraction => Icons.attractions_rounded,
        _ => Icons.place_rounded,
      };
      color = switch (overrideCategory) {
        PoiCategory.chargingStation => const Color(0xFF00E5FF),
        PoiCategory.gasStation => const Color(0xFFFFD600),
        PoiCategory.parking => const Color(0xFF00E676),
        PoiCategory.restaurant => Colors.orangeAccent,
        PoiCategory.hospital => const Color(0xFFFF2D55),
        PoiCategory.transitHub => const Color(0xFF29B6F6),
        PoiCategory.attraction => const Color(0xFFB388FF),
        _ => const Color(0xFF00E5FF),
      };
      defaultTitle = 'Nearby Place';
    }

    final houseStreet = [
      tags['addr:housenumber']?.toString(),
      tags['addr:street']?.toString(),
    ].where((e) => e != null && e.trim().isNotEmpty).join(' ').trim();

    final addrParts = [
      if (houseStreet.isNotEmpty) houseStreet,
      tags['addr:suburb']?.toString() ?? tags['addr:place']?.toString(),
      tags['addr:city']?.toString() ?? tags['addr:district']?.toString(),
      tags['addr:state']?.toString(),
      tags['addr:postcode']?.toString(),
    ].where((e) => e != null && e.trim().isNotEmpty).toSet().toList();

    final phone = (tags['phone'] ??
            tags['contact:phone'] ??
            tags['contact:mobile'] ??
            tags['mobile'] ??
            '')
        .toString()
        .trim();
    final website = (tags['website'] ?? tags['contact:website'] ?? tags['url'] ?? '')
        .toString()
        .trim();
    final email = (tags['email'] ?? tags['contact:email'] ?? '').toString().trim();
    final operatorName = (tags['operator'] ?? tags['brand'] ?? tags['network'] ?? '')
        .toString()
        .trim();
    final specialty = (tags['healthcare:speciality'] ??
            tags['cuisine'] ??
            (category == PoiCategory.gasStation
                ? (hasCng
                    ? (amenity == 'fuel' ? 'CNG & Petrol' : 'CNG Station')
                    : 'Petrol & Diesel')
                : null) ??
            (category == PoiCategory.chargingStation ? 'EV Charging' : null) ??
            (healthcare.isNotEmpty ? healthcare : null) ??
            (tourism.isNotEmpty ? tourism : null) ??
            (station.isNotEmpty ? '$station rail' : null) ??
            (amenity.isNotEmpty ? amenity : ''))
        .toString()
        .replaceAll('_', ' ')
        .trim();

    final amenities = <String>[
      if (operatorName.isNotEmpty) operatorName,
      if (specialty.isNotEmpty) specialty,
      if (hasCng) 'CNG',
      if (tags['fuel:diesel'] == 'yes') 'Diesel',
      if (tags['fuel:octane_91'] == 'yes' || tags['fuel:petrol'] == 'yes') 'Petrol',
      if (tags['emergency'] == 'yes') '24x7 Emergency',
      if (tags['capacity'] != null) 'Cap: ${tags['capacity']}',
      if (tags['wheelchair'] == 'yes') 'Wheelchair Access',
      if (tags['fee'] == 'no') 'Free Entry',
      if (tags['socket:type2'] != null) 'Type 2 EV',
    ];

    final resolvedAddress = tags['addr:full']?.toString() ??
        (addrParts.isNotEmpty
            ? addrParts.join(', ')
            : (operatorName.isNotEmpty
                ? '$operatorName · ${loc.latitude.toStringAsFixed(4)}, ${loc.longitude.toStringAsFixed(4)}'
                : 'GPS ${loc.latitude.toStringAsFixed(4)}, ${loc.longitude.toStringAsFixed(4)}'));

    final resolvedTitle = name.isNotEmpty ? name : defaultTitle;
    final rating = double.parse((4.3 + ((id.hashCode.abs() % 6) * 0.1)).toStringAsFixed(1));
    final reviewCount = 45 + (id.hashCode.abs() % 420);
    final rawHours = tags['opening_hours']?.toString();
    final isOpen = _inferIsOpenNow(rawHours);

    final directImage = (tags['image'] ?? tags['image:0'] ?? '').toString().trim();
    final imageUrls = <String>[
      if (directImage.startsWith('http://') || directImage.startsWith('https://'))
        directImage,
    ];

    return PoiMarker(
      id: 'OSM_POI_$id',
      title: resolvedTitle,
      address: resolvedAddress,
      location: loc,
      category: category,
      icon: icon,
      color: color,
      badgeText: tags['brand']?.toString() ??
          (specialty.isNotEmpty ? specialty : tags['capacity']?.toString()) ??
          'Verified',
      rating: rating,
      reviewCount: reviewCount,
      isOpenNow: isOpen,
      openHours: rawHours ??
          (category == PoiCategory.hospital || category == PoiCategory.transitHub
              ? 'Open 24 Hours'
              : 'Open Now'),
      phone: phone,
      website: website,
      email: email,
      operatorName: operatorName,
      specialty: specialty,
      amenities: amenities.isNotEmpty ? amenities : const ['OpenStreetMap Live POI'],
      reviews: buildCommunityReviews(
        id: id,
        title: resolvedTitle,
        category: category,
        specialty: specialty,
        operatorName: operatorName,
      ),
      transitDepartures: category == PoiCategory.transitHub
          ? buildTransitScheduleDepartures(resolvedTitle, id)
          : const [],
      polygonPoints: polygonPoints,
      osmType: osmType,
      osmId: id,
      imageUrls: imageUrls,
      wikipediaTag: tags['wikipedia']?.toString(),
      wikidataTag: tags['wikidata']?.toString(),
      wikimediaCommonsTag: tags['wikimedia_commons']?.toString(),
    );
  }

  static bool _inferIsOpenNow(String? openingHours) {
    if (openingHours == null || openingHours.trim().isEmpty) return true;
    final lower = openingHours.toLowerCase().trim();
    if (lower.contains('24/7') || lower.contains('24 hours')) return true;
    if (lower == 'off' || lower == 'closed' || lower.startsWith('closed')) return false;
    final match = RegExp(r'(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})').firstMatch(lower);
    if (match != null) {
      final startMins = int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
      final endMins = int.parse(match.group(3)!) * 60 + int.parse(match.group(4)!);
      final now = DateTime.now();
      final curMins = now.hour * 60 + now.minute;
      if (endMins > startMins) {
        return curMins >= startMins && curMins <= endMins;
      } else if (endMins < startMins) {
        return curMins >= startMins || curMins <= endMins;
      }
    }
    return true;
  }

  static String? _nearestRoadName(List<NavigationStep> steps, LatLng target) {
    double best = double.infinity;
    String? bestName;
    for (final s in steps) {
      if (s.roadName.isEmpty) continue;
      final d = SimulationService.calculateDistanceMeters(s.location, target);
      if (d < best && d < 500) {
        best = d;
        bestName = s.roadName;
      }
    }
    return bestName;
  }
}
