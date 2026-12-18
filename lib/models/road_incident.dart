import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

enum IncidentType {
  accident,
  roadwork,
  diversion,
  roadClosure,
  policeRadar,
  heavyTraffic,
  hazard,
  laneClosure,
}

extension IncidentTypeDetails on IncidentType {
  String get label {
    switch (this) {
      case IncidentType.accident:
        return "Collision Ahead";
      case IncidentType.roadwork:
        return "Road Construction";
      case IncidentType.diversion:
        return "Road Diversion";
      case IncidentType.roadClosure:
        return "Road Closed";
      case IncidentType.policeRadar:
        return "Mobile Radar";
      case IncidentType.heavyTraffic:
        return "Sudden Slowdown";
      case IncidentType.hazard:
        return "Road Hazard";
      case IncidentType.laneClosure:
        return "Lane Closed";
    }
  }

  bool get isDiversionOrClosure =>
      this == IncidentType.diversion ||
      this == IncidentType.roadClosure ||
      this == IncidentType.roadwork ||
      this == IncidentType.laneClosure;

  IconData get icon {
    switch (this) {
      case IncidentType.accident:
        return Icons.car_crash_rounded;
      case IncidentType.roadwork:
        return Icons.construction_rounded;
      case IncidentType.diversion:
        return Icons.alt_route_rounded;
      case IncidentType.roadClosure:
        return Icons.block_rounded;
      case IncidentType.policeRadar:
        return Icons.local_police_rounded;
      case IncidentType.heavyTraffic:
        return Icons.traffic_rounded;
      case IncidentType.hazard:
        return Icons.warning_amber_rounded;
      case IncidentType.laneClosure:
        return Icons.do_not_disturb_on_rounded;
    }
  }

  Color get color {
    switch (this) {
      case IncidentType.accident:
        return const Color(0xFFFF2D55);
      case IncidentType.roadwork:
        return const Color(0xFFFF9100);
      case IncidentType.diversion:
        return const Color(0xFFFFB300);
      case IncidentType.roadClosure:
        return const Color(0xFFFF1744);
      case IncidentType.policeRadar:
        return const Color(0xFF00E5FF);
      case IncidentType.heavyTraffic:
        return const Color(0xFFFFD600);
      case IncidentType.hazard:
        return const Color(0xFFFFAB00);
      case IncidentType.laneClosure:
        return const Color(0xFFFF5252);
    }
  }
}

class RoadIncident {
  final String id;
  final IncidentType type;
  final LatLng location;
  final String description;
  final DateTime reportedAt;
  final int confirmations;
  final double routeProgress;
  final String roadName;
  final String detourInstruction;
  final int affectedLengthMeters;
  final bool isOfficialOsm;
  final List<LatLng> affectedPolyline;

  const RoadIncident({
    required this.id,
    required this.type,
    required this.location,
    required this.description,
    required this.reportedAt,
    this.confirmations = 1,
    this.routeProgress = 0.0,
    this.roadName = '',
    this.detourInstruction = '',
    this.affectedLengthMeters = 0,
    this.isOfficialOsm = false,
    this.affectedPolyline = const [],
  });

  Map<String, dynamic> toGeoJsonFeature() {
    if (affectedPolyline.length >= 2) {
      return {
        'type': 'Feature',
        'properties': {
          'feature_type': type.name,
          'id': id,
          'description': description,
          'road_name': roadName,
          'detour_instruction': detourInstruction,
          'official_osm': isOfficialOsm,
        },
        'geometry': {
          'type': 'LineString',
          'coordinates': affectedPolyline
              .map((p) => [p.longitude, p.latitude])
              .toList(),
        },
      };
    }
    return {
      'type': 'Feature',
      'properties': {
        'feature_type': type.name,
        'id': id,
        'description': description,
        'road_name': roadName,
        'detour_instruction': detourInstruction,
        'official_osm': isOfficialOsm,
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [location.longitude, location.latitude],
      },
    };
  }

  RoadIncident copyWith({
    LatLng? location,
    int? confirmations,
    double? routeProgress,
    String? roadName,
    String? detourInstruction,
    int? affectedLengthMeters,
    DateTime? reportedAt,
    List<LatLng>? affectedPolyline,
  }) {
    return RoadIncident(
      id: id,
      type: type,
      location: location ?? this.location,
      description: description,
      reportedAt: reportedAt ?? this.reportedAt,
      confirmations: confirmations ?? this.confirmations,
      routeProgress: routeProgress ?? this.routeProgress,
      roadName: roadName ?? this.roadName,
      detourInstruction: detourInstruction ?? this.detourInstruction,
      affectedLengthMeters: affectedLengthMeters ?? this.affectedLengthMeters,
      isOfficialOsm: isOfficialOsm,
      affectedPolyline: affectedPolyline ?? this.affectedPolyline,
    );
  }
}
