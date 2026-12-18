import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/traffic_signal.dart';

class GreenWaveAdvisory {
  final int minSpeedKmH;
  final int maxSpeedKmH;
  final int recommendedSpeedKmH;
  final int waitCycles; // 0 = pass on current/next green without stopping
  final String adviceText;

  const GreenWaveAdvisory({
    required this.minSpeedKmH,
    required this.maxSpeedKmH,
    required this.recommendedSpeedKmH,
    required this.waitCycles,
    required this.adviceText,
  });
}

class TrafficSignalService {
  Timer? _timer;
  final List<TrafficSignalNode> _activeSignals = [];
  VoidCallback? _onSignalTick;

  List<TrafficSignalNode> get activeSignals => List.unmodifiable(_activeSignals);

  void initializeSignals(List<TrafficSignalNode> signals, VoidCallback onTick) {
    _activeSignals
      ..clear()
      ..addAll(signals);
    _onSignalTick = onTick;
    if (_activeSignals.isEmpty) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _startTimer();
  }

  /// Updates active signals while preserving smooth countdown continuity for matching IDs.
  void mergeSignalsPreservingLiveState(
    List<TrafficSignalNode> signals,
    VoidCallback onTick,
  ) {
    final existingById = {for (final s in _activeSignals) s.id: s};
    final merged = signals.map((sig) {
      final prev = existingById[sig.id];
      if (prev != null) {
        return sig.copyWith(
          currentState: prev.currentState,
          remainingSeconds: prev.remainingSeconds,
          laneSignals: prev.laneSignals.isNotEmpty ? prev.laneSignals : sig.laneSignals,
        );
      }
      return sig;
    }).toList();
    initializeSignals(merged, onTick);
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      _tickSignals();
    });
  }

  void _tickSignals() {
    for (int i = 0; i < _activeSignals.length; i++) {
      final sig = _activeSignals[i];
      int remaining = sig.remainingSeconds - 1;
      SignalLightState newState = sig.currentState;

      if (remaining <= 0) {
        switch (sig.currentState) {
          case SignalLightState.green:
            newState = SignalLightState.yellow;
            remaining = sig.yellowDuration;
            break;
          case SignalLightState.yellow:
            newState = SignalLightState.red;
            remaining = sig.redDuration;
            break;
          case SignalLightState.red:
            newState = SignalLightState.green;
            remaining = sig.greenDuration;
            break;
        }
      }

      // Tick each independent lane signal (Left, Straight, Right)
      final updatedLaneSignals = sig.laneSignals.map((lane) {
        int laneRem = lane.remainingSeconds - 1;
        SignalLightState laneState = lane.state;
        if (laneRem <= 0) {
          switch (lane.state) {
            case SignalLightState.green:
              laneState = SignalLightState.yellow;
              laneRem = lane.yellowDuration;
              break;
            case SignalLightState.yellow:
              laneState = SignalLightState.red;
              laneRem = lane.redDuration;
              break;
            case SignalLightState.red:
              laneState = SignalLightState.green;
              laneRem = lane.greenDuration;
              break;
          }
        }
        return lane.copyWith(state: laneState, remainingSeconds: laneRem);
      }).toList();

      _activeSignals[i] = sig.copyWith(
        currentState: newState,
        remainingSeconds: remaining,
        laneSignals: updatedLaneSignals,
      );
    }

    _onSignalTick?.call();
  }

  /// Calculates Green Wave speed band and waiting cycle estimation.
  GreenWaveAdvisory calculateGreenWaveAdvisory(
    TrafficSignalNode signal,
    int distanceMeters,
    int currentSpeedKmH,
  ) {
    if (distanceMeters <= 15) {
      if (signal.currentState == SignalLightState.green) {
        return const GreenWaveAdvisory(
          minSpeedKmH: 30,
          maxSpeedKmH: 50,
          recommendedSpeedKmH: 40,
          waitCycles: 0,
          adviceText: "Clear intersection now",
        );
      }
      return const GreenWaveAdvisory(
        minSpeedKmH: 0,
        maxSpeedKmH: 0,
        recommendedSpeedKmH: 0,
        waitCycles: 1,
        adviceText: "Hold at stop line",
      );
    }

    final speedMps = (currentSpeedKmH > 10 ? currentSpeedKmH : 42) / 3.6;
    final etaSeconds = distanceMeters / speedMps;

    int waitCycles = 0;
    double targetSeconds;

    if (signal.currentState == SignalLightState.green) {
      if (etaSeconds <= signal.remainingSeconds - 1) {
        targetSeconds = signal.remainingSeconds.toDouble();
        waitCycles = 0;
      } else {
        targetSeconds = signal.remainingSeconds + signal.yellowDuration + signal.redDuration + 4.0;
        waitCycles = 1;
      }
    } else if (signal.currentState == SignalLightState.red) {
      targetSeconds = signal.remainingSeconds + 2.0;
      waitCycles = 0;
    } else {
      targetSeconds = signal.remainingSeconds + signal.redDuration + 3.0;
      waitCycles = 1;
    }

    if (targetSeconds <= 1) targetSeconds = 10;

    final idealKmH = ((distanceMeters / targetSeconds) * 3.6).round().clamp(25, 65);
    final minBand = (idealKmH - 4).clamp(20, 60);
    final maxBand = (idealKmH + 5).clamp(minBand + 4, 70);

    final String adviceText = waitCycles == 0
        ? (signal.currentState == SignalLightState.green
            ? "Pass on current green"
            : "Glide to hit green light")
        : "Expect 1 red cycle";

    return GreenWaveAdvisory(
      minSpeedKmH: minBand,
      maxSpeedKmH: maxBand,
      recommendedSpeedKmH: idealKmH,
      waitCycles: waitCycles,
      adviceText: adviceText,
    );
  }

  void dispose() {
    _timer?.cancel();
  }
}
