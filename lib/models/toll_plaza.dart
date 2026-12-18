import 'package:latlong2/latlong.dart';

class TollPlaza {
  final String id;
  final String name;
  final LatLng location;
  final double routeProgress;
  final String highwayName;
  final bool fastagSupported;
  final int lanesCount;

  const TollPlaza({
    required this.id,
    required this.name,
    required this.location,
    this.routeProgress = 0.0,
    this.highwayName = 'Expressway',
    this.fastagSupported = true,
    this.lanesCount = 8,
  });

  TollPlaza copyWith({
    LatLng? location,
    double? routeProgress,
    String? highwayName,
  }) {
    return TollPlaza(
      id: id,
      name: name,
      location: location ?? this.location,
      routeProgress: routeProgress ?? this.routeProgress,
      highwayName: highwayName ?? this.highwayName,
      fastagSupported: fastagSupported,
      lanesCount: lanesCount,
    );
  }
}
