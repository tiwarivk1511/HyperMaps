import 'package:latlong2/latlong.dart';
import 'navigation_route.dart';

class TrafficRoadFlow {
  final String id;
  final String roadName;
  final List<LatLng> points;
  final CongestionLevel congestion;
  final int currentSpeedKmH;
  final int freeFlowSpeedKmH;
  final DateTime updatedAt;

  const TrafficRoadFlow({
    required this.id,
    required this.roadName,
    required this.points,
    required this.congestion,
    required this.currentSpeedKmH,
    required this.freeFlowSpeedKmH,
    required this.updatedAt,
  });

  double get speedRatio =>
      freeFlowSpeedKmH > 0 ? (currentSpeedKmH / freeFlowSpeedKmH).clamp(0.0, 1.2) : 1.0;
}
