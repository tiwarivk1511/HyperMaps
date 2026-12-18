import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:translator/translator.dart';

class AppLanguage {
  final String code;
  final String englishName;
  final String nativeName;

  const AppLanguage({
    required this.code,
    required this.englishName,
    required this.nativeName,
  });
}

class TranslationService {
  static const List<AppLanguage> supportedLanguages = [
    AppLanguage(code: 'en', englishName: 'English', nativeName: 'English'),
    AppLanguage(code: 'hi', englishName: 'Hindi', nativeName: 'हिन्दी'),
    AppLanguage(code: 'zh-cn', englishName: 'Chinese', nativeName: '中文'),
    AppLanguage(code: 'ta', englishName: 'Tamil', nativeName: 'தமிழ்'),
    AppLanguage(code: 'te', englishName: 'Telugu', nativeName: 'తెలుగు'),
    AppLanguage(code: 'bn', englishName: 'Bengali', nativeName: 'বাংলা'),
    AppLanguage(code: 'mr', englishName: 'Marathi', nativeName: 'मराठी'),
    AppLanguage(code: 'gu', englishName: 'Gujarati', nativeName: 'ગુજરાતી'),
    AppLanguage(code: 'kn', englishName: 'Kannada', nativeName: 'ಕನ್ನಡ'),
    AppLanguage(code: 'ml', englishName: 'Malayalam', nativeName: 'മലയാളം'),
    AppLanguage(code: 'pa', englishName: 'Punjabi', nativeName: 'ਪੰਜਾਬੀ'),
  ];

  final GoogleTranslator _translator = GoogleTranslator();

  String _currentLanguageCode = 'en';
  String get currentLanguageCode => _currentLanguageCode;

  AppLanguage get currentLanguage => supportedLanguages.firstWhere(
        (l) => l.code == _currentLanguageCode,
        orElse: () => supportedLanguages.first,
      );

  // Cache: langCode -> { sourceEnglishText: translatedText }
  final Map<String, Map<String, String>> _cache = {};
  final Set<String> _inFlightKeys = {};

  VoidCallback? _onTranslationsUpdated;

  void setListener(VoidCallback callback) {
    _onTranslationsUpdated = callback;
  }

  /// Core UI strings pre-registered for instant batch translation when switching language
  static const List<String> coreUiStrings = [
    "Global Maps · Transit · Live Traffic",
    "Search city, route, signals, EV...",
    "Traffic Signals",
    "Speed Radars",
    "EV Charging",
    "Fuel",
    "Parking",
    "Hospitals",
    "Attractions",
    "Metro & Trains",
    "AVAILABLE ROUTES",
    "Start Drive",
    "Pause",
    "Resume",
    "Next Signal",
    "All Signals",
    "HUD Mode",
    "Distance",
    "Est. Time",
    "Signals",
    "GREEN",
    "RED",
    "YELLOW",
    "GREEN WAVE",
    "Target Speed",
    "Lane Guidance",
    "Upcoming Signals",
    "Junction Enlargement",
    "Voice Guidance",
    "Section Speed Zone",
    "Your Avg Speed",
    "Limit",
    "Pass on current green",
    "Glide to hit green light",
    "Expect 1 red cycle",
    "Clear intersection now",
    "Hold at stop line",
    "Remaining",
    "ETA",
    "2D North",
    "2D Follow",
    "3D Drive",
    "Windshield Mirror",
    "Exit HUD",
    "Destination reached! Safe driving.",
    "Signal turning green in 3 seconds! Get ready to proceed.",
    "Traffic signal red ahead. Slow down smoothly.",
    "Restaurants",
    "Directions",
    "Plan Route",
    "Origin",
    "Destination",
    "Avoid Tolls",
    "Navigate Here",
    "Add Pit-Stop",
    "Save Place",
    "Saved",
    "Share ETA",
    "Report Hazard",
    "Map Layers",
    "Map Engine",
    "Live Traffic",
    "Turn-by-Turn Steps",
    "Street / Clean",
    "Cyber Dark",
    "Satellite",
    "Terrain",
    "App Permissions Required",
    "App Permissions",
    "Allowed",
    "Allow All Permissions",
    "All Permissions Active",
    "Continue",
    "Close",
    "LIVE GPS",
    "No Tolls Ahead",
    "Free Flow",
    "Moderate Traffic",
    "Heavy Traffic",
    "Gridlock",
    "Traffic",
    "Tolls",
    "0 Signals Ahead",
    "FREE",
    "SLOW",
    "HEAVY",
    "JAM",
    "Sim",
    "Speed Limits",
    "Auto-Sync Live",
    "Radars & Diversions",
    "Radars, Speed Limits & Diversions",
    "Road Diversion",
    "Road Closed",
    "Detour / Reroute",
    "Current Limit",
    "Next Limit",
    "Radars",
    "Diversions",
    "Live Sync Ready",
    "Public Transport",
    "Ride-Hailing",
    "Book Ride",
    "Contact Details",
    "User Reviews",
  ];

  Future<void> setLanguage(String langCode) async {
    if (_currentLanguageCode == langCode) return;
    _currentLanguageCode = langCode;
    _onTranslationsUpdated?.call();

    if (langCode != 'en') {
      await preTranslateBatch(coreUiStrings, langCode);
    }
  }

  /// Synchronous lookup with lazy Google Translate trigger on cache miss
  String tr(String englishText) {
    if (_currentLanguageCode == 'en' || englishText.trim().isEmpty) {
      return englishText;
    }

    final langCache = _cache[_currentLanguageCode];
    if (langCache != null && langCache.containsKey(englishText)) {
      return langCache[englishText]!;
    }

    _translateAndCache(englishText, _currentLanguageCode);
    return englishText;
  }

  /// Explicit async translation for voice prompts & dynamic strings
  Future<String> translateAsync(String englishText) async {
    if (_currentLanguageCode == 'en' || englishText.trim().isEmpty) {
      return englishText;
    }

    final langCache = _cache[_currentLanguageCode];
    if (langCache != null && langCache.containsKey(englishText)) {
      return langCache[englishText]!;
    }

    return _translateAndCache(englishText, _currentLanguageCode);
  }

  Future<void> preTranslateBatch(List<String> texts, String langCode) async {
    if (langCode == 'en') return;

    final langCache = _cache.putIfAbsent(langCode, () => {});
    final missing = texts.where((t) => !langCache.containsKey(t)).toList();
    if (missing.isEmpty) return;

    const chunkSize = 8;
    for (int i = 0; i < missing.length; i += chunkSize) {
      final chunk = missing.sublist(i, (i + chunkSize).clamp(0, missing.length));
      await Future.wait(chunk.map((text) => _translateAndCache(text, langCode, notify: false)));
      _onTranslationsUpdated?.call();
    }
  }

  Future<String> _translateAndCache(
    String text,
    String targetLang, {
    bool notify = true,
  }) async {
    final flightKey = '$targetLang::$text';
    if (_inFlightKeys.contains(flightKey)) return text;
    _inFlightKeys.add(flightKey);

    try {
      final translation = await _translator.translate(text, from: 'en', to: targetLang);
      final translated = translation.text.trim();
      if (translated.isNotEmpty) {
        _cache.putIfAbsent(targetLang, () => {})[text] = translated;
        if (notify && _currentLanguageCode == targetLang) {
          _onTranslationsUpdated?.call();
        }
        return translated;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Google Translate fallback for "$text": $e');
      }
    } finally {
      _inFlightKeys.remove(flightKey);
    }
    return text;
  }
}
