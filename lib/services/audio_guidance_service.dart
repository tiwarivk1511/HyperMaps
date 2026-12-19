import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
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
  bool isSpeaking = false;
  String? lastSpeechPrompt;
  String? activeVoiceName;
  DateTime? _lastPromptTime;
  VoiceAnnouncement? _latestAnnouncement;
  VoiceAnnouncement? get latestAnnouncement => _latestAnnouncement;

  TranslationService? _translationService;
  VoidCallback? _onAnnouncement;

  FlutterTts? _tts;
  bool _ttsEnabled = false;
  bool _ttsInitialized = false;
  String _currentLocale = 'en-IN';
  Future<void>? _ttsInitFuture;

  static const Map<String, String> _ttsLocales = {
    'en': 'en-IN',
    'hi': 'hi-IN',
    'ta': 'ta-IN',
    'te': 'te-IN',
    'bn': 'bn-IN',
    'mr': 'mr-IN',
    'gu': 'gu-IN',
    'kn': 'kn-IN',
    'ml': 'ml-IN',
    'pa': 'pa-IN',
  };

  void attach({
    required TranslationService translationService,
    required VoidCallback onAnnouncement,
    bool enableTts = true,
  }) {
    _translationService = translationService;
    _onAnnouncement = onAnnouncement;
    _ttsEnabled = enableTts;
    if (_ttsEnabled) {
      unawaited(_ensureTtsInitialized(translationService.currentLanguageCode));
    }
  }

  void detach() {
    _onAnnouncement = null;
    _translationService = null;
    if (_ttsEnabled && _tts != null) {
      try {
        unawaited(_tts!.stop());
      } catch (_) {}
    }
  }

  Future<void> _ensureTtsInitialized(String langCode) async {
    if (!_ttsEnabled) return;
    if (_ttsInitialized) return;
    if (_ttsInitFuture != null) {
      await _ttsInitFuture;
      return;
    }

    _ttsInitFuture = () async {
      try {
        final tts = FlutterTts();
        _tts = tts;

        tts.setStartHandler(() {
          isSpeaking = true;
          _onAnnouncement?.call();
        });
        tts.setCompletionHandler(() {
          isSpeaking = false;
          _onAnnouncement?.call();
        });
        tts.setCancelHandler(() {
          isSpeaking = false;
          _onAnnouncement?.call();
        });
        tts.setErrorHandler((_) {
          isSpeaking = false;
          _onAnnouncement?.call();
        });

        await tts.awaitSpeakCompletion(false);
        // Natural, clear navigation cadence
        await tts.setVolume(1.0);
        await tts.setSpeechRate(kIsWeb ? 0.98 : 0.50);
        await tts.setPitch(1.02);

        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
          await tts.setSharedInstance(true);
          await tts.setIosAudioCategory(
            IosTextToSpeechAudioCategory.playback,
            [
              IosTextToSpeechAudioCategoryOptions.duckOthers,
              IosTextToSpeechAudioCategoryOptions
                  .interruptSpokenAudioAndMixWithOthers,
              IosTextToSpeechAudioCategoryOptions.allowBluetooth,
              IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
            ],
            IosTextToSpeechAudioMode.voicePrompt,
          );
        }

        _ttsInitialized = true;
        await syncLanguage(langCode);
      } catch (e) {
        if (kDebugMode) {
          debugPrint('TTS initialization fallback: $e');
        }
      }
    }();

    await _ttsInitFuture;
  }

  Future<void> syncLanguage(String langCode) async {
    final targetLocale = _ttsLocales[langCode] ?? 'en-US';
    _currentLocale = targetLocale;
    if (!_ttsEnabled || _tts == null) return;

    try {
      final isWindowsDesktop =
          !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
      String chosenLocale = targetLocale;
      if (!isWindowsDesktop) {
        dynamic available = await _tts!.isLanguageAvailable(targetLocale);
        if (available != true) {
          final fallback = langCode == 'en' ? 'en-US' : '$langCode-IN';
          final fallbackAvailable = await _tts!.isLanguageAvailable(fallback);
          if (fallbackAvailable == true) {
            chosenLocale = fallback;
          } else if (langCode != 'en') {
            final shortAvailable = await _tts!.isLanguageAvailable(langCode);
            if (shortAvailable == true) {
              chosenLocale = langCode;
            }
          }
        }
      }

      await _tts!.setLanguage(chosenLocale);
      _currentLocale = chosenLocale;
      if (!isWindowsDesktop) {
        await _selectBestNaturalVoice(chosenLocale, langCode);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('TTS language sync fallback ($targetLocale): $e');
      }
    }
  }

  Future<void> _selectBestNaturalVoice(String locale, String langCode) async {
    if (_tts == null || kIsWeb) return;
    try {
      final rawVoices = await _tts!.getVoices;
      if (rawVoices is! List || rawVoices.isEmpty) return;

      Map<String, String>? bestVoice;
      int bestScore = -1;

      for (final item in rawVoices) {
        if (item is! Map) continue;
        final name = (item['name'] ?? '').toString();
        final vLocale = (item['locale'] ?? '').toString();
        if (name.isEmpty || vLocale.isEmpty) continue;

        final vLocaleNorm = vLocale.toLowerCase().replaceAll('_', '-');
        final targetNorm = locale.toLowerCase();
        if (!vLocaleNorm.startsWith(langCode.toLowerCase())) continue;

        int score = 0;
        if (vLocaleNorm == targetNorm) score += 20;
        final lowerName = name.toLowerCase();
        if (lowerName.contains('neural') || lowerName.contains('natural')) {
          score += 30;
        }
        if (lowerName.contains('enhanced') || lowerName.contains('premium')) {
          score += 25;
        }
        if (lowerName.contains('network')) score += 18;
        if (lowerName.contains('google') || lowerName.contains('microsoft')) {
          score += 12;
        }
        if (lowerName.contains('wavenet')) score += 22;

        if (score > bestScore) {
          bestScore = score;
          bestVoice = {
            'name': name,
            'locale': vLocale,
          };
        }
      }

      if (bestVoice != null) {
        await _tts!.setVoice(bestVoice);
        activeVoiceName = bestVoice['name'];
      }
    } catch (_) {
      // Some desktop/browser engines do not expose getVoices/setVoice; safe to ignore.
    }
  }

  /// Normalizes navigation abbreviations into natural spoken phrases for TTS.
  static String formatForSpeech(String text, {String langCode = 'en'}) {
    var spoken = text.trim();
    if (spoken.isEmpty) return spoken;

    spoken = spoken.replaceAll('·', ', ').replaceAll('|', ', ');

    if (langCode == 'en') {
      spoken = spoken
          .replaceAllMapped(
            RegExp(r'\b(\d+(?:\.\d+)?)\s*km/h\b', caseSensitive: false),
            (m) => '${m.group(1)} kilometers per hour',
          )
          .replaceAllMapped(
            RegExp(r'\b(\d+(?:\.\d+)?)\s*km\b', caseSensitive: false),
            (m) => '${m.group(1)} kilometers',
          )
          .replaceAllMapped(
            RegExp(r'\b(\d+)\s*m\b'),
            (m) => '${m.group(1)} meters',
          )
          .replaceAllMapped(
            RegExp(r'\b(\d+)\s*s\b'),
            (m) => '${m.group(1)} seconds',
          )
          .replaceAll(RegExp(r'\bETA\b'), 'estimated arrival')
          .replaceAll('&', ' and ');
    }

    return spoken.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }

  Future<void> announce(
    String englishText, {
    VoiceAlertSeverity severity = VoiceAlertSeverity.info,
    bool interrupt = false,
  }) async {
    if (isMuted) return;

    if (!interrupt &&
        lastSpeechPrompt == englishText &&
        _lastPromptTime != null &&
        DateTime.now().difference(_lastPromptTime!).inSeconds < 4) {
      return;
    }

    lastSpeechPrompt = englishText;
    _lastPromptTime = DateTime.now();

    final langCode = _translationService?.currentLanguageCode ?? 'en';
    final localized = _translationService != null
        ? await _translationService!.translateAsync(englishText)
        : englishText;

    _latestAnnouncement = VoiceAnnouncement(
      text: localized,
      severity: severity,
      timestamp: DateTime.now(),
    );
    _onAnnouncement?.call();

    await _speakText(
      localized,
      langCode: langCode,
      interrupt: interrupt || severity == VoiceAlertSeverity.critical,
    );

    if (kDebugMode) {
      debugPrint("🔊 [VOICE GUIDANCE | $_currentLocale]: $localized");
    }
  }

  Future<void> _speakText(
    String text, {
    required String langCode,
    bool interrupt = false,
  }) async {
    if (!_ttsEnabled || isMuted) return;
    try {
      await _ensureTtsInitialized(langCode);
      if (_tts == null || isMuted) return;

      if (interrupt || isSpeaking) {
        await _tts!.stop();
      }
      final spoken = formatForSpeech(text, langCode: langCode);
      if (spoken.isNotEmpty) {
        isSpeaking = true;
        _onAnnouncement?.call();
        await _tts!.speak(spoken);
      }
    } catch (e) {
      isSpeaking = false;
      if (kDebugMode) {
        debugPrint('TTS speak fallback: $e');
      }
    }
  }

  Future<void> replayLatestAnnouncement() async {
    final current = _latestAnnouncement;
    if (current == null || isMuted) return;
    final langCode = _translationService?.currentLanguageCode ?? 'en';
    await _speakText(current.text, langCode: langCode, interrupt: true);
  }

  Future<void> stopSpeaking() async {
    isSpeaking = false;
    if (_ttsEnabled && _tts != null) {
      try {
        await _tts!.stop();
      } catch (_) {}
    }
    _onAnnouncement?.call();
  }

  void toggleMute() {
    isMuted = !isMuted;
    if (isMuted) {
      _latestAnnouncement = null;
      unawaited(stopSpeaking());
    }
    _onAnnouncement?.call();
  }

  void clearAnnouncement() {
    _latestAnnouncement = null;
    unawaited(stopSpeaking());
    _onAnnouncement?.call();
  }

  void announceManeuver(String instruction, int distanceMeters) {
    if (isMuted) return;
    final cleanInstr = instruction.trim();
    if (cleanInstr.isEmpty) return;

    if (distanceMeters <= 75) {
      announce(
        "Now, $cleanInstr.",
        severity: VoiceAlertSeverity.info,
        interrupt: true,
      );
    } else {
      final rounded = ((distanceMeters + 25) ~/ 50) * 50;
      announce(
        "In $rounded meters, $cleanInstr.",
        severity: VoiceAlertSeverity.info,
      );
    }
  }

  void announceTollAhead(String plazaName, int distanceMeters) {
    if (isMuted) return;
    final rounded = ((distanceMeters + 25) ~/ 50) * 50;
    announce(
      "Approaching $plazaName in $rounded meters. Keep to FASTag Express lanes.",
      severity: VoiceAlertSeverity.warning,
    );
  }

  void announceIncidentAhead(String incidentLabel, int distanceMeters) {
    if (isMuted) return;
    final rounded = ((distanceMeters + 25) ~/ 50) * 50;
    announce(
      "Caution. $incidentLabel reported $rounded meters ahead.",
      severity: VoiceAlertSeverity.warning,
    );
  }

  void announceDiversionAhead({
    required String title,
    required String detourInstruction,
    required int distanceMeters,
    bool isClosure = false,
  }) {
    if (isMuted) return;
    final rounded = ((distanceMeters + 25) ~/ 50) * 50;
    final detourPart = detourInstruction.trim().isNotEmpty
        ? " $detourInstruction"
        : " Follow alternate detour route.";
    announce(
      "${isClosure ? 'Road closed' : 'Diversion'} ahead in $rounded meters. $title.$detourPart",
      severity: isClosure ? VoiceAlertSeverity.critical : VoiceAlertSeverity.warning,
      interrupt: isClosure,
    );
  }

  void announceSpeedLimitChange({
    required int newLimitKmH,
    required int distanceMeters,
    String roadName = '',
  }) {
    if (isMuted) return;
    final rounded = ((distanceMeters + 25) ~/ 50) * 50;
    final onRoad = roadName.isNotEmpty ? " on $roadName" : "";
    announce(
      "Speed limit changing to $newLimitKmH km/h in $rounded meters$onRoad.",
      severity: VoiceAlertSeverity.info,
    );
  }

  void playSignalChime({
    required bool turningGreen,
    String? junctionName,
    int? distanceMeters,
    int? remainingSeconds,
  }) {
    if (isMuted) return;
    if (turningGreen) {
      announce(
        "Signal turning green in 3 seconds! Get ready to proceed.",
        severity: VoiceAlertSeverity.greenWave,
      );
    } else {
      final where = (junctionName != null && junctionName.isNotEmpty)
          ? " at $junctionName"
          : "";
      final distPart = distanceMeters != null
          ? " in ${((distanceMeters + 10) ~/ 20) * 20} meters"
          : "";
      final timePart =
          remainingSeconds != null ? " Red for $remainingSeconds seconds." : "";
      announce(
        "Traffic signal ahead$where$distPart.$timePart Slow down smoothly.",
        severity: VoiceAlertSeverity.warning,
      );
    }
  }

  void playSpeedCameraWarning(
    int speedLimitKmH,
    int currentSpeedKmH, {
    int? distanceMeters,
    String? cameraLabel,
  }) {
    if (isMuted) return;
    final distPart = distanceMeters != null && distanceMeters > 20
        ? " in ${((distanceMeters + 25) ~/ 50) * 50} meters"
        : " ahead";
    final typeText = (cameraLabel != null && cameraLabel.isNotEmpty)
        ? cameraLabel
        : "Speed camera";
    if (currentSpeedKmH > speedLimitKmH) {
      announce(
        "Caution! $typeText$distPart. Overspeeding, reduce speed to $speedLimitKmH km/h.",
        severity: VoiceAlertSeverity.critical,
        interrupt: true,
      );
    } else {
      announce(
        "$typeText$distPart. Speed limit $speedLimitKmH km/h.",
        severity: VoiceAlertSeverity.warning,
      );
    }
  }
}
