import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/lane_info.dart';
import '../models/navigation_route.dart';
import '../models/traffic_signal.dart';
import 'osm_overpass_service.dart';
import 'simulation_service.dart';

class PlaceSuggestion {
  final String id;
  final String title;
  final String subtitle;
  final LatLng location;
  final String categoryLabel;
  final double? distanceKm;

  const PlaceSuggestion({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.location,
    required this.categoryLabel,
    this.distanceKm,
  });
}

class RoutingAndPlacesService {
  static final http.Client _client = http.Client();
  static final Map<String, List<NavigationRoute>> _routeCache = {};
  static final Map<String, List<PlaceSuggestion>> _searchCache = {};

  static const List<PlaceSuggestion> builtInGlobalPlaces = [
    PlaceSuggestion(
      id: "P_DL_IG",
      title: "India Gate, New Delhi",
      subtitle: "Kartavya Path, Central Delhi, India",
      location: LatLng(28.6129, 77.2295),
      categoryLabel: "Landmark",
    ),
    PlaceSuggestion(
      id: "P_DL_CP",
      title: "Connaught Place, New Delhi",
      subtitle: "Rajiv Chowk, New Delhi, India",
      location: LatLng(28.6315, 77.2167),
      categoryLabel: "Business Hub",
    ),
    PlaceSuggestion(
      id: "P_DL_AIR",
      title: "IGI Airport T3, New Delhi",
      subtitle: "Indira Gandhi International Airport, Delhi",
      location: LatLng(28.5562, 77.1000),
      categoryLabel: "Airport",
    ),
    PlaceSuggestion(
      id: "P_BOM_BWSL",
      title: "Bandra-Worli Sea Link, Mumbai",
      subtitle: "Bandra West, Mumbai, Maharashtra",
      location: LatLng(19.0440, 72.8205),
      categoryLabel: "Expressway",
    ),
    PlaceSuggestion(
      id: "P_BLR_MG",
      title: "MG Road Metro Hub, Bengaluru",
      subtitle: "Shivajinagar, Bengaluru, Karnataka",
      location: LatLng(12.9756, 77.6066),
      categoryLabel: "Tech Corridor",
    ),
    PlaceSuggestion(
      id: "P_SHA_LJZ",
      title: "Lujiazui Financial Center, Shanghai",
      subtitle: "Pudong New Area, Shanghai, China",
      location: LatLng(31.2397, 121.4998),
      categoryLabel: "Financial Hub",
    ),
    PlaceSuggestion(
      id: "P_LDN_WST",
      title: "Westminster Bridge, London",
      subtitle: "Westminster, London, United Kingdom",
      location: LatLng(51.5007, -0.1246),
      categoryLabel: "Landmark",
    ),
    PlaceSuggestion(
      id: "P_NYC_TS",
      title: "Times Square, New York",
      subtitle: "Manhattan, NY, United States",
      location: LatLng(40.7580, -73.9855),
      categoryLabel: "Landmark",
    ),
  ];

  // ===========================================================================
  // GeoJSON & Encoded Polyline Utilities
  // ===========================================================================

  /// Parses GeoJSON Point/LineString/Feature/FeatureCollection coordinates `[lon, lat]`.
  static List<LatLng> parseGeoJsonCoordinates(dynamic coordinatesJson) {
    final coords = coordinatesJson as List<dynamic>? ?? const [];
    return coords
        .whereType<List<dynamic>>()
        .where((c) => c.length >= 2)
        .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
        .toList();
  }

  /// Decodes standard Google/OSRM Encoded Polyline (precision 5 or 6).
  static List<LatLng> decodeEncodedPolyline(String encoded, {int precision = 5}) {
    final List<LatLng> poly = [];
    int index = 0;
    int lat = 0;
    int lng = 0;
    final factor = pow(10, precision);

    while (index < encoded.length) {
      int b;
      int shift = 0;
      int result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < encoded.length);
      final dlat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lat += dlat;

      shift = 0;
      result = 0;
      while (index < encoded.length) {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
        if (b < 0x20) break;
      }
      final dlng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lng += dlng;

      poly.add(LatLng(lat / factor, lng / factor));
    }
    return poly;
  }

  /// Exports an active [NavigationRoute] (road geometry + real signals) as RFC-7946 GeoJSON.
  static String exportRouteToGeoJson(NavigationRoute route) {
    final features = <Map<String, dynamic>>[
      {
        'type': 'Feature',
        'properties': {
          'name': route.name,
          'badge': route.routeBadge,
          'distance_km': route.totalDistanceKm,
          'duration_min': route.totalDurationMins,
          'travel_mode': route.travelMode.label,
        },
        'geometry': {
          'type': 'LineString',
          'coordinates': route.allPoints
              .map((p) => [p.longitude, p.latitude])
              .toList(),
        },
      },
      for (final sig in route.trafficSignals)
        {
          'type': 'Feature',
          'properties': {
            'feature_type': 'traffic_signal',
            'id': sig.id,
            'junction': sig.junctionName,
            'state': sig.currentState.name,
            'remaining_s': sig.remainingSeconds,
          },
          'geometry': {
            'type': 'Point',
            'coordinates': [sig.location.longitude, sig.location.latitude],
          },
        },
    ];
    return const JsonEncoder.withIndent('  ').convert({
      'type': 'FeatureCollection',
      'features': features,
    });
  }

  // ===========================================================================
  // Lightning Multi-Source Global Search (Photon + Nominatim in parallel)
  // ===========================================================================

  static Future<List<PlaceSuggestion>> searchPlaces(
    String query, {
    LatLng? proximityCenter,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return builtInGlobalPlaces.take(6).toList();

    final cacheKey = '${q.toLowerCase()}_${proximityCenter?.latitude.toStringAsFixed(2) ?? ''}';
    if (_searchCache.containsKey(cacheKey)) {
      return _searchCache[cacheKey]!;
    }

    final results = await Future.wait([
      _searchPhoton(q, proximityCenter: proximityCenter),
      _searchNominatim(q, proximityCenter: proximityCenter),
    ]);

    final combined = <PlaceSuggestion>[];
    final seen = <String>{};

    void addUnique(PlaceSuggestion s) {
      final key = '${s.title.toLowerCase()}_${s.location.latitude.toStringAsFixed(3)}';
      if (seen.add(key)) {
        combined.add(s);
      }
    }

    for (final p in results[0]) {
      addUnique(p);
    }
    for (final n in results[1]) {
      addUnique(n);
    }

    // Add curated landmark matches if query matches
    for (final local in builtInGlobalPlaces) {
      if (local.title.toLowerCase().contains(q.toLowerCase()) ||
          local.subtitle.toLowerCase().contains(q.toLowerCase())) {
        addUnique(
          PlaceSuggestion(
            id: local.id,
            title: local.title,
            subtitle: local.subtitle,
            location: local.location,
            categoryLabel: local.categoryLabel,
            distanceKm: proximityCenter != null
                ? SimulationService.calculateDistanceMeters(
                      proximityCenter,
                      local.location,
                    ) /
                    1000.0
                : null,
          ),
        );
      }
    }

    if (combined.isNotEmpty) {
      if (_searchCache.length > 60) {
        _searchCache.remove(_searchCache.keys.first);
      }
      _searchCache[cacheKey] = combined;
    }
    return combined;
  }

  static Future<List<PlaceSuggestion>> _searchPhoton(
    String q, {
    LatLng? proximityCenter,
  }) async {
    try {
      final params = <String, String>{
        'q': q,
        'limit': '8',
        'lang': 'en',
      };
      if (proximityCenter != null) {
        params['lat'] = proximityCenter.latitude.toStringAsFixed(4);
        params['lon'] = proximityCenter.longitude.toStringAsFixed(4);
      }
      final uri = Uri.https('photon.komoot.io', '/api/', params);
      final res = await _client
          .get(uri, headers: const {'User-Agent': 'HyperMapsPro/2.0'})
          .timeout(const Duration(seconds: 4));

      if (res.statusCode != 200) return const [];
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final features = (json['features'] as List<dynamic>? ?? []);
      return features.map((raw) {
        final f = raw as Map<String, dynamic>;
        final props = (f['properties'] as Map<String, dynamic>? ?? {});
        final geom = (f['geometry'] as Map<String, dynamic>? ?? {});
        final coords = geom['coordinates'] as List<dynamic>? ?? [77.2295, 28.6129];
        final loc = LatLng((coords[1] as num).toDouble(), (coords[0] as num).toDouble());

        final name = (props['name'] ?? props['street'] ?? props['city'] ?? 'Location').toString();
        final subParts = [
          props['street']?.toString(),
          props['district']?.toString(),
          props['city']?.toString(),
          props['state']?.toString(),
          props['country']?.toString(),
        ].where((e) => e != null && e.isNotEmpty && e != name).toSet().toList();

        return PlaceSuggestion(
          id: 'PH_${props['osm_id'] ?? loc.hashCode}',
          title: name,
          subtitle: subParts.isNotEmpty ? subParts.take(3).join(', ') : 'Global Place',
          location: loc,
          categoryLabel: (props['osm_value'] ?? props['type'] ?? 'Place').toString(),
          distanceKm: proximityCenter != null
              ? SimulationService.calculateDistanceMeters(proximityCenter, loc) / 1000.0
              : null,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<List<PlaceSuggestion>> _searchNominatim(
    String q, {
    LatLng? proximityCenter,
  }) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': q,
        'format': 'jsonv2',
        'limit': '6',
        'addressdetails': '1',
      });
      final res = await _client
          .get(uri, headers: const {'User-Agent': 'HyperMapsPro/2.0'})
          .timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const [];
      final List<dynamic> data = jsonDecode(res.body) as List<dynamic>;
      return data.map((item) {
        final map = item as Map<String, dynamic>;
        final displayName = (map['display_name'] ?? '').toString();
        final parts = displayName.split(',');
        final title = parts.isNotEmpty ? parts.first.trim() : 'Location';
        final subtitle =
            parts.length > 1 ? parts.skip(1).take(3).join(',').trim() : displayName;
        final loc = LatLng(
          double.tryParse(map['lat'].toString()) ?? 28.6129,
          double.tryParse(map['lon'].toString()) ?? 77.2295,
        );
        return PlaceSuggestion(
          id: 'OSM_${map['place_id']}',
          title: title,
          subtitle: subtitle,
          location: loc,
          categoryLabel: (map['type'] ?? 'Place').toString(),
          distanceKm: proximityCenter != null
              ? SimulationService.calculateDistanceMeters(proximityCenter, loc) / 1000.0
              : null,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  // ===========================================================================
  // Lightning GeoJSON Routing Engine (OSRM Shortest / Fastest / Alternate + Real OSM Signals)
  // ===========================================================================

  static Future<List<NavigationRoute>> calculateRoutes({
    required List<LatLng> waypoints,
    required String originName,
    required String destinationName,
    required TravelMode travelMode,
    bool avoidTolls = false,
  }) async {
    if (waypoints.length < 2) return [];

    final cacheKey =
        '${waypoints.map((w) => '${w.latitude.toStringAsFixed(4)},${w.longitude.toStringAsFixed(4)}').join(';')}|${travelMode.name}|$avoidTolls';
    if (_routeCache.containsKey(cacheKey)) {
      return _routeCache[cacheKey]!;
    }

    try {
      final coordStr = waypoints.map((w) => '${w.longitude},${w.latitude}').join(';');
      final queryParams = <String, String>{
        'overview': 'full',
        'geometries': 'geojson',
        'steps': 'true',
        'alternatives': '3',
        'annotations': 'speed,duration',
      };
      if (avoidTolls && travelMode.osrmProfile == 'driving') {
        queryParams['exclude'] = 'toll';
      }

      // Race primary OSRM + fallback routing server in fast sequential/parallel order
      final uriPrimary = Uri.https(
        'router.project-osrm.org',
        '/route/v1/${travelMode.osrmProfile}/$coordStr',
        queryParams,
      );

      http.Response? response;
      try {
        response = await _client
            .get(uriPrimary, headers: const {'User-Agent': 'HyperMapsPro/2.0'})
            .timeout(const Duration(seconds: 6));
      } catch (_) {
        response = null;
      }

      // If `exclude=toll` isn't supported on public demo server, retry cleanly without exclude
      if (response == null || response.statusCode != 200) {
        queryParams.remove('exclude');
        final retryUri = Uri.https(
          'router.project-osrm.org',
          '/route/v1/${travelMode.osrmProfile}/$coordStr',
          queryParams,
        );
        try {
          response = await _client
              .get(retryUri, headers: const {'User-Agent': 'HyperMapsPro/2.0'})
              .timeout(const Duration(seconds: 6));
        } catch (_) {
          response = null;
        }
      }

      if (response != null && response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final routesJson = (decoded['routes'] as List<dynamic>? ?? []);
        if (routesJson.isNotEmpty) {
          // Identify shortest distance & fastest duration routes among GeoJSON alternatives
          int fastestIdx = 0;
          int shortestIdx = 0;
          double minDur = double.infinity;
          double minDist = double.infinity;

          for (int i = 0; i < routesJson.length && i < 3; i++) {
            final r = routesJson[i] as Map<String, dynamic>;
            final dur = (r['duration'] as num).toDouble();
            final dist = (r['distance'] as num).toDouble();
            if (dur < minDur) {
              minDur = dur;
              fastestIdx = i;
            }
            if (dist < minDist) {
              minDist = dist;
              shortestIdx = i;
            }
          }

          // Fetch real OSM traffic signals, speed cameras & POIs along primary GeoJSON corridor
          final primaryGeom =
              (routesJson.first as Map<String, dynamic>)['geometry'] as Map<String, dynamic>;
          final primaryRawPts = parseGeoJsonCoordinates(primaryGeom['coordinates']);
          final osmFeatures = await OsmOverpassService.fetchRealRouteFeatures(
            routePoints: primaryRawPts,
            steps: _extractOsrmSteps(
              routesJson.first as Map<String, dynamic>,
              primaryRawPts,
              destinationName,
            ),
          );

          final List<NavigationRoute> built = [];
          for (int i = 0; i < routesJson.length && i < 3; i++) {
            String badge;
            if (travelMode == TravelMode.evEco && i == 0) {
              badge = 'EV Eco Sync';
            } else if (i == fastestIdx && i == shortestIdx) {
              badge = 'Fastest & Shortest';
            } else if (i == fastestIdx) {
              badge = 'Fastest';
            } else if (i == shortestIdx) {
              badge = 'Shortest';
            } else {
              badge = 'Alternate ${i + 1}';
            }

            built.add(
              _buildEnrichedRouteFromOsrm(
                routeJson: routesJson[i] as Map<String, dynamic>,
                index: i,
                badge: badge,
                originName: originName,
                destinationName: destinationName,
                travelMode: travelMode,
                osmFeatures: osmFeatures,
              ),
            );
          }

          if (avoidTolls) {
            built.sort((a, b) => a.tollCostUsd.compareTo(b.tollCostUsd));
          }
          if (_routeCache.length > 25) {
            _routeCache.remove(_routeCache.keys.first);
          }
          _routeCache[cacheKey] = built;
          return built;
        }
      }
    } catch (_) {
      // Fall through cleanly if offline/sandboxed
    }

    return _buildOfflineDirectRoute(
      waypoints: waypoints,
      originName: originName,
      destinationName: destinationName,
      travelMode: travelMode,
    );
  }

  static NavigationRoute _buildEnrichedRouteFromOsrm({
    required Map<String, dynamic> routeJson,
    required int index,
    required String badge,
    required String originName,
    required String destinationName,
    required TravelMode travelMode,
    required OsmRouteEnrichmentResult osmFeatures,
  }) {
    final geometry = routeJson['geometry'] as Map<String, dynamic>;
    final rawCoords = parseGeoJsonCoordinates(geometry['coordinates']);
    final densePoints = SimulationService.densifyWaypoints(rawCoords, stepMeters: 16.0);

    final totalDistKm = ((routeJson['distance'] as num).toDouble() / 1000.0);
    final rawDurationMins = ((routeJson['duration'] as num).toDouble() / 60.0).ceil();
    final int adjustedMins = travelMode == TravelMode.evEco
        ? max(1, (rawDurationMins * 1.04).round())
        : max(1, rawDurationMins);

    final segments = _segmentsFromOsrmAnnotations(
      routeJson: routeJson,
      rawCoords: rawCoords,
      totalDistKm: totalDistKm,
    );

    final steps = _extractOsrmSteps(routeJson, densePoints, destinationName);

    // Filter real OSM signals strictly onto this route's GeoJSON road points
    final List<TrafficSignalNode> routeSignals = [];
    for (final sig in [...osmFeatures.routeSignals, ...osmFeatures.ambientSignals]) {
      final progress = _snapDistanceAndProgress(densePoints, sig.location);
      if (progress.distanceMeters <= 75.0 &&
          !routeSignals.any(
            (e) => SimulationService.calculateDistanceMeters(e.location, sig.location) < 60,
          )) {
        routeSignals.add(
          sig.copyWith(routeProgress: progress.routeProgress),
        );
      }
    }
    routeSignals.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    final cameras = osmFeatures.cameras.where((cam) {
      return _snapDistanceAndProgress(densePoints, cam.location).distanceMeters <= 95.0;
    }).toList();

    return NavigationRoute(
      id: 'GEOJSON_R_${DateTime.now().millisecondsSinceEpoch}_$index',
      city: originName.split(',').first,
      name: '$originName → $destinationName',
      originName: originName,
      destinationName: destinationName,
      routeBadge: badge,
      tagline:
          '${routeSignals.length} Real Signals · ${cameras.length} Radars · GeoJSON Road Route',
      travelMode: travelMode,
      totalDistanceKm: double.parse(totalDistKm.toStringAsFixed(1)),
      totalDurationMins: adjustedMins,
      tollCostUsd: 0,
      hasTolls: false,
      usesHighway: true,
      segments: segments,
      trafficSignals: routeSignals,
      speedCameras: cameras,
      steps: steps,
      pois: osmFeatures.pois,
    );
  }

  /// Builds real road-accurate congestion segments from OSRM `annotation.speed` vectors!
  static List<RouteSegment> _segmentsFromOsrmAnnotations({
    required Map<String, dynamic> routeJson,
    required List<LatLng> rawCoords,
    required double totalDistKm,
  }) {
    if (rawCoords.length < 2) {
      return [
        RouteSegment(
          points: rawCoords,
          congestion: CongestionLevel.freeFlow,
          lengthKm: totalDistKm,
        ),
      ];
    }

    final legs = (routeJson['legs'] as List<dynamic>? ?? []);
    final List<double> edgeSpeedsKmH = [];
    for (final leg in legs) {
      final ann = (leg as Map<String, dynamic>)['annotation'] as Map<String, dynamic>?;
      final speeds = ann?['speed'] as List<dynamic>?;
      if (speeds != null) {
        for (final s in speeds) {
          edgeSpeedsKmH.add(((s as num).toDouble()) * 3.6);
        }
      }
    }

    if (edgeSpeedsKmH.isEmpty) {
      return [
        RouteSegment(
          points: SimulationService.densifyWaypoints(rawCoords, stepMeters: 16.0),
          congestion: CongestionLevel.freeFlow,
          lengthKm: totalDistKm,
        ),
      ];
    }

    // Group contiguous edges with matching CongestionLevel into crisp multi-colored segments
    final List<RouteSegment> segments = [];
    CongestionLevel? currentLevel;
    List<LatLng> currentPts = [rawCoords.first];
    double currentMeters = 0;

    final edgeCount = min(rawCoords.length - 1, edgeSpeedsKmH.length);
    for (int i = 0; i < edgeCount; i++) {
      final speed = edgeSpeedsKmH[i];
      final level = speed >= 34.0
          ? CongestionLevel.freeFlow
          : (speed >= 18.0 ? CongestionLevel.moderate : CongestionLevel.heavy);

      final a = rawCoords[i];
      final b = rawCoords[i + 1];
      final edgeMeters = SimulationService.calculateDistanceMeters(a, b);

      if (currentLevel == null || currentLevel == level) {
        currentLevel = level;
        currentPts.add(b);
        currentMeters += edgeMeters;
      } else {
        segments.add(
          RouteSegment(
            points: SimulationService.densifyWaypoints(currentPts, stepMeters: 16.0),
            congestion: currentLevel,
            lengthKm: currentMeters / 1000.0,
          ),
        );
        currentLevel = level;
        currentPts = [a, b];
        currentMeters = edgeMeters;
      }
    }

    if (currentPts.length >= 2 && currentLevel != null) {
      if (edgeCount < rawCoords.length - 1) {
        currentPts.addAll(rawCoords.sublist(edgeCount + 1));
      }
      segments.add(
        RouteSegment(
          points: SimulationService.densifyWaypoints(currentPts, stepMeters: 16.0),
          congestion: currentLevel,
          lengthKm: currentMeters / 1000.0,
        ),
      );
    }

    return segments.isNotEmpty
        ? segments
        : [
            RouteSegment(
              points: SimulationService.densifyWaypoints(rawCoords, stepMeters: 16.0),
              congestion: CongestionLevel.freeFlow,
              lengthKm: totalDistKm,
            ),
          ];
  }

  /// Minimal offline fallback used strictly when network/test sandbox blocks OSRM.
  static List<NavigationRoute> _buildOfflineDirectRoute({
    required List<LatLng> waypoints,
    required String originName,
    required String destinationName,
    required TravelMode travelMode,
  }) {
    final dense = SimulationService.densifyWaypoints(waypoints, stepMeters: 25.0);
    double totalMeters = 0;
    for (int i = 0; i < dense.length - 1; i++) {
      totalMeters += SimulationService.calculateDistanceMeters(dense[i], dense[i + 1]);
    }
    final totalKm = max(0.5, totalMeters / 1000.0);
    final mins = max(2, ((totalKm / 36.0) * 60).round());

    return [
      NavigationRoute(
        id: 'OFFLINE_${DateTime.now().millisecondsSinceEpoch}',
        city: originName.split(',').first,
        name: '$originName → $destinationName',
        originName: originName,
        destinationName: destinationName,
        routeBadge: 'Offline Direct',
        tagline: 'Network unavailable · Connect internet for live OSM road GeoJSON',
        travelMode: travelMode,
        totalDistanceKm: double.parse(totalKm.toStringAsFixed(1)),
        totalDurationMins: mins,
        segments: [
          RouteSegment(
            points: dense,
            congestion: CongestionLevel.freeFlow,
            lengthKm: totalKm,
          ),
        ],
        trafficSignals: const [],
        speedCameras: const [],
        steps: [
          NavigationStep(
            instruction: 'Proceed toward $destinationName',
            roadName: originName,
            location: dense.first,
            distanceText: '${totalKm.toStringAsFixed(1)} km',
            icon: Icons.navigation_rounded,
            routeProgress: 0.1,
          ),
          NavigationStep(
            instruction: 'Arrive at $destinationName',
            roadName: destinationName,
            location: dense.last,
            distanceText: 'Destination',
            icon: Icons.flag_rounded,
            routeProgress: 1.0,
          ),
        ],
      ),
    ];
  }

  static ({double distanceMeters, double routeProgress}) _snapDistanceAndProgress(
    List<LatLng> densePoints,
    LatLng target,
  ) {
    double bestDist = double.infinity;
    int bestIdx = 0;
    for (int i = 0; i < densePoints.length; i++) {
      final d = SimulationService.calculateDistanceMeters(densePoints[i], target);
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return (
      distanceMeters: bestDist,
      routeProgress: bestIdx / max(1, densePoints.length - 1),
    );
  }

  static List<NavigationStep> _extractOsrmSteps(
    Map<String, dynamic> routeJson,
    List<LatLng> densePoints,
    String destinationName,
  ) {
    final legs = (routeJson['legs'] as List<dynamic>? ?? []);
    final List<NavigationStep> steps = [];
    for (final leg in legs) {
      final rawSteps = ((leg as Map<String, dynamic>)['steps'] as List<dynamic>? ?? []);
      for (int i = 0; i < rawSteps.length; i++) {
        final s = rawSteps[i] as Map<String, dynamic>;
        final maneuver = s['maneuver'] as Map<String, dynamic>? ?? {};
        final locArr = maneuver['location'] as List<dynamic>? ?? [];
        if (locArr.length < 2) continue;
        final loc = LatLng((locArr[1] as num).toDouble(), (locArr[0] as num).toDouble());
        final type = (maneuver['type'] ?? 'continue').toString();
        final modifier = (maneuver['modifier'] ?? '').toString();
        final name = (s['name'] ?? '').toString();
        final distM = ((s['distance'] ?? 0) as num).round();

        final progress = SimulationService.computeRouteProgress(densePoints, loc);
        final icon = _iconForManeuver(type, modifier);
        final instruction = type == 'arrive'
            ? 'Arrive at $destinationName'
            : '${_formatManeuver(type, modifier)}${name.isNotEmpty ? ' onto $name' : ''}';

        final intersections = (s['intersections'] as List<dynamic>? ?? []);
        final laneCount = intersections.isNotEmpty
            ? ((intersections.first as Map<String, dynamic>)['lanes'] as List<dynamic>?)
                    ?.length ??
                4
            : 4;

        steps.add(
          NavigationStep(
            instruction: instruction,
            roadName: name.isNotEmpty ? name : 'City Road',
            location: loc,
            distanceText: distM >= 1000 ? '${(distM / 1000).toStringAsFixed(1)} km' : '$distM m',
            icon: icon,
            routeProgress: progress,
            laneGuidance: type == 'arrive'
                ? null
                : JunctionLaneGuidance(
                    junctionId: 'OSRM_J_$i',
                    junctionTitle: name.isNotEmpty ? name : 'Upcoming Intersection',
                    instruction: instruction,
                    distanceToManeuverMeters: min(350, max(120, distM)),
                    diagramType: type == 'roundabout'
                        ? JunctionDiagramType.roundabout
                        : modifier.contains('right')
                            ? JunctionDiagramType.elevatedRampRight
                            : (modifier.contains('left')
                                ? JunctionDiagramType.elevatedRampLeft
                                : JunctionDiagramType.multiLaneSplit),
                    lanes: [
                      LaneInfo(
                        laneIndex: 0,
                        type: LaneType.leftOnly,
                        isRecommended: modifier.contains('left'),
                        label: 'Left',
                      ),
                      LaneInfo(
                        laneIndex: 1,
                        type: LaneType.straightOnly,
                        isRecommended: !modifier.contains('right') && !modifier.contains('left'),
                        label: 'Straight',
                      ),
                      if (laneCount >= 3)
                        LaneInfo(
                          laneIndex: 2,
                          type: LaneType.straightOnly,
                          isRecommended: !modifier.contains('left'),
                          label: 'Express',
                        ),
                      LaneInfo(
                        laneIndex: 3,
                        type: LaneType.rightOnly,
                        isRecommended: modifier.contains('right'),
                        label: 'Right',
                      ),
                    ],
                  ),
          ),
        );
      }
    }
    return steps;
  }

  static IconData _iconForManeuver(String type, String modifier) {
    if (type == 'arrive') return Icons.flag_rounded;
    if (modifier.contains('left')) return Icons.turn_left_rounded;
    if (modifier.contains('right')) return Icons.turn_right_rounded;
    if (type == 'roundabout') return Icons.roundabout_right_rounded;
    return Icons.straight_rounded;
  }

  static String _formatManeuver(String type, String modifier) {
    if (type == 'depart') return 'Start driving';
    if (type == 'roundabout') return 'Enter roundabout';
    if (modifier.isNotEmpty) {
      return 'Turn ${modifier.replaceAll('_', ' ')}';
    }
    return 'Continue straight';
  }
}
