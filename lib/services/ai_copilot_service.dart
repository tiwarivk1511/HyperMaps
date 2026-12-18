import 'dart:math';
import '../models/navigation_route.dart';
import '../models/poi_marker.dart';
import '../models/traffic_signal.dart';

enum AiIntentType {
  planRoute,
  searchPlace,
  nearbyCategory,
  start3DDrive,
  toggle3DView,
  switchSatellite,
  switchDarkMap,
  changeLanguage,
}

class AiIntentResult {
  final AiIntentType intent;
  final String? targetQuery;
  final TravelMode? travelMode;
  final bool preferShortest;
  final bool avoidTolls;
  final PoiCategory? category;
  final String? languageCode;
  final String reply;

  const AiIntentResult({
    required this.intent,
    this.targetQuery,
    this.travelMode,
    this.preferShortest = false,
    this.avoidTolls = false,
    this.category,
    this.languageCode,
    required this.reply,
  });
}

class AiRouteInsight {
  final String headline;
  final String summary;
  final int greenWaveScore;
  final int estimatedMinutesSaved;
  final String safetyNote;

  const AiRouteInsight({
    required this.headline,
    required this.summary,
    required this.greenWaveScore,
    required this.estimatedMinutesSaved,
    required this.safetyNote,
  });
}

class AiCopilotService {
  /// Parses natural-language commands such as:
  /// - "fastest route to Connaught Place"
  /// - "shortest route without tolls to IGI Airport"
  /// - "find ev charger nearby"
  /// - "metro to Rajiv Chowk" / "book uber to IGI Airport"
  /// - "switch to satellite" / "hindi" / "start 3d drive"
  static AiIntentResult parseUserPrompt(String rawPrompt) {
    final q = rawPrompt.trim();
    final lower = q.toLowerCase();

    if (lower.contains('satellite') || lower.contains('3d earth')) {
      return const AiIntentResult(
        intent: AiIntentType.switchSatellite,
        reply: 'AI Co-Pilot: Switching to High-Res Satellite Hybrid layer.',
      );
    }
    if (lower.contains('dark map') || lower.contains('cyber')) {
      return const AiIntentResult(
        intent: AiIntentType.switchDarkMap,
        reply: 'AI Co-Pilot: Engaging Cyber Dark Night Navigation theme.',
      );
    }
    if (lower.contains('start drive') || lower.contains('3d drive') || lower.contains('navigate now')) {
      return const AiIntentResult(
        intent: AiIntentType.start3DDrive,
        reply: 'AI Co-Pilot: Engaging 3D Drive Mode with live signal countdowns.',
      );
    }
    if (lower.contains('3d') && !lower.contains('to ')) {
      return const AiIntentResult(
        intent: AiIntentType.toggle3DView,
        reply: 'AI Co-Pilot: Toggling 3D extruded buildings perspective.',
      );
    }
    if (lower.contains('hindi') || lower.contains('हिंदी')) {
      return const AiIntentResult(
        intent: AiIntentType.changeLanguage,
        languageCode: 'hi',
        reply: 'AI Co-Pilot: Switching interface and voice guidance to Hindi.',
      );
    }

    // Nearby category intents
    if (lower.contains('ev') || lower.contains('charg')) {
      return const AiIntentResult(
        intent: AiIntentType.nearbyCategory,
        category: PoiCategory.chargingStation,
        reply: 'AI Co-Pilot: Scanning OpenStreetMap for real EV charging hubs nearby.',
      );
    }
    if (lower.contains('fuel') || lower.contains('petrol') || lower.contains('gas')) {
      return const AiIntentResult(
        intent: AiIntentType.nearbyCategory,
        category: PoiCategory.gasStation,
        reply: 'AI Co-Pilot: Finding real fuel stations around the map center.',
      );
    }
    if (lower.contains('park')) {
      return const AiIntentResult(
        intent: AiIntentType.nearbyCategory,
        category: PoiCategory.parking,
        reply: 'AI Co-Pilot: Locating real nearby parking facilities.',
      );
    }
    if (lower.contains('hospital') || lower.contains('clinic')) {
      return const AiIntentResult(
        intent: AiIntentType.nearbyCategory,
        category: PoiCategory.hospital,
        reply: 'AI Co-Pilot: Locating nearest hospitals and emergency care.',
      );
    }
    if ((lower.contains('metro') ||
            lower.contains('train') ||
            lower.contains('subway') ||
            lower.contains('rail')) &&
        !lower.contains('to ') &&
        !lower.contains('route') &&
        !lower.contains('direction')) {
      return const AiIntentResult(
        intent: AiIntentType.nearbyCategory,
        category: PoiCategory.transitHub,
        reply: 'AI Co-Pilot: Locating nearby Metro & Train stations with live schedules.',
      );
    }
    if (lower.contains('attraction') ||
        lower.contains('tourist') ||
        lower.contains('landmark') ||
        lower.contains('museum') ||
        lower.contains('local spot') ||
        lower.contains('sightseeing')) {
      return const AiIntentResult(
        intent: AiIntentType.nearbyCategory,
        category: PoiCategory.attraction,
        reply: 'AI Co-Pilot: Discovering top local spots, landmarks & user-reviewed attractions nearby.',
      );
    }
    if (lower.contains('food') || lower.contains('restaurant') || lower.contains('cafe')) {
      return const AiIntentResult(
        intent: AiIntentType.nearbyCategory,
        category: PoiCategory.restaurant,
        reply: 'AI Co-Pilot: Discovering nearby restaurants & cafes on OpenStreetMap.',
      );
    }

    // Route planning intents ("route to X", "directions to X", "go to X", "metro to X", "book cab to X")
    final toMatch = RegExp(r'(?:to|towards|for)\s+(.+)$', caseSensitive: false).firstMatch(q);
    final bool isRouteCmd = lower.contains('route') ||
        lower.contains('direction') ||
        lower.contains('shortest') ||
        lower.contains('fastest') ||
        lower.contains('avoid toll') ||
        lower.contains('metro') ||
        lower.contains('train') ||
        lower.contains('transit') ||
        lower.contains('uber') ||
        lower.contains('ola') ||
        lower.contains('didi') ||
        lower.contains('cab') ||
        lower.contains('taxi') ||
        lower.contains('ride') ||
        lower.startsWith('go to ');

    if (isRouteCmd && toMatch != null) {
      final target = toMatch.group(1)!.trim();
      final preferShortest = lower.contains('shortest') || lower.contains('short');
      final avoidTolls = lower.contains('no toll') ||
          lower.contains('avoid toll') ||
          lower.contains('without toll') ||
          lower.contains('toll free') ||
          lower.contains('toll-free');
      TravelMode mode = TravelMode.drive;
      if (lower.contains('walk')) mode = TravelMode.walk;
      if (lower.contains('bike') || lower.contains('scooter') || lower.contains('2-wheeler')) {
        mode = TravelMode.twoWheeler;
      }
      if (lower.contains('ev') || lower.contains('eco')) mode = TravelMode.evEco;
      if (lower.contains('metro') ||
          lower.contains('train') ||
          lower.contains('subway') ||
          lower.contains('transit') ||
          lower.contains('bus')) {
        mode = TravelMode.transit;
      }
      if (lower.contains('cab') ||
          lower.contains('taxi') ||
          lower.contains('uber') ||
          lower.contains('ola') ||
          lower.contains('didi') ||
          lower.contains('ride')) {
        mode = TravelMode.rideHailing;
      }

      return AiIntentResult(
        intent: AiIntentType.planRoute,
        targetQuery: target,
        travelMode: mode,
        preferShortest: preferShortest,
        avoidTolls: avoidTolls,
        reply: mode == TravelMode.transit
            ? 'AI Co-Pilot: Finding Metro & Train schedules + transfer corridors to "$target"...'
            : (mode == TravelMode.rideHailing
                ? 'AI Co-Pilot: Estimating live cab/ride-hailing fares & ETA to "$target"...'
                : 'AI Co-Pilot: Computing ${preferShortest ? "shortest" : "fastest"} GeoJSON road routes to "$target"...'),
      );
    }

    return AiIntentResult(
      intent: AiIntentType.searchPlace,
      targetQuery: q,
      reply: 'AI Co-Pilot: Searching global map for "$q"...',
    );
  }

  /// Generates real-time AI analysis for the selected GeoJSON route & its alternatives.
  static AiRouteInsight analyzeRoute(
    NavigationRoute route,
    List<NavigationRoute> alternatives,
  ) {
    final totalSegs = max(1, route.segments.length);
    final freeFlowCount = route.segments
        .where((s) => s.congestion == CongestionLevel.freeFlow)
        .length;
    final flowRatio = freeFlowCount / totalSegs;

    final greenSignals = route.trafficSignals
        .where((s) => s.currentState == SignalLightState.green)
        .length;
    final totalSignals = route.trafficSignals.length;
    final signalBonus = totalSignals == 0 ? 15 : ((greenSignals / totalSignals) * 20).round();

    final score = (55 + (flowRatio * 25).round() + signalBonus).clamp(48, 98);
    final savedMins = max(1, (totalSignals * 0.45).round());

    String comparison = '';
    if (alternatives.length > 1) {
      final fastest = alternatives.reduce(
        (a, b) => a.totalDurationMins <= b.totalDurationMins ? a : b,
      );
      final shortest = alternatives.reduce(
        (a, b) => a.totalDistanceKm <= b.totalDistanceKm ? a : b,
      );
      if (route.id == shortest.id && route.id == fastest.id) {
        comparison = 'Optimal match: both shortest (${route.totalDistanceKm} km) & fastest (${route.totalDurationMins} min).';
      } else if (route.id == shortest.id) {
        comparison = 'Shortest distance option (${route.totalDistanceKm} km) with ${route.trafficSignals.length} real OSM signals.';
      } else if (route.id == fastest.id) {
        comparison = 'Fastest corridor (${route.totalDurationMins} min) vs ${alternatives.length - 1} alternate routes.';
      } else {
        comparison = 'Alternate corridor · ${route.totalDistanceKm} km · ${route.trafficSignals.length} live signals.';
      }
    } else {
      comparison = '${route.totalDistanceKm} km · ${route.steps.length} road maneuvers · ${route.trafficSignals.length} live signals.';
    }

    final sharpTurns = route.steps.where((s) => s.instruction.toLowerCase().contains('turn')).length;
    final safetyNote = route.speedCameras.isNotEmpty
        ? '${route.speedCameras.length} active speed camera(s) & $sharpTurns turns monitored'
        : '$sharpTurns intersection maneuvers along real OSM roads';

    return AiRouteInsight(
      headline: '${route.routeBadge} · AI Score $score%',
      summary: comparison,
      greenWaveScore: score,
      estimatedMinutesSaved: savedMins,
      safetyNote: safetyNote,
    );
  }
}
