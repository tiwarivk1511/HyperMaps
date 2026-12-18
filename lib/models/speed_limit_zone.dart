import 'package:latlong2/latlong.dart';

class SpeedLimitZone {
  final String id;
  final String roadName;
  final int speedLimitKmH;
  final LatLng location;
  final double routeProgress;
  final String source;
  final DateTime updatedAt;
  final bool isSchoolOrHospitalZone;

  const SpeedLimitZone({
    required this.id,
    required this.roadName,
    required this.speedLimitKmH,
    required this.location,
    required this.routeProgress,
    required this.source,
    required this.updatedAt,
    this.isSchoolOrHospitalZone = false,
  });

  SpeedLimitZone copyWith({
    LatLng? location,
    double? routeProgress,
    int? speedLimitKmH,
    DateTime? updatedAt,
  }) {
    return SpeedLimitZone(
      id: id,
      roadName: roadName,
      speedLimitKmH: speedLimitKmH ?? this.speedLimitKmH,
      location: location ?? this.location,
      routeProgress: routeProgress ?? this.routeProgress,
      source: source,
      updatedAt: updatedAt ?? this.updatedAt,
      isSchoolOrHospitalZone: isSchoolOrHospitalZone,
    );
  }
}
