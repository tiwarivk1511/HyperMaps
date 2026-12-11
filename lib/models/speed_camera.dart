import 'package:latlong2/latlong.dart';

enum CameraType {
  speedTrap, // Fixed speed camera
  redLightCamera, // Intersection red-light violation camera
  sectionSpeed, // Average section speed enforcement zone
  busLaneCamera, // Bus lane enforcement camera
  illegalCapture, // Solid-line / illegal lane change AI camera
}

extension CameraTypeLabel on CameraType {
  String get displayLabel {
    switch (this) {
      case CameraType.speedTrap:
        return "Fixed Speed Radar";
      case CameraType.redLightCamera:
        return "Red-Light Enforcement";
      case CameraType.sectionSpeed:
        return "Section Avg Speed Zone";
      case CameraType.busLaneCamera:
        return "Bus Lane Camera";
      case CameraType.illegalCapture:
        return "AI Lane Enforcement";
    }
  }
}

class SpeedCamera {
  final String id;
  final CameraType type;
  final int speedLimitKmH;
  final LatLng location;
  final String title;
  final String subtext;
  final int sectionLengthMeters;
  final double routeProgress;

  const SpeedCamera({
    required this.id,
    required this.type,
    required this.speedLimitKmH,
    required this.location,
    required this.title,
    required this.subtext,
    this.sectionLengthMeters = 0,
    this.routeProgress = 0.0,
  });
}
