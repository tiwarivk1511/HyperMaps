import 'dart:math' as math;
import 'package:latlong2/latlong.dart';

enum SignalLightState {
  red,
  yellow,
  green,
}

class LaneSignalState {
  final String laneName; // e.g. "Left", "Straight", "Right"
  final SignalLightState state;
  final int remainingSeconds;
  final int greenDuration;
  final int yellowDuration;
  final int redDuration;

  const LaneSignalState({
    required this.laneName,
    required this.state,
    required this.remainingSeconds,
    this.greenDuration = 25,
    this.yellowDuration = 3,
    this.redDuration = 28,
  });

  LaneSignalState copyWith({
    SignalLightState? state,
    int? remainingSeconds,
    int? greenDuration,
    int? yellowDuration,
    int? redDuration,
  }) {
    return LaneSignalState(
      laneName: laneName,
      state: state ?? this.state,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      greenDuration: greenDuration ?? this.greenDuration,
      yellowDuration: yellowDuration ?? this.yellowDuration,
      redDuration: redDuration ?? this.redDuration,
    );
  }
}

class TrafficSignalNode {
  final String id;
  final String junctionName;
  final LatLng location;
  final SignalLightState currentState;
  final int remainingSeconds;
  final int totalCycleSeconds;
  final int greenDuration;
  final int yellowDuration;
  final int redDuration;
  final int greenWaveTargetSpeedKmH;
  final List<LaneSignalState> laneSignals;
  final double routeProgress; // 0.0 - 1.0 position along the route
  final List<LatLng> roadPolyline; // Snapped GeoJSON corridor polydata carrying this signal
  final List<List<LatLng>> intersectionPolylines; // Connected OSM road polydata at this junction
  final String roadClass;
  final double? approachBearing; // Degrees 0..360 along the snapped road segment

  const TrafficSignalNode({
    required this.id,
    required this.junctionName,
    required this.location,
    required this.currentState,
    required this.remainingSeconds,
    required this.totalCycleSeconds,
    this.greenDuration = 30,
    this.yellowDuration = 3,
    this.redDuration = 27,
    this.greenWaveTargetSpeedKmH = 45,
    required this.laneSignals,
    this.routeProgress = 0.0,
    this.roadPolyline = const [],
    this.intersectionPolylines = const [],
    this.roadClass = '',
    this.approachBearing,
  });

  int get currentPhaseDuration {
    switch (currentState) {
      case SignalLightState.green:
        return greenDuration;
      case SignalLightState.yellow:
        return yellowDuration;
      case SignalLightState.red:
        return redDuration;
    }
  }

  SignalLightState get nextPhaseState {
    switch (currentState) {
      case SignalLightState.green:
        return SignalLightState.yellow;
      case SignalLightState.yellow:
        return SignalLightState.red;
      case SignalLightState.red:
        return SignalLightState.green;
    }
  }

  int get nextPhaseDuration {
    switch (nextPhaseState) {
      case SignalLightState.green:
        return greenDuration;
      case SignalLightState.yellow:
        return yellowDuration;
      case SignalLightState.red:
        return redDuration;
    }
  }

  double get phaseProgress {
    final total = currentPhaseDuration;
    if (total <= 0) return 0.0;
    return (remainingSeconds / total).clamp(0.0, 1.0);
  }

  /// Lanes currently permitted to move (GREEN).
  List<LaneSignalState> get permittedGreenLanes =>
      laneSignals.where((l) => l.state == SignalLightState.green).toList();

  /// Human-readable movement permission summary for the active signal phase.
  String get permittedMovementSummary {
    final allowed = permittedGreenLanes;
    if (allowed.isNotEmpty) {
      return 'GO: ${allowed.map((l) => l.laneName).join(' · ')}';
    }
    if (currentState == SignalLightState.green) {
      return 'GO: Straight';
    }
    if (currentState == SignalLightState.yellow) {
      return 'CLEAR INTERSECTION';
    }
    return 'STOP · HOLD';
  }

  /// Returns road-aligned arrow anchors & bearings along [roadPolyline] for
  /// rendering directional vehicle flow arrows on the map when movement is permitted.
  List<({LatLng point, double bearingDegrees})> flowArrowPositions() {
    if (roadPolyline.length < 2) return const [];

    double bearingBetween(LatLng a, LatLng b) {
      final lat1 = a.latitude * math.pi / 180.0;
      final lat2 = b.latitude * math.pi / 180.0;
      final dLon = (b.longitude - a.longitude) * math.pi / 180.0;
      final y = math.sin(dLon) * math.cos(lat2);
      final x = math.cos(lat1) * math.sin(lat2) -
          math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
      return (math.atan2(y, x) * 180.0 / math.pi + 360.0) % 360.0;
    }

    ({LatLng point, double bearingDegrees}) sampleAtFraction(double frac) {
      final segLens = <double>[];
      double total = 0;
      for (int i = 0; i < roadPolyline.length - 1; i++) {
        final dLat = (roadPolyline[i + 1].latitude - roadPolyline[i].latitude) * 111320.0;
        final cosLat = math.cos(roadPolyline[i].latitude * math.pi / 180.0).clamp(0.1, 1.0);
        final dLon = (roadPolyline[i + 1].longitude - roadPolyline[i].longitude) * 111320.0 * cosLat;
        final len = math.sqrt(dLat * dLat + dLon * dLon);
        segLens.add(len);
        total += len;
      }
      if (total <= 1.0) {
        return (
          point: roadPolyline.first,
          bearingDegrees: bearingBetween(roadPolyline.first, roadPolyline.last),
        );
      }
      final target = total * frac.clamp(0.05, 0.95);
      double acc = 0;
      for (int i = 0; i < segLens.length; i++) {
        if (acc + segLens[i] >= target && segLens[i] > 0) {
          final t = ((target - acc) / segLens[i]).clamp(0.0, 1.0);
          final a = roadPolyline[i];
          final b = roadPolyline[i + 1];
          return (
            point: LatLng(
              a.latitude + (b.latitude - a.latitude) * t,
              a.longitude + (b.longitude - a.longitude) * t,
            ),
            bearingDegrees: bearingBetween(a, b),
          );
        }
        acc += segLens[i];
      }
      return (
        point: roadPolyline.last,
        bearingDegrees: bearingBetween(
          roadPolyline[roadPolyline.length - 2],
          roadPolyline.last,
        ),
      );
    }

    return [sampleAtFraction(0.20), sampleAtFraction(0.80)];
  }

  double get resolvedBearingDegrees {
    if (approachBearing != null && approachBearing!.isFinite) {
      return approachBearing!;
    }
    if (roadPolyline.length >= 2) {
      int bestIdx = 0;
      double bestDist = double.infinity;
      for (int i = 0; i < roadPolyline.length - 1; i++) {
        final midLat = (roadPolyline[i].latitude + roadPolyline[i + 1].latitude) * 0.5;
        final midLng = (roadPolyline[i].longitude + roadPolyline[i + 1].longitude) * 0.5;
        final dLat = midLat - location.latitude;
        final dLng = midLng - location.longitude;
        final d = dLat * dLat + dLng * dLng;
        if (d < bestDist) {
          bestDist = d;
          bestIdx = i;
        }
      }
      final a = roadPolyline[bestIdx];
      final b = roadPolyline[bestIdx + 1];
      final lat1 = a.latitude * math.pi / 180.0;
      final lat2 = b.latitude * math.pi / 180.0;
      final dLon = (b.longitude - a.longitude) * math.pi / 180.0;
      final y = math.sin(dLon) * math.cos(lat2);
      final x = math.cos(lat1) * math.sin(lat2) - math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
      return (math.atan2(y, x) * 180.0 / math.pi + 360.0) % 360.0;
    }
    return 0.0;
  }

  /// Generates a road-aligned GeoJSON Polygon stop-zone footprint around this intersection.
  List<LatLng> junctionStopZonePolygon({
    double halfLengthMeters = 13.0,
    double halfWidthMeters = 7.5,
  }) {
    final bearingRad = resolvedBearingDegrees * math.pi / 180.0;
    final cosLat = math.cos(location.latitude * math.pi / 180.0).clamp(0.1, 1.0);
    const metersPerDegLat = 111320.0;
    final metersPerDegLon = 111320.0 * cosLat;

    // Forward unit vector (north, east) and right-hand normal vector
    final fn = math.cos(bearingRad);
    final fe = math.sin(bearingRad);
    final rn = -fe;
    final re = fn;

    LatLng offsetPt(double along, double across) {
      final dNorth = fn * along + rn * across;
      final dEast = fe * along + re * across;
      return LatLng(
        location.latitude + dNorth / metersPerDegLat,
        location.longitude + dEast / metersPerDegLon,
      );
    }

    return [
      offsetPt(halfLengthMeters, -halfWidthMeters),
      offsetPt(halfLengthMeters, halfWidthMeters),
      offsetPt(-halfLengthMeters, halfWidthMeters),
      offsetPt(-halfLengthMeters, -halfWidthMeters),
    ];
  }

  Map<String, dynamic> toGeoJsonFeature() => {
        'type': 'Feature',
        'properties': {
          'feature_type': 'traffic_signal',
          'id': id,
          'junction': junctionName,
          'state': currentState.name,
          'remaining_s': remainingSeconds,
          'total_cycle_s': totalCycleSeconds,
          'green_s': greenDuration,
          'yellow_s': yellowDuration,
          'red_s': redDuration,
          'phase_progress': phaseProgress,
          if (roadClass.isNotEmpty) 'road_class': roadClass,
          'approach_bearing': resolvedBearingDegrees,
          if (roadPolyline.length >= 2)
            'road_polydata': roadPolyline.map((p) => [p.longitude, p.latitude]).toList(),
          if (laneSignals.isNotEmpty)
            'lanes': [
              for (final lane in laneSignals)
                {
                  'lane': lane.laneName,
                  'state': lane.state.name,
                  'remaining_s': lane.remainingSeconds,
                },
            ],
        },
        'geometry': {
          'type': 'Point',
          'coordinates': [location.longitude, location.latitude],
        },
      };

  Map<String, dynamic> toGeoJsonJunctionPolygonFeature() {
    final ring = junctionStopZonePolygon();
    final closed = [...ring, ring.first];
    return {
      'type': 'Feature',
      'properties': {
        'feature_type': 'signal_junction_zone',
        'signal_id': id,
        'junction': junctionName,
        'state': currentState.name,
        'remaining_s': remainingSeconds,
      },
      'geometry': {
        'type': 'Polygon',
        'coordinates': [
          closed.map((p) => [p.longitude, p.latitude]).toList(),
        ],
      },
    };
  }

  /// Returns RFC-7946 GeoJSON features for this signal: road polydata LineString(s),
  /// intersection stop-zone Polygon, and the Point countdown node.
  List<Map<String, dynamic>> toGeoJsonPolydataFeatures() {
    final features = <Map<String, dynamic>>[];
    if (roadPolyline.length >= 2) {
      features.add({
        'type': 'Feature',
        'properties': {
          'feature_type': 'signal_polydata_corridor',
          'signal_id': id,
          'state': currentState.name,
          'remaining_s': remainingSeconds,
          if (roadClass.isNotEmpty) 'road_class': roadClass,
        },
        'geometry': {
          'type': 'LineString',
          'coordinates': roadPolyline.map((p) => [p.longitude, p.latitude]).toList(),
        },
      });
    }
    features.add(toGeoJsonJunctionPolygonFeature());
    features.add(toGeoJsonFeature());
    return features;
  }

  /// Parses traffic signals + road polydata + junction polygons from an RFC-7946 GeoJSON FeatureCollection.
  static ({
    List<TrafficSignalNode> signals,
    List<List<LatLng>> roadPolylines,
    List<List<LatLng>> junctionPolygons,
  }) parseFromGeoJsonFeatureCollection(Map<String, dynamic> geoJson) {
    final rawFeatures = (geoJson['features'] as List<dynamic>? ?? const []);
    final List<List<LatLng>> roadPolylines = [];
    final List<List<LatLng>> junctionPolygons = [];
    final Map<String, List<LatLng>> corridorBySignalId = {};
    final List<Map<String, dynamic>> signalPointFeatures = [];

    List<LatLng> parseRing(dynamic coords) {
      if (coords is! List) return const [];
      final pts = <LatLng>[];
      for (final c in coords) {
        if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
          pts.add(LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()));
        }
      }
      return pts;
    }

    for (final raw in rawFeatures) {
      if (raw is! Map<String, dynamic>) continue;
      final props = (raw['properties'] as Map<String, dynamic>?) ?? const {};
      final geom = (raw['geometry'] as Map<String, dynamic>?) ?? const {};
      final fType = (props['feature_type'] ?? '').toString();
      final gType = (geom['type'] ?? '').toString();
      final coords = geom['coordinates'];

      if (gType == 'LineString' &&
          (fType == 'signal_corridor' || fType == 'signal_polydata_corridor')) {
        final line = parseRing(coords);
        if (line.length >= 2) {
          roadPolylines.add(line);
          final sigId = (props['signal_id'] ?? '').toString();
          if (sigId.isNotEmpty) {
            corridorBySignalId[sigId] = line;
          }
        }
      } else if (gType == 'Polygon' && fType == 'signal_junction_zone') {
        if (coords is List && coords.isNotEmpty) {
          final ring = parseRing(coords.first);
          if (ring.length >= 3) {
            junctionPolygons.add(ring);
          }
        }
      } else if (gType == 'Point' && fType == 'traffic_signal') {
        signalPointFeatures.add(raw);
      }
    }

    final signals = <TrafficSignalNode>[];
    for (final raw in signalPointFeatures) {
      final props = (raw['properties'] as Map<String, dynamic>?) ?? const {};
      final geom = (raw['geometry'] as Map<String, dynamic>?) ?? const {};
      final coords = geom['coordinates'];
      if (coords is! List || coords.length < 2) continue;
      final lon = (coords[0] as num?)?.toDouble();
      final lat = (coords[1] as num?)?.toDouble();
      if (lat == null || lon == null) continue;

      final id = (props['id'] ?? 'GJ_SIG_${signals.length}').toString();
      final stateName = (props['state'] ?? 'green').toString();
      final state = SignalLightState.values.firstWhere(
        (s) => s.name == stateName,
        orElse: () => SignalLightState.green,
      );
      final remaining = (props['remaining_s'] as num?)?.toInt() ?? 15;
      final totalCycle = (props['total_cycle_s'] as num?)?.toInt() ?? 60;
      final greenS = (props['green_s'] as num?)?.toInt() ?? 28;
      final yellowS = (props['yellow_s'] as num?)?.toInt() ?? 3;
      final redS = (props['red_s'] as num?)?.toInt() ?? (totalCycle - greenS - yellowS).clamp(10, 90);
      final inlinePoly = parseRing(props['road_polydata']);
      final poly = inlinePoly.length >= 2
          ? inlinePoly
          : (corridorBySignalId[id] ?? const <LatLng>[]);

      final rawLanes = (props['lanes'] as List<dynamic>? ?? const []);
      final lanes = <LaneSignalState>[];
      for (final rl in rawLanes) {
        if (rl is! Map<String, dynamic>) continue;
        final lStateName = (rl['state'] ?? 'red').toString();
        lanes.add(
          LaneSignalState(
            laneName: (rl['lane'] ?? 'Straight').toString(),
            state: SignalLightState.values.firstWhere(
              (s) => s.name == lStateName,
              orElse: () => SignalLightState.red,
            ),
            remainingSeconds: (rl['remaining_s'] as num?)?.toInt() ?? remaining,
          ),
        );
      }

      signals.add(
        TrafficSignalNode(
          id: id,
          junctionName: (props['junction'] ?? 'Signalized Junction').toString(),
          location: LatLng(lat, lon),
          currentState: state,
          remainingSeconds: remaining,
          totalCycleSeconds: totalCycle,
          greenDuration: greenS,
          yellowDuration: yellowS,
          redDuration: redS,
          laneSignals: lanes,
          roadPolyline: poly,
          roadClass: (props['road_class'] ?? '').toString(),
          approachBearing: (props['approach_bearing'] as num?)?.toDouble(),
        ),
      );
    }

    return (
      signals: signals,
      roadPolylines: roadPolylines,
      junctionPolygons: junctionPolygons,
    );
  }

  TrafficSignalNode copyWith({
    LatLng? location,
    SignalLightState? currentState,
    int? remainingSeconds,
    List<LaneSignalState>? laneSignals,
    double? routeProgress,
    int? greenDuration,
    int? yellowDuration,
    int? redDuration,
    List<LatLng>? roadPolyline,
    List<List<LatLng>>? intersectionPolylines,
    String? roadClass,
    double? approachBearing,
  }) {
    return TrafficSignalNode(
      id: id,
      junctionName: junctionName,
      location: location ?? this.location,
      currentState: currentState ?? this.currentState,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      totalCycleSeconds: totalCycleSeconds,
      greenDuration: greenDuration ?? this.greenDuration,
      yellowDuration: yellowDuration ?? this.yellowDuration,
      redDuration: redDuration ?? this.redDuration,
      greenWaveTargetSpeedKmH: greenWaveTargetSpeedKmH,
      laneSignals: laneSignals ?? this.laneSignals,
      routeProgress: routeProgress ?? this.routeProgress,
      roadPolyline: roadPolyline ?? this.roadPolyline,
      intersectionPolylines: intersectionPolylines ?? this.intersectionPolylines,
      roadClass: roadClass ?? this.roadClass,
      approachBearing: approachBearing ?? this.approachBearing,
    );
  }
}
