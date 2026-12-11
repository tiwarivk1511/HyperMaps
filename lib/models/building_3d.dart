import 'package:latlong2/latlong.dart';

class Building3DFootprint {
  final String id;
  final List<LatLng> polygon;
  final double heightMeters;
  final String? name;
  final String? kind;

  const Building3DFootprint({
    required this.id,
    required this.polygon,
    required this.heightMeters,
    this.name,
    this.kind,
  });
}
