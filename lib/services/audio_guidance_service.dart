import 'package:flutter/foundation.dart';
import 'translation_service.dart';

enum VoiceAlertSeverity {
  info,
  greenWave,
  warning,
  critical,
}

class VoiceAnnouncement {
  final String text;
  final VoiceAlertSeverity severity;
  final DateTime timestamp;

  const VoiceAnnouncement({
    required this.text,
    required this.severity,
    required this.timestamp,
  });
}

class AudioGuidanceService {
  bool isMuted = false;
  String? lastSpeechPrompt;
  DateTime? _lastPromptTime;
  VoiceAnnouncement? _latestAnnouncement;
  VoiceAnnouncement? get latestAnnouncement => _latestAnnouncement;

  TranslationService? _translationService;
  VoidCallback? _onAnnouncement;

  void attach({
    required TranslationService translationService,
    required VoidCallback onAnnouncement,
  }) {
    _translationService = translationService;
    _onAnnouncement = onAnnouncement;
  }

  void detach() {
    _onAnnouncement = null;
    _translationService = null;
  }

  Future<void> announce(
    String englishText, {
    VoiceAlertSeverity severity = VoiceAlertSeverity.info,
  }) async {
    if (isMuted) return;

    if (lastSpeechPrompt == englishText &&
        _lastPromptTime != null &&
        DateTime.now().difference(_lastPromptTime!).inSeconds < 4) {
      return;
    }

    lastSpeechPrompt = englishText;
    _lastPromptTime = DateTime.now();

    final localized = _translationService != null
        ? await _translationService!.translateAsync(englishText)
        : englishText;

    _latestAnnouncement = VoiceAnnouncement(
      text: localized,
      severity: severity,
      timestamp: DateTime.now(),
    );
    _onAnnouncement?.call();

    if (kDebugMode) {
      debugPrint("🔊 [VOICE GUIDANCE]: $localized");
    }
  }

  void toggleMute() {
    isMuted = !isMuted;
    if (isMuted) {
      _latestAnnouncement = null;
    }
    _onAnnouncement?.call();
  }

  void clearAnnouncement() {
    _latestAnnouncement = null;
    _onAnnouncement?.call();
  }

  void playSignalChime({required bool turningGreen}) {
    if (isMuted) return;
    if (turningGreen) {
      announce(
        "Signal turning green in 3 seconds! Get ready to proceed.",
        severity: VoiceAlertSeverity.greenWave,
      );
    } else {
      announce(
        "Traffic signal red ahead. Slow down smoothly.",
        severity: VoiceAlertSeverity.warning,
      );
    }
  }

  void playSpeedCameraWarning(int speedLimitKmH, int currentSpeedKmH) {
    if (isMuted) return;
    if (currentSpeedKmH > speedLimitKmH) {
      announce(
        "Caution! Speed camera ahead. Speed limit $speedLimitKmH km/h.",
        severity: VoiceAlertSeverity.critical,
      );
    } else {
      announce(
        "Speed camera ahead. Speed limit $speedLimitKmH km/h.",
        severity: VoiceAlertSeverity.warning,
      );
    }
  }
}
