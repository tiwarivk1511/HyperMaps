import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'traffic_signal.dart';
import 'lane_info.dart';
import 'speed_camera.dart';
import 'speed_limit_zone.dart';
import 'poi_marker.dart';
import 'road_incident.dart';
import 'toll_plaza.dart';

enum TravelMode {
  drive,
  evEco,
  twoWheeler,
  walk,
  transit,
  rideHailing,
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
        return "Metro / Rail";
      case TravelMode.rideHailing:
        return "Ride Cab";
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
        return Icons.directions_subway_rounded;
      case TravelMode.rideHailing:
        return Icons.local_taxi_rounded;
    }
  }

  String get osrmProfile {
    switch (this) {
      case TravelMode.drive:
      case TravelMode.evEco:
      case TravelMode.rideHailing:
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

class TransitLeg {
  final String lineName;
  final String lineCode;
  final Color lineColor;
  final String modeLabel; // Walk, Metro, Train, Bus
  final String fromStop;
  final String toStop;
  final int stopCount;
  final int durationMins;
  final String nextDeparture;
  final List<String> scheduleTimes;
  final String frequencyText;
  final String platformOrGate;
  final String fareText;
  final List<LatLng> points;

  const TransitLeg({
    required this.lineName,
    required this.lineCode,
    required this.lineColor,
    required this.modeLabel,
    required this.fromStop,
    required this.toStop,
    this.stopCount = 0,
    required this.durationMins,
    this.nextDeparture = '',
    this.scheduleTimes = const [],
    this.frequencyText = '',
    this.platformOrGate = '',
    this.fareText = '',
    this.points = const [],
  });
}

class RideHailingOption {
  final String id;
  final String providerName;
  final String vehicleType;
  final int pickupEtaMins;
  final int tripDurationMins;
  final String fareEstimate;
  final String badge;
  final Color accentColor;
  final IconData icon;

  const RideHailingOption({
    required this.id,
    required this.providerName,
    required this.vehicleType,
    required this.pickupEtaMins,
    required this.tripDurationMins,
    required this.fareEstimate,
    this.badge = '',
    required this.accentColor,
    required this.icon,
  });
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
  final List<SpeedLimitZone> speedLimitZones;
  final int defaultSpeedLimitKmH;
  final DateTime? liveDataUpdatedAt;
  final List<TollPlaza> tollPlazas;
  final List<NavigationStep> steps;
  final List<PoiMarker> pois;
  final List<RoadIncident> incidents;
  final List<TransitLeg> transitLegs;
  final List<RideHailingOption> rideOptions;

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
    this.speedLimitZones = const [],
    this.defaultSpeedLimitKmH = 50,
    this.liveDataUpdatedAt,
    this.tollPlazas = const [],
    required this.steps,
    this.pois = const [],
    this.incidents = const [],
    this.transitLegs = const [],
    this.rideOptions = const [],
  });

  CongestionLevel get overallCongestion {
    double heavyKm = 0;
    double modKm = 0;
    double total = 0;
    for (final s in segments) {
      total += s.lengthKm;
      if (s.congestion == CongestionLevel.heavy || s.congestion == CongestionLevel.gridlock) {
        heavyKm += s.lengthKm;
      } else if (s.congestion == CongestionLevel.moderate) {
        modKm += s.lengthKm;
      }
    }
    if (total <= 0) return CongestionLevel.freeFlow;
    if (heavyKm / total >= 0.22) return CongestionLevel.heavy;
    if ((heavyKm + modKm) / total >= 0.28) return CongestionLevel.moderate;
    return CongestionLevel.freeFlow;
  }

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
    List<TrafficSignalNode>? trafficSignals,
    List<SpeedCamera>? speedCameras,
    List<SpeedLimitZone>? speedLimitZones,
    int? defaultSpeedLimitKmH,
    DateTime? liveDataUpdatedAt,
    List<TollPlaza>? tollPlazas,
    List<TransitLeg>? transitLegs,
    List<RideHailingOption>? rideOptions,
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
      trafficSignals: trafficSignals ?? this.trafficSignals,
      speedCameras: speedCameras ?? this.speedCameras,
      speedLimitZones: speedLimitZones ?? this.speedLimitZones,
      defaultSpeedLimitKmH: defaultSpeedLimitKmH ?? this.defaultSpeedLimitKmH,
      liveDataUpdatedAt: liveDataUpdatedAt ?? this.liveDataUpdatedAt,
      tollPlazas: tollPlazas ?? this.tollPlazas,
      steps: steps,
      pois: pois ?? this.pois,
      incidents: incidents ?? this.incidents,
      transitLegs: transitLegs ?? this.transitLegs,
      rideOptions: rideOptions ?? this.rideOptions,
    );
  }
}
