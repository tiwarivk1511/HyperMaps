import 'package:latlong2/latlong.dart';

enum SignalLightState {
  red,
  yellow,
  green,
}

class LaneSignalState {
  final String laneName; // e.g. "Left", "Straight", "Right"
  final SignalLightState state;
  final int remainingSeconds;
  final int greenDuration;
  final int yellowDuration;
  final int redDuration;

  const LaneSignalState({
    required this.laneName,
    required this.state,
    required this.remainingSeconds,
    this.greenDuration = 25,
    this.yellowDuration = 3,
    this.redDuration = 28,
  });

  LaneSignalState copyWith({
    SignalLightState? state,
    int? remainingSeconds,
    int? greenDuration,
    int? yellowDuration,
    int? redDuration,
  }) {
    return LaneSignalState(
      laneName: laneName,
      state: state ?? this.state,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      greenDuration: greenDuration ?? this.greenDuration,
      yellowDuration: yellowDuration ?? this.yellowDuration,
      redDuration: redDuration ?? this.redDuration,
    );
  }
}

class TrafficSignalNode {
  final String id;
  final String junctionName;
  final LatLng location;
  final SignalLightState currentState;
  final int remainingSeconds;
  final int totalCycleSeconds;
  final int greenDuration;
  final int yellowDuration;
  final int redDuration;
  final int greenWaveTargetSpeedKmH;
  final List<LaneSignalState> laneSignals;
  final double routeProgress; // 0.0 - 1.0 position along the route

  const TrafficSignalNode({
    required this.id,
    required this.junctionName,
    required this.location,
    required this.currentState,
    required this.remainingSeconds,
    required this.totalCycleSeconds,
    this.greenDuration = 30,
    this.yellowDuration = 3,
    this.redDuration = 27,
    this.greenWaveTargetSpeedKmH = 45,
    required this.laneSignals,
    this.routeProgress = 0.0,
  });

  int get currentPhaseDuration {
    switch (currentState) {
      case SignalLightState.green:
        return greenDuration;
      case SignalLightState.yellow:
        return yellowDuration;
      case SignalLightState.red:
        return redDuration;
    }
  }

  double get phaseProgress {
    final total = currentPhaseDuration;
    if (total <= 0) return 0.0;
    return (remainingSeconds / total).clamp(0.0, 1.0);
  }

  TrafficSignalNode copyWith({
    SignalLightState? currentState,
    int? remainingSeconds,
    List<LaneSignalState>? laneSignals,
    double? routeProgress,
    int? greenDuration,
    int? yellowDuration,
    int? redDuration,
  }) {
    return TrafficSignalNode(
      id: id,
      junctionName: junctionName,
      location: location,
      currentState: currentState ?? this.currentState,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      totalCycleSeconds: totalCycleSeconds,
      greenDuration: greenDuration ?? this.greenDuration,
      yellowDuration: yellowDuration ?? this.yellowDuration,
      redDuration: redDuration ?? this.redDuration,
      greenWaveTargetSpeedKmH: greenWaveTargetSpeedKmH,
      laneSignals: laneSignals ?? this.laneSignals,
      routeProgress: routeProgress ?? this.routeProgress,
    );
  }
}
