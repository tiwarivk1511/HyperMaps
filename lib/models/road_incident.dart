import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

enum IncidentType {
  accident,
  roadwork,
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

  IconData get icon {
    switch (this) {
      case IncidentType.accident:
        return Icons.car_crash_rounded;
      case IncidentType.roadwork:
        return Icons.construction_rounded;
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

  const RoadIncident({
    required this.id,
    required this.type,
    required this.location,
    required this.description,
    required this.reportedAt,
    this.confirmations = 1,
    this.routeProgress = 0.0,
  });

  RoadIncident copyWith({int? confirmations}) {
    return RoadIncident(
      id: id,
      type: type,
      location: location,
      description: description,
      reportedAt: reportedAt,
      confirmations: confirmations ?? this.confirmations,
      routeProgress: routeProgress,
    );
  }
}
