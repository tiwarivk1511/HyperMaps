import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../models/poi_marker.dart';
import 'osm_overpass_service.dart';
import 'routing_and_places_service.dart';

typedef SpatialBounds = ({
  double swLat,
  double swLng,
  double neLat,
  double neLng,
});

/// 2-Stage Spatial Indexing & Multi-Factor Ranking Pipeline for Category Chips
/// (Fuel, EV Charging, Restaurants, Hospitals, Metro & Trains, Parking, Attractions)
///
/// Stage 1: Geohash 9-Cell Grid / Bounding-Box + Haversine Radius Candidate Retrieval (with 5-min TTL cache)
/// Stage 2: Multi-Factor Ranking Engine:
///   - 50% Distance Score (Haversine or Route-Detour when active route polyline provided)
///   - 30% Prominence Score (Bayesian average rating + log10 review count)
///   - 20% Availability & Time-of-Day Context Boost (open/closed penalty + time-of-day category relevance)
class SpatialPoiPipelineService {
  static const String _base32 = '0123456789bcdefghjkmnpqrstuvwxyz';
  static const Duration cacheTtl = Duration(minutes: 5);

  /// Optional FastAPI/PostGIS backend base URL (e.g. 'http://localhost:8000').
  /// When null/empty, runs the local 2-stage Overpass + Photon/Nominatim spatial engine directly.
  static String? placesApiBaseUrl;
  static final http.Client _apiClient = http.Client();

  static final Map<String, ({DateTime expiresAt, List<PoiMarker> pois})>
      _geohashResponseCache = {};

  static void resetCacheForTesting() {
    _geohashResponseCache.clear();
  }

  /// Stage 1 - Geohash Encoder (Precision 6 = ~1.2km x 0.6km grid cell)
  static String encodeGeohash(double lat, double lon, {int precision = 6}) {
    double minLat = -90.0, maxLat = 90.0;
    double minLon = -180.0, maxLon = 180.0;
    bool isEven = true;
    int bit = 0;
    int ch = 0;
    final StringBuffer geohash = StringBuffer();

    while (geohash.length < precision) {
      if (isEven) {
        final double mid = (minLon + maxLon) / 2;
        if (lon >= mid) {
          ch |= (1 << (4 - bit));
          minLon = mid;
        } else {
          maxLon = mid;
        }
      } else {
        final double mid = (minLat + maxLat) / 2;
        if (lat >= mid) {
          ch |= (1 << (4 - bit));
          minLat = mid;
        } else {
          maxLat = mid;
        }
      }
      isEven = !isEven;
      if (bit < 4) {
        bit++;
      } else {
        geohash.write(_base32[ch]);
        bit = 0;
        ch = 0;
      }
    }
    return geohash.toString();
  }

  /// Stage 1 - Returns 9 Spatial Cells (Center + 8 Neighbor Cells) for zero-boundary candidate retrieval
  static List<String> getGeohashNeighbors(double lat, double lon, {int precision = 6}) {
    final center = encodeGeohash(lat, lon, precision: precision);
    final double latStep = precision >= 6 ? 0.010 : 0.045;
    final double lonStep = precision >= 6 ? 0.012 : 0.050;

    final Set<String> neighborSet = {center};
    for (int dLat = -1; dLat <= 1; dLat++) {
      for (int dLon = -1; dLon <= 1; dLon++) {
        if (dLat == 0 && dLon == 0) continue;
        final nLat = (lat + dLat * latStep).clamp(-89.9, 89.9);
        final nLon = (lon + dLon * lonStep).clamp(-179.9, 179.9);
        neighborSet.add(encodeGeohash(nLat, nLon, precision: precision));
      }
    }
    return neighborSet.toList();
  }

  /// Stage 1 - Great-Circle / Haversine Distance Formula in Meters
  static double haversineDistanceMeters(LatLng p1, LatLng p2) {
    const double earthRadiusMeters = 6371000.0;
    final double dLat = _degToRad(p2.latitude - p1.latitude);
    final double dLon = _degToRad(p2.longitude - p1.longitude);

    final double a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_degToRad(p1.latitude)) *
            cos(_degToRad(p2.latitude)) *
            sin(dLon / 2) *
            sin(dLon / 2);
    final double c = 2 * atan2(sqrt(a), sqrt(1.0 - a));
    return earthRadiusMeters * c;
  }

  static double _degToRad(double deg) => deg * (pi / 180.0);

  /// Category-specific Maximum Spatial Search Radius in Meters
  static double getCategorySearchRadius(PoiCategory category) {
    return switch (category) {
      PoiCategory.chargingStation => 10000.0,
      PoiCategory.gasStation => 15000.0,
      PoiCategory.parking => 5000.0,
      PoiCategory.restaurant => 5500.0,
      PoiCategory.hospital => 15000.0,
      PoiCategory.transitHub => 9000.0,
      PoiCategory.attraction => 10000.0,
      PoiCategory.restArea => 7500.0,
      PoiCategory.trafficSignal => 4000.0,
      PoiCategory.speedCamera => 4000.0,
    };
  }

  /// Time-of-day category relevance boost in [0.0, 0.16]
  static double timeOfDayCategoryBoost(
    PoiCategory category,
    int hour, {
    bool is24x7 = false,
  }) {
    final h = hour % 24;
    switch (category) {
      case PoiCategory.restaurant:
      case PoiCategory.restArea:
        if ((h >= 7 && h <= 10) || (h >= 12 && h <= 15) || (h >= 19 && h <= 22)) {
          return 0.15;
        }
        return 0.04;
      case PoiCategory.transitHub:
      case PoiCategory.parking:
        if ((h >= 7 && h <= 10) || (h >= 17 && h <= 21)) {
          return 0.15;
        }
        if (h >= 6 && h <= 22) return 0.08;
        return 0.02;
      case PoiCategory.hospital:
        if (h >= 21 || h <= 6) return 0.16;
        return 0.09;
      case PoiCategory.gasStation:
      case PoiCategory.chargingStation:
        if (is24x7 && (h >= 22 || h <= 5)) return 0.15;
        if (h >= 6 && h <= 22) return 0.12;
        return 0.05;
      case PoiCategory.attraction:
        if (h >= 9 && h <= 19) return 0.15;
        if (h >= 20 && h <= 21) return 0.08;
        return 0.0;
      case PoiCategory.trafficSignal:
      case PoiCategory.speedCamera:
        return 0.06;
    }
  }

  /// Stage 2 - Multi-Factor Ranking Engine:
  /// 50% Distance (or Route-Detour when active route polyline provided)
  /// 30% Bayesian Prominence (rating + log10 review count)
  /// 20% Availability & Time-of-Day Context Boost
  static double computeScore({
    required PoiMarker poi,
    required LatLng anchor,
    required PoiCategory category,
    required double effectiveRadiusMeters,
    List<LatLng>? routePolyline,
    int? hourOfDay,
  }) {
    final double anchorDistMeters = haversineDistanceMeters(anchor, poi.location);
    double effectiveDistMeters = anchorDistMeters;

    if (routePolyline != null && routePolyline.length >= 2) {
      final proj = OsmOverpassService.projectPointOntoPolyline(
        routePolyline,
        poi.location,
      );
      final double detourMeters = proj.distanceMeters * 2.0;
      effectiveDistMeters = 0.70 * detourMeters + 0.30 * anchorDistMeters;
    }

    // 1. Distance Score (50% weight): Inverse Normalized Distance Decay
    final double d0 = max(800.0, effectiveRadiusMeters * 0.35);
    final double distScore =
        (1.0 / (1.0 + pow(effectiveDistMeters / d0, 2))).clamp(0.0, 1.0);

    // 2. Prominence Score (30% weight): Bayesian Average Rating + Log10 Review Volume
    const double cConfidence = 10.0;
    const double mPriorMean = 4.0;
    final double vReviews = max(0, poi.reviewCount).toDouble();
    final double rRating = poi.rating.clamp(1.0, 5.0);

    final double bayesianRating =
        (rRating * vReviews + mPriorMean * cConfidence) / (vReviews + cConfidence);
    final double bayesianNorm = (bayesianRating / 5.0).clamp(0.0, 1.0);

    final double reviewVolLog10 =
        (log(1.0 + vReviews) / log(1000.0)).clamp(0.0, 1.0);
    final double promScore =
        (0.60 * bayesianNorm + 0.40 * reviewVolLog10).clamp(0.0, 1.0);

    // 3. Availability & Time-of-Day Context Boost Score (20% weight)
    final String openLower = poi.openHours.toLowerCase();
    final bool is24x7 =
        openLower.contains('24 hours') || openLower.contains('24/7');
    double availScore = poi.isOpenNow ? 0.76 : 0.15;
    if (poi.isOpenNow && is24x7) {
      availScore += 0.08;
    }

    final int hour = (hourOfDay ?? DateTime.now().hour) % 24;
    final double todBoost =
        timeOfDayCategoryBoost(category, hour, is24x7: is24x7);
    availScore += poi.isOpenNow ? todBoost : (todBoost * 0.25);

    final String titleLower = poi.title.toLowerCase();
    final String tagsLower =
        '${poi.specialty} ${poi.amenities.join(' ')} ${poi.badgeText ?? ''}'
            .toLowerCase();
    if (category == PoiCategory.chargingStation &&
        (tagsLower.contains('fast') ||
            tagsLower.contains('ccs') ||
            tagsLower.contains('dc') ||
            tagsLower.contains('supercharger'))) {
      availScore += 0.08;
    } else if (category == PoiCategory.gasStation &&
        (titleLower.contains('indianoil') ||
            titleLower.contains('bharat') ||
            titleLower.contains('hp') ||
            titleLower.contains('shell') ||
            titleLower.contains('bp'))) {
      availScore += 0.08;
    } else if (category == PoiCategory.hospital &&
        (tagsLower.contains('emergency') || tagsLower.contains('trauma'))) {
      availScore += 0.08;
    }
    availScore = availScore.clamp(0.0, 1.0);

    return (0.50 * distScore + 0.30 * promScore + 0.20 * availScore);
  }

  /// Ranks candidates and returns both the POI and its Stage 2 score.
  static List<({PoiMarker poi, double score})> rankCandidatesWithScores(
    List<PoiMarker> candidates,
    LatLng anchor,
    PoiCategory category, {
    List<LatLng>? routePolyline,
    int? hourOfDay,
  }) {
    if (candidates.isEmpty) return const [];
    final radius = getCategorySearchRadius(category);

    final List<({PoiMarker poi, double score})> scored = [];
    for (final p in candidates) {
      final s = computeScore(
        poi: p,
        anchor: anchor,
        category: category,
        effectiveRadiusMeters: radius,
        routePolyline: routePolyline,
        hourOfDay: hourOfDay,
      );
      scored.add((poi: p, score: s));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored;
  }

  /// Ranks a list of candidate POIs relative to [anchor] and [category] using Stage 2 Scoring.
  static List<PoiMarker> rankCandidates(
    List<PoiMarker> candidates,
    LatLng anchor,
    PoiCategory category, {
    List<LatLng>? routePolyline,
    int? hourOfDay,
  }) {
    return rankCandidatesWithScores(
      candidates,
      anchor,
      category,
      routePolyline: routePolyline,
      hourOfDay: hourOfDay,
    ).map((e) => e.poi).toList();
  }

  static String _apiCategorySlug(PoiCategory category) {
    return switch (category) {
      PoiCategory.chargingStation => 'charging_station',
      PoiCategory.gasStation => 'gas_station',
      PoiCategory.parking => 'parking',
      PoiCategory.restaurant => 'restaurant',
      PoiCategory.hospital => 'hospital',
      PoiCategory.transitHub => 'transit_hub',
      PoiCategory.attraction => 'attraction',
      PoiCategory.restArea => 'rest_area',
      PoiCategory.trafficSignal => 'traffic_signal',
      PoiCategory.speedCamera => 'speed_camera',
    };
  }

  static String _buildCacheKey({
    required LatLng anchor,
    required PoiCategory category,
    required double radiusMeters,
    SpatialBounds? bounds,
    List<LatLng>? routePolyline,
    int? hourOfDay,
  }) {
    final gh = encodeGeohash(anchor.latitude, anchor.longitude, precision: 6);
    final radiusBucket = ((radiusMeters / 500.0).round() * 500).clamp(500, 50000);
    final boundsBucket = bounds == null
        ? ''
        : '${bounds.swLat.toStringAsFixed(2)},${bounds.swLng.toStringAsFixed(2)},'
            '${bounds.neLat.toStringAsFixed(2)},${bounds.neLng.toStringAsFixed(2)}';
    final routeKey = (routePolyline == null || routePolyline.isEmpty)
        ? ''
        : '${routePolyline.length}_${routePolyline.first.latitude.toStringAsFixed(3)}_'
            '${routePolyline.last.longitude.toStringAsFixed(3)}';
    final hourBucket = (hourOfDay ?? DateTime.now().hour) % 24;
    return '$gh|${category.name}|$radiusBucket|$boundsBucket|$routeKey|$hourBucket';
  }

  static Future<List<PoiMarker>?> _tryFetchFromBackendApi({
    required LatLng anchor,
    required PoiCategory category,
    required int radiusMeters,
    SpatialBounds? bounds,
    List<LatLng>? routePolyline,
    bool Function()? isCancelled,
  }) async {
    final base = placesApiBaseUrl?.trim();
    if (base == null || base.isEmpty) return null;
    if (isCancelled?.call() == true) return null;

    try {
      final params = <String, String>{
        'lat': anchor.latitude.toStringAsFixed(5),
        'lng': anchor.longitude.toStringAsFixed(5),
        'category': _apiCategorySlug(category),
        'radius': radiusMeters.toString(),
      };
      if (bounds != null) {
        params['bounds'] =
            '${bounds.swLat.toStringAsFixed(5)},${bounds.swLng.toStringAsFixed(5)},'
            '${bounds.neLat.toStringAsFixed(5)},${bounds.neLng.toStringAsFixed(5)}';
      }
      if (routePolyline != null && routePolyline.length >= 2) {
        final step = max(1, (routePolyline.length / 25).ceil());
        final sampled = <String>[];
        for (int i = 0; i < routePolyline.length; i += step) {
          final p = routePolyline[i];
          sampled.add(
            '${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)}',
          );
        }
        params['route_polyline'] = sampled.join(';');
      }

      final uri = Uri.parse(base).replace(
        path: '/api/v1/places/nearby',
        queryParameters: params,
      );
      final res = await _apiClient
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(milliseconds: 2500));
      if (isCancelled?.call() == true || res.statusCode != 200) return null;

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final rawPlaces = (body['places'] as List<dynamic>? ?? []);
      if (rawPlaces.isEmpty) return null;

      final icon = _iconForCategory(category);
      final color = _colorForCategory(category);
      final results = <PoiMarker>[];
      for (final raw in rawPlaces) {
        final m = raw as Map<String, dynamic>;
        final meta = (m['metadata'] as Map<String, dynamic>? ?? const {});
        final id = (m['id'] ?? '').toString();
        final name = (m['name'] ?? 'Place').toString();
        final loc = LatLng(
          (m['lat'] as num).toDouble(),
          (m['lng'] as num).toDouble(),
        );
        final amenitiesRaw = (meta['amenities'] as List<dynamic>? ?? const []);
        final specialty = (meta['specialty'] ?? '').toString();
        final operatorName = (meta['operator'] ?? '').toString();
        results.add(
          PoiMarker(
            id: id,
            title: name,
            address: (meta['address'] ?? '').toString().isNotEmpty
                ? meta['address'].toString()
                : '${loc.latitude.toStringAsFixed(4)}, ${loc.longitude.toStringAsFixed(4)}',
            location: loc,
            category: category,
            icon: icon,
            color: color,
            badgeText: (meta['badge'] ?? (specialty.isNotEmpty ? specialty : null))?.toString(),
            rating: (m['rating'] as num?)?.toDouble() ?? 4.3,
            reviewCount: (m['review_count'] as num?)?.toInt() ?? 40,
            isOpenNow: (m['is_open'] as bool?) ?? true,
            openHours: (meta['opening_hours'] ?? 'Open Now').toString(),
            phone: (meta['phone'] ?? '').toString(),
            website: (meta['website'] ?? '').toString(),
            email: (meta['email'] ?? '').toString(),
            operatorName: operatorName,
            specialty: specialty,
            amenities: amenitiesRaw.map((e) => e.toString()).toList(),
            reviews: OsmOverpassService.buildCommunityReviews(
              id: id,
              title: name,
              category: category,
              specialty: specialty,
              operatorName: operatorName,
            ),
            transitDepartures: category == PoiCategory.transitHub
                ? OsmOverpassService.buildTransitScheduleDepartures(name, id)
                : const [],
          ),
        );
      }
      return results;
    } catch (_) {
      return null;
    }
  }

  /// Full 2-Stage Pipeline:
  ///   - 5-minute Geohash Grid-Cell Cache check
  ///   - Optional FastAPI/PostGIS `/api/v1/places/nearby` call
  ///   - Live OSM Overpass (nwr/Polygon) + Nominatim/Photon GeoJSON retrieval in parallel
  ///   - Stage 1 Spatial Indexing & Bounds/Radius Filter
  ///   - Stage 2 Multi-Factor Ranking (Distance/Detour 50% + Prominence 30% + Availability/Time 20%)
  static Future<List<PoiMarker>> fetchAndRankPois({
    required LatLng anchor,
    required PoiCategory category,
    SpatialBounds? bounds,
    bool strictBoundsOnly = false,
    List<LatLng>? routePolyline,
    int? hourOfDay,
    bool forceRefresh = false,
    bool Function()? isCancelled,
  }) async {
    final double radiusMeters = getCategorySearchRadius(category);
    final cacheKey = _buildCacheKey(
      anchor: anchor,
      category: category,
      radiusMeters: radiusMeters,
      bounds: bounds,
      routePolyline: routePolyline,
      hourOfDay: hourOfDay,
    );

    if (!forceRefresh && !strictBoundsOnly) {
      final cached = _geohashResponseCache[cacheKey];
      if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
        return cached.pois;
      }
    }

    if (isCancelled?.call() == true) return const [];

    // Try backend /api/v1/places/nearby if configured
    final backendResults = await _tryFetchFromBackendApi(
      anchor: anchor,
      category: category,
      radiusMeters: radiusMeters.toInt(),
      bounds: bounds,
      routePolyline: routePolyline,
      isCancelled: isCancelled,
    );
    if (isCancelled?.call() == true) return const [];
    if (backendResults != null && backendResults.isNotEmpty) {
      _geohashResponseCache[cacheKey] = (
        expiresAt: DateTime.now().add(cacheTtl),
        pois: backendResults,
      );
      return backendResults;
    }

    // Stage 1: Real-World Candidate Retrieval (Overpass nwr/Polygon + Nominatim/Photon GeoJSON in parallel)
    final initialResults = await Future.wait([
      OsmOverpassService.fetchNearbyPois(
        anchor,
        category,
        radiusMeters: radiusMeters.toInt(),
        bounds: bounds,
        strictBoundsOnly: strictBoundsOnly,
        isCancelled: isCancelled,
      ),
      RoutingAndPlacesService.searchCategoryPoisFallback(
        anchor,
        category,
        radiusMeters: radiusMeters.toInt(),
        bounds: bounds,
        strictBoundsOnly: strictBoundsOnly,
      ),
    ]);
    if (isCancelled?.call() == true) return const [];

    List<PoiMarker> rawCandidates = _mergeRealCandidates(
      initialResults[0],
      initialResults[1],
    );

    // If a sparse/suburban area yields fewer than 3 real POIs (and not strict viewport mode),
    // expand the real-world GeoJSON search radius once instead of fabricating pins.
    double effectiveFilterRadius = radiusMeters;
    if (!strictBoundsOnly && rawCandidates.length < 3) {
      final double expandedRadius = switch (category) {
        PoiCategory.chargingStation ||
        PoiCategory.transitHub ||
        PoiCategory.attraction =>
          max(radiusMeters * 2.5, 22000.0),
        _ => max(radiusMeters * 2.5, 18000.0),
      };
      effectiveFilterRadius = expandedRadius;
      final expandedHits = await RoutingAndPlacesService.searchCategoryPoisFallback(
        anchor,
        category,
        radiusMeters: expandedRadius.toInt(),
      );
      if (isCancelled?.call() == true) return const [];
      rawCandidates = _mergeRealCandidates(rawCandidates, expandedHits);
    }

    if (rawCandidates.isEmpty) {
      return const [];
    }

    // Stage 1: Spatial Indexing (9-Cell Geohash) & Bounding-Box / Haversine Filter
    final spatialIndex = <String, List<PoiMarker>>{};
    for (final poi in rawCandidates) {
      final gh = encodeGeohash(poi.location.latitude, poi.location.longitude);
      spatialIndex.putIfAbsent(gh, () => []).add(poi);
    }

    final neighborGeohashes =
        getGeohashNeighbors(anchor.latitude, anchor.longitude);
    final Set<PoiMarker> spatiallyFiltered = {};

    bool inBounds(LatLng p) {
      if (bounds == null) return false;
      return p.latitude >= bounds.swLat &&
          p.latitude <= bounds.neLat &&
          p.longitude >= bounds.swLng &&
          p.longitude <= bounds.neLng;
    }

    if (strictBoundsOnly && bounds != null) {
      for (final poi in rawCandidates) {
        if (inBounds(poi.location)) {
          spatiallyFiltered.add(poi);
        }
      }
    } else {
      for (final gh in neighborGeohashes) {
        final inCell = spatialIndex[gh];
        if (inCell != null) {
          for (final poi in inCell) {
            final d = haversineDistanceMeters(anchor, poi.location);
            if (d <= effectiveFilterRadius || inBounds(poi.location)) {
              spatiallyFiltered.add(poi);
            }
          }
        }
      }

      // Direct Haversine / Bounds filter guarantee
      for (final poi in rawCandidates) {
        final d = haversineDistanceMeters(anchor, poi.location);
        if (d <= effectiveFilterRadius || inBounds(poi.location)) {
          spatiallyFiltered.add(poi);
        }
      }
    }

    // Filter out street/road names (like "Hospital Road")
    final cleanCandidates = spatiallyFiltered.where((poi) {
      final titleLower = poi.title.toLowerCase().trim();
      return !titleLower.endsWith(' road') &&
          !titleLower.endsWith(' rd') &&
          !titleLower.endsWith(' street') &&
          !titleLower.endsWith(' marg') &&
          !titleLower.endsWith(' gali');
    }).toList();

    // Stage 2: Multi-Factor Ranking
    final ranked = rankCandidates(
      cleanCandidates,
      anchor,
      category,
      routePolyline: routePolyline,
      hourOfDay: hourOfDay,
    );

    if (ranked.isNotEmpty && !strictBoundsOnly) {
      _geohashResponseCache[cacheKey] = (
        expiresAt: DateTime.now().add(cacheTtl),
        pois: ranked,
      );
    }
    return ranked;
  }

  static List<PoiMarker> _mergeRealCandidates(
    List<PoiMarker> primary,
    List<PoiMarker> secondary,
  ) {
    final merged = <PoiMarker>[...primary];
    for (final cand in secondary) {
      final existingIdx = merged.indexWhere(
        (e) => haversineDistanceMeters(e.location, cand.location) < 35,
      );
      if (existingIdx == -1) {
        merged.add(cand);
      } else {
        final existing = merged[existingIdx];
        if (existing.polygonPoints.isEmpty && cand.polygonPoints.isNotEmpty) {
          merged[existingIdx] = existing.copyWith(
            polygonPoints: cand.polygonPoints,
            phone: existing.phone.isNotEmpty ? existing.phone : cand.phone,
            website: existing.website.isNotEmpty ? existing.website : cand.website,
          );
        }
      }
    }
    return merged;
  }

  static IconData _iconForCategory(PoiCategory category) {
    return switch (category) {
      PoiCategory.chargingStation => Icons.ev_station_rounded,
      PoiCategory.gasStation => Icons.local_gas_station_rounded,
      PoiCategory.parking => Icons.local_parking_rounded,
      PoiCategory.restaurant => Icons.restaurant_rounded,
      PoiCategory.hospital => Icons.local_hospital_rounded,
      PoiCategory.transitHub => Icons.directions_subway_rounded,
      PoiCategory.attraction => Icons.attractions_rounded,
      PoiCategory.restArea => Icons.local_cafe_rounded,
      PoiCategory.trafficSignal => Icons.traffic_rounded,
      PoiCategory.speedCamera => Icons.videocam_rounded,
    };
  }

  static Color _colorForCategory(PoiCategory category) {
    return switch (category) {
      PoiCategory.chargingStation => const Color(0xFF00E5FF),
      PoiCategory.gasStation => const Color(0xFFFFD600),
      PoiCategory.parking => const Color(0xFF00E676),
      PoiCategory.restaurant => const Color(0xFFFB923C),
      PoiCategory.hospital => const Color(0xFFFF2D55),
      PoiCategory.transitHub => const Color(0xFF38BDF8),
      PoiCategory.attraction => const Color(0xFFA78BFA),
      _ => const Color(0xFF00E5FF),
    };
  }
}
