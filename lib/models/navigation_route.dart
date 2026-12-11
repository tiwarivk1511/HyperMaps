import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'traffic_signal.dart';
import 'lane_info.dart';
import 'speed_camera.dart';
import 'poi_marker.dart';
import 'road_incident.dart';

enum TravelMode {
  drive,
  evEco,
  twoWheeler,
  walk,
  transit,
}

extension TravelModeDetails on TravelMode {
  String get label {
    switch (this) {
      case TravelMode.drive:
        return "Drive";
      case TravelMode.evEco:
        return "EV Eco";
      case TravelMode.twoWheeler:
        return "2-Wheeler";
      case TravelMode.walk:
        return "Walk";
      case TravelMode.transit:
        return "Transit";
    }
  }

  IconData get icon {
    switch (this) {
      case TravelMode.drive:
        return Icons.directions_car_rounded;
      case TravelMode.evEco:
        return Icons.electric_car_rounded;
      case TravelMode.twoWheeler:
        return Icons.two_wheeler_rounded;
      case TravelMode.walk:
        return Icons.directions_walk_rounded;
      case TravelMode.transit:
        return Icons.directions_transit_rounded;
    }
  }

  String get osrmProfile {
    switch (this) {
      case TravelMode.drive:
      case TravelMode.evEco:
        return "driving";
      case TravelMode.twoWheeler:
        return "bike";
      case TravelMode.walk:
        return "foot";
      case TravelMode.transit:
        return "driving";
    }
  }
}

enum CongestionLevel {
  freeFlow, // Green
  moderate, // Yellow
  heavy, // Red
  gridlock, // Dark Red
}

extension CongestionColor on CongestionLevel {
  Color get color {
    switch (this) {
      case CongestionLevel.freeFlow:
        return const Color(0xFF00E676);
      case CongestionLevel.moderate:
        return const Color(0xFFFFD600);
      case CongestionLevel.heavy:
        return const Color(0xFFFF2D55);
      case CongestionLevel.gridlock:
        return const Color(0xFFB71C1C);
    }
  }

  String get label {
    switch (this) {
      case CongestionLevel.freeFlow:
        return "Free Flow";
      case CongestionLevel.moderate:
        return "Moderate";
      case CongestionLevel.heavy:
        return "Heavy";
      case CongestionLevel.gridlock:
        return "Gridlock";
    }
  }
}

class RouteSegment {
  final List<LatLng> points;
  final CongestionLevel congestion;
  final double lengthKm;

  const RouteSegment({
    required this.points,
    required this.congestion,
    required this.lengthKm,
  });
}

class NavigationStep {
  final String instruction;
  final String roadName;
  final LatLng location;
  final String distanceText;
  final IconData icon;
  final JunctionLaneGuidance? laneGuidance;
  final double routeProgress;

  const NavigationStep({
    required this.instruction,
    this.roadName = "",
    required this.location,
    required this.distanceText,
    required this.icon,
    this.laneGuidance,
    this.routeProgress = 0.0,
  });
}

class NavigationRoute {
  final String id;
  final String city;
  final String name;
  final String originName;
  final String destinationName;
  final String routeBadge; // e.g. "Green Wave", "Fastest", "Avoid Traffic"
  final String tagline;
  final TravelMode travelMode;
  final double totalDistanceKm;
  final int totalDurationMins;
  final int tollCostUsd;
  final bool hasTolls;
  final bool usesHighway;
  final List<RouteSegment> segments;
  final List<TrafficSignalNode> trafficSignals;
  final List<SpeedCamera> speedCameras;
  final List<NavigationStep> steps;
  final List<PoiMarker> pois;
  final List<RoadIncident> incidents;

  const NavigationRoute({
    required this.id,
    required this.city,
    required this.name,
    this.originName = "Current Origin",
    this.destinationName = "Destination",
    required this.routeBadge,
    required this.tagline,
    this.travelMode = TravelMode.drive,
    required this.totalDistanceKm,
    required this.totalDurationMins,
    this.tollCostUsd = 0,
    this.hasTolls = false,
    this.usesHighway = true,
    required this.segments,
    required this.trafficSignals,
    required this.speedCameras,
    required this.steps,
    this.pois = const [],
    this.incidents = const [],
  });

  List<LatLng> get allPoints {
    final List<LatLng> points = [];
    for (final seg in segments) {
      for (final pt in seg.points) {
        if (points.isEmpty || points.last != pt) {
          points.add(pt);
        }
      }
    }
    return points;
  }

  NavigationRoute copyWith({
    List<PoiMarker>? pois,
    List<RoadIncident>? incidents,
  }) {
    return NavigationRoute(
      id: id,
      city: city,
      name: name,
      originName: originName,
      destinationName: destinationName,
      routeBadge: routeBadge,
      tagline: tagline,
      travelMode: travelMode,
      totalDistanceKm: totalDistanceKm,
      totalDurationMins: totalDurationMins,
      tollCostUsd: tollCostUsd,
      hasTolls: hasTolls,
      usesHighway: usesHighway,
      segments: segments,
      trafficSignals: trafficSignals,
      speedCameras: speedCameras,
      steps: steps,
      pois: pois ?? this.pois,
      incidents: incidents ?? this.incidents,
    );
  }
}
