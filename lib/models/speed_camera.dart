import 'package:latlong2/latlong.dart';

enum CameraType {
  speedTrap, // Fixed speed camera
  hiddenSpeedCamera, // Concealed / mobile / unmarked / gantry ALPR speed trap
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
      case CameraType.hiddenSpeedCamera:
        return "Hidden Speed Camera";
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

  bool get isHiddenType =>
      this == CameraType.hiddenSpeedCamera || this == CameraType.illegalCapture;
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
  final String roadName;
  final String direction;
  final DateTime? lastVerifiedAt;
  final bool isActive;
  final bool isHidden;
  final String enforcementMethod;
  final int confidencePercent;

  const SpeedCamera({
    required this.id,
    required this.type,
    required this.speedLimitKmH,
    required this.location,
    required this.title,
    required this.subtext,
    this.sectionLengthMeters = 0,
    this.routeProgress = 0.0,
    this.roadName = '',
    this.direction = 'All Lanes',
    this.lastVerifiedAt,
    this.isActive = true,
    this.isHidden = false,
    this.enforcementMethod = 'Fixed Radar',
    this.confidencePercent = 96,
  });

  bool get isConcealed => isHidden || type.isHiddenType;

  SpeedCamera copyWith({
    LatLng? location,
    double? routeProgress,
    int? speedLimitKmH,
    String? roadName,
    DateTime? lastVerifiedAt,
    bool? isActive,
    bool? isHidden,
    String? enforcementMethod,
    int? confidencePercent,
  }) {
    return SpeedCamera(
      id: id,
      type: type,
      speedLimitKmH: speedLimitKmH ?? this.speedLimitKmH,
      location: location ?? this.location,
      title: title,
      subtext: subtext,
      sectionLengthMeters: sectionLengthMeters,
      routeProgress: routeProgress ?? this.routeProgress,
      roadName: roadName ?? this.roadName,
      direction: direction,
      lastVerifiedAt: lastVerifiedAt ?? this.lastVerifiedAt,
      isActive: isActive ?? this.isActive,
      isHidden: isHidden ?? this.isHidden,
      enforcementMethod: enforcementMethod ?? this.enforcementMethod,
      confidencePercent: confidencePercent ?? this.confidencePercent,
    );
  }
}
