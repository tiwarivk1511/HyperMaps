import 'dart:ui' show Color;
import 'package:latlong2/latlong.dart';

class Building3DFootprint {
  final String id;
  final List<LatLng> polygon;
  final double heightMeters;
  final double minHeightMeters;
  final String? name;
  final String? kind;
  final String? roofShape;
  final Color? wallColor;
  final Color? roofColor;
  final String? material;
  final double? minLat;
  final double? maxLat;
  final double? minLon;
  final double? maxLon;

  const Building3DFootprint({
    required this.id,
    required this.polygon,
    required this.heightMeters,
    this.minHeightMeters = 0.0,
    this.name,
    this.kind,
    this.roofShape,
    this.wallColor,
    this.roofColor,
    this.material,
    this.minLat,
    this.maxLat,
    this.minLon,
    this.maxLon,
  });
}
