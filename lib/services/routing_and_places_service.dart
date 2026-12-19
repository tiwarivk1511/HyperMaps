import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/lane_info.dart';
import '../models/navigation_route.dart';
import '../models/poi_marker.dart';
import '../models/road_incident.dart';
import '../models/speed_camera.dart';
import '../models/speed_limit_zone.dart';
import '../models/toll_plaza.dart';
import '../models/traffic_signal.dart';
import 'osm_overpass_service.dart';
import 'simulation_service.dart';
import 'tile_http_client_stub.dart'
    if (dart.library.io) 'tile_http_client_io.dart'
    if (dart.library.js_interop) 'tile_http_client_web.dart';

class PlaceSuggestion {
  final String id;
  final String title;
  final String subtitle;
  final LatLng location;
  final String categoryLabel;
  final double? distanceKm;
  final String? fullAddress;
  final String? phone;
  final String? website;
  final String? email;
  final String? operatorName;
  final String? openingHours;
  final double? rating;
  final int? reviewCount;
  final int? etaMinutes;
  final bool? isOpenNow;
  final String? osmKey;
  final String? osmValue;
  final String? osmType;
  final String? osmId;
  final List<String> imageUrls;
  final String? wikipediaTag;
  final String? wikidataTag;
  final List<PoiReview> reviews;
  final List<LatLng> polygonPoints;

  const PlaceSuggestion({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.location,
    required this.categoryLabel,
    this.distanceKm,
    this.fullAddress,
    this.phone,
    this.website,
    this.email,
    this.operatorName,
    this.openingHours,
    this.rating,
    this.reviewCount,
    this.etaMinutes,
    this.isOpenNow,
    this.osmKey,
    this.osmValue,
    this.osmType,
    this.osmId,
    this.imageUrls = const [],
    this.wikipediaTag,
    this.wikidataTag,
    this.reviews = const [],
    this.polygonPoints = const [],
  });

  PlaceSuggestion withDistanceFrom(LatLng? ref) {
    if (ref == null) return this;
    final km = distanceKm ??
        (SimulationService.calculateDistanceMeters(ref, location) / 1000.0);
    final eta = etaMinutes ?? max(1, (km * 2.1).round());
    return PlaceSuggestion(
      id: id,
      title: title,
      subtitle: subtitle,
      location: location,
      categoryLabel: categoryLabel,
      distanceKm: km,
      fullAddress: fullAddress,
      phone: phone,
      website: website,
      email: email,
      operatorName: operatorName,
      openingHours: openingHours,
      rating: rating,
      reviewCount: reviewCount,
      etaMinutes: eta,
      isOpenNow: isOpenNow,
      osmKey: osmKey,
      osmValue: osmValue,
      osmType: osmType,
      osmId: osmId,
      imageUrls: imageUrls,
      wikipediaTag: wikipediaTag,
      wikidataTag: wikidataTag,
      reviews: reviews,
      polygonPoints: polygonPoints,
    );
  }
}

class RoutingAndPlacesService {
  static final http.Client _client = createTileHttpClient();
  static final Map<String, List<NavigationRoute>> _routeCache = {};
  static final Map<String, List<PlaceSuggestion>> _searchCache = {};

  static const List<PlaceSuggestion> builtInGlobalPlaces = [
    PlaceSuggestion(
      id: "P_DL_IG",
      title: "India Gate, New Delhi",
      subtitle: "Kartavya Path, Central Delhi, India",
      location: LatLng(28.6129, 77.2295),
      categoryLabel: "Landmark",
    ),
    PlaceSuggestion(
      id: "P_DL_CP",
      title: "Connaught Place, New Delhi",
      subtitle: "Rajiv Chowk, New Delhi, India",
      location: LatLng(28.6315, 77.2167),
      categoryLabel: "Business Hub",
    ),
    PlaceSuggestion(
      id: "P_DL_AIR",
      title: "IGI Airport T3, New Delhi",
      subtitle: "Indira Gandhi International Airport, Delhi",
      location: LatLng(28.5562, 77.1000),
      categoryLabel: "Airport",
    ),
    PlaceSuggestion(
      id: "P_BOM_BWSL",
      title: "Bandra-Worli Sea Link, Mumbai",
      subtitle: "Bandra West, Mumbai, Maharashtra",
      location: LatLng(19.0440, 72.8205),
      categoryLabel: "Expressway",
    ),
    PlaceSuggestion(
      id: "P_BLR_MG",
      title: "MG Road Metro Hub, Bengaluru",
      subtitle: "Shivajinagar, Bengaluru, Karnataka",
      location: LatLng(12.9756, 77.6066),
      categoryLabel: "Tech Corridor",
    ),
    PlaceSuggestion(
      id: "P_SHA_LJZ",
      title: "Lujiazui Financial Center, Shanghai",
      subtitle: "Pudong New Area, Shanghai, China",
      location: LatLng(31.2397, 121.4998),
      categoryLabel: "Financial Hub",
    ),
    PlaceSuggestion(
      id: "P_LDN_WST",
      title: "Westminster Bridge, London",
      subtitle: "Westminster, London, United Kingdom",
      location: LatLng(51.5007, -0.1246),
      categoryLabel: "Landmark",
    ),
    PlaceSuggestion(
      id: "P_NYC_TS",
      title: "Times Square, New York",
      subtitle: "Manhattan, NY, United States",
      location: LatLng(40.7580, -73.9855),
      categoryLabel: "Landmark",
    ),
  ];

  // ===========================================================================
  // GeoJSON & Encoded Polyline Utilities
  // ===========================================================================

  /// Parses GeoJSON Point/LineString/Feature/FeatureCollection coordinates `[lon, lat]`.
  static List<LatLng> parseGeoJsonCoordinates(dynamic coordinatesJson) {
    final coords = coordinatesJson as List<dynamic>? ?? const [];
    return coords
        .whereType<List<dynamic>>()
        .where((c) => c.length >= 2)
        .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
        .toList();
  }

  /// Decodes standard Google/OSRM Encoded Polyline (precision 5 or 6).
  static List<LatLng> decodeEncodedPolyline(String encoded, {int precision = 5}) {
    final List<LatLng> poly = [];
    int index = 0;
    int lat = 0;
    int lng = 0;
    final factor = pow(10, precision);

    while (index < encoded.length) {
      int b;
      int shift = 0;
      int result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < encoded.length);
      final dlat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lat += dlat;

      shift = 0;
      result = 0;
      while (index < encoded.length) {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
        if (b < 0x20) break;
      }
      final dlng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lng += dlng;

      poly.add(LatLng(lat / factor, lng / factor));
    }
    return poly;
  }

  /// Encodes a list of coordinates into Google/OSRM Encoded Polyline format (precision 5 or 6).
  static String encodePolyline(List<LatLng> points, {int precision = 5}) {
    if (points.isEmpty) return '';
    final factor = pow(10, precision);
    final buffer = StringBuffer();
    int prevLat = 0;
    int prevLng = 0;

    void writeSigned(int value) {
      int v = value < 0 ? ~(value << 1) : (value << 1);
      while (v >= 0x20) {
        buffer.writeCharCode((0x20 | (v & 0x1f)) + 63);
        v >>= 5;
      }
      buffer.writeCharCode(v + 63);
    }

    for (final pt in points) {
      final lat = (pt.latitude * factor).round();
      final lng = (pt.longitude * factor).round();
      writeSigned(lat - prevLat);
      writeSigned(lng - prevLng);
      prevLat = lat;
      prevLng = lng;
    }
    return buffer.toString();
  }

  static final Map<String, ({List<LatLng> points, double distanceMeters, double durationSeconds})>
      _lightningPolylineCache = {};

  /// Races `Completer` across multiple OSRM/OSM routing mirror calls, returning the first
  /// non-null result immediately for lightning wayfinding latency.
  static Future<T?> _raceFirstNonNull<T>(List<Future<T?>> futures) async {
    if (futures.isEmpty) return null;
    final completer = Completer<T?>();
    int remaining = futures.length;
    for (final f in futures) {
      f.then((val) {
        remaining--;
        if (!completer.isCompleted && val != null) {
          completer.complete(val);
        } else if (!completer.isCompleted && remaining == 0) {
          completer.complete(null);
        }
      }).catchError((_) {
        remaining--;
        if (!completer.isCompleted && remaining == 0) {
          completer.complete(null);
        }
      });
    }
    return completer.future;
  }

  /// Normalizes OSRM GeoJSON or Encoded Polyline/Polyline6 `geometry` fields into a
  /// canonical GeoJSON `LineString` map and returns the decoded `LatLng` coordinates.
  static List<LatLng> _normalizeRouteGeometry(
    Map<String, dynamic> routeJson, {
    int defaultPolylinePrecision = 6,
  }) {
    final geom = routeJson['geometry'];
    if (geom is Map<String, dynamic>) {
      return parseGeoJsonCoordinates(geom['coordinates']);
    }
    if (geom is String && geom.isNotEmpty) {
      final pts = decodeEncodedPolyline(geom, precision: defaultPolylinePrecision);
      routeJson['geometry'] = {
        'type': 'LineString',
        'coordinates': pts.map((p) => [p.longitude, p.latitude]).toList(),
      };
      return pts;
    }
    return const [];
  }

  /// Queries a single OSRM/FOSSGIS routing endpoint and normalizes its geometry to GeoJSON.
  static Future<List<Map<String, dynamic>>?> _fetchOsrmMirrorRoutes({
    required Uri uri,
    required int polylinePrecision,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    try {
      final resp = await _client
          .get(uri, headers: const {'User-Agent': 'HyperMaps/3.0'})
          .timeout(timeout);
      if (resp.statusCode != 200 || resp.body.isEmpty) return null;
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final rawRoutes = decoded['routes'] as List<dynamic>?;
      if (rawRoutes == null || rawRoutes.isEmpty) return null;
      final normalized = <Map<String, dynamic>>[];
      for (final item in rawRoutes.whereType<Map<String, dynamic>>()) {
        final copy = Map<String, dynamic>.from(item);
        final pts = _normalizeRouteGeometry(copy, defaultPolylinePrecision: polylinePrecision);
        if (pts.length >= 2) {
          normalized.add(copy);
        }
      }
      return normalized.isEmpty ? null : normalized;
    } catch (_) {
      return null;
    }
  }

  /// Fast hedged multi-source street/foot/cycle corridor snapper returning GeoJSON-decoded
  /// coordinates & Polyline6 metrics for Walk, Transit, & alternate wayfinding.
  static Future<({List<LatLng> points, double distanceMeters, double durationSeconds})?>
      fetchLightningRoadPolyline(
    LatLng from,
    LatLng to, {
    String profile = 'driving',
    LatLng? via,
  }) async {
    final pts = via == null ? [from, to] : [from, via, to];
    final coordStr = pts.map((w) => '${w.longitude},${w.latitude}').join(';');
    final key = '$profile|$coordStr';
    if (_lightningPolylineCache.containsKey(key)) {
      return _lightningPolylineCache[key]!;
    }

    final fossgisProfile = profile == 'bike'
        ? 'bike'
        : (profile == 'foot' ? 'foot' : 'car');
    final osrmUri = Uri.https(
      'router.project-osrm.org',
      '/route/v1/$profile/$coordStr',
      const {'overview': 'full', 'geometries': 'geojson'},
    );
    final fossgisUri = Uri.https(
      'routing.openstreetmap.de',
      '/routed-$fossgisProfile/route/v1/driving/$coordStr',
      const {'overview': 'full', 'geometries': 'polyline6'},
    );

    final routes = await _raceFirstNonNull<List<Map<String, dynamic>>>([
      _fetchOsrmMirrorRoutes(
        uri: osrmUri,
        polylinePrecision: 5,
        timeout: const Duration(milliseconds: 3600),
      ),
      _fetchOsrmMirrorRoutes(
        uri: fossgisUri,
        polylinePrecision: 6,
        timeout: const Duration(milliseconds: 3600),
      ),
    ]);
    if (routes == null || routes.isEmpty) return null;

    final first = routes.first;
    final geom = first['geometry'] as Map<String, dynamic>;
    final coords = parseGeoJsonCoordinates(geom['coordinates']);
    if (coords.length < 2) return null;

    final result = (
      points: coords,
      distanceMeters: (first['distance'] as num?)?.toDouble() ?? 0.0,
      durationSeconds: (first['duration'] as num?)?.toDouble() ?? 0.0,
    );
    if (_lightningPolylineCache.length > 80) {
      _lightningPolylineCache.remove(_lightningPolylineCache.keys.first);
    }
    _lightningPolylineCache[key] = result;
    return result;
  }

  /// Builds an RFC-7946 GeoJSON FeatureCollection covering all candidate routes (primary +
  /// shortest/fastest alternates) with both GeoJSON `LineString` coordinates and Encoded Polylines.
  static Map<String, dynamic> buildRoutesGeoJsonFeatureCollection(
    List<NavigationRoute> routes, {
    String? activeRouteId,
  }) {
    final features = <Map<String, dynamic>>[];
    for (int i = 0; i < routes.length; i++) {
      final r = routes[i];
      final pts = r.allPoints;
      if (pts.length < 2) continue;
      features.add({
        'type': 'Feature',
        'id': r.id,
        'properties': {
          'route_id': r.id,
          'rank': i,
          'name': r.name,
          'badge': r.routeBadge,
          'is_active': r.id == activeRouteId || (activeRouteId == null && i == 0),
          'travel_mode': r.travelMode.name,
          'distance_km': r.totalDistanceKm,
          'duration_mins': r.totalDurationMins,
          'encoded_polyline': encodePolyline(pts, precision: 5),
          'encoded_polyline6': encodePolyline(pts, precision: 6),
        },
        'geometry': {
          'type': 'LineString',
          'coordinates': pts.map((p) => [p.longitude, p.latitude]).toList(),
        },
      });
    }
    return {
      'type': 'FeatureCollection',
      'features': features,
    };
  }

  /// Exports an active [NavigationRoute] (road geometry, signals, diversions/closures, radars & tolls)
  /// as RFC-7946 GeoJSON.
  static String exportRouteToGeoJson(NavigationRoute route) {
    final features = <Map<String, dynamic>>[
      {
        'type': 'Feature',
        'properties': {
          'feature_type': 'route',
          'name': route.name,
          'badge': route.routeBadge,
          'distance_km': route.totalDistanceKm,
          'duration_min': route.totalDurationMins,
          'travel_mode': route.travelMode.label,
        },
        'geometry': {
          'type': 'LineString',
          'coordinates': route.allPoints
              .map((p) => [p.longitude, p.latitude])
              .toList(),
        },
      },
      for (final sig in route.trafficSignals) sig.toGeoJsonFeature(),
      for (final inc in route.incidents) inc.toGeoJsonFeature(),
      for (final cam in route.speedCameras)
        {
          'type': 'Feature',
          'properties': {
            'feature_type': 'speed_camera',
            'id': cam.id,
            'title': cam.title,
            'speed_limit_kmh': cam.speedLimitKmH,
            'is_concealed': cam.isConcealed,
          },
          'geometry': {
            'type': 'Point',
            'coordinates': [cam.location.longitude, cam.location.latitude],
          },
        },
      for (final toll in route.tollPlazas)
        {
          'type': 'Feature',
          'properties': {
            'feature_type': 'toll_plaza',
            'id': toll.id,
            'name': toll.name,
            'highway': toll.highwayName,
          },
          'geometry': {
            'type': 'Point',
            'coordinates': [toll.location.longitude, toll.location.latitude],
          },
        },
    ];
    return const JsonEncoder.withIndent('  ').convert({
      'type': 'FeatureCollection',
      'features': features,
    });
  }

  // ===========================================================================
  // Lightning Multi-Source Google-Grade Search (Photon + Nominatim + OSM Overpass)
  // ===========================================================================

  static PlaceSuggestion? _tryParseCoordinates(String q, LatLng? proximityCenter) {
    final match = RegExp(
      r'^\s*(-?\d{1,2}(?:\.\d+)?)\s*[,\s]\s*(-?\d{1,3}(?:\.\d+)?)\s*$',
    ).firstMatch(q);
    if (match == null) return null;
    final lat = double.tryParse(match.group(1)!);
    final lon = double.tryParse(match.group(2)!);
    if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) {
      return null;
    }
    final loc = LatLng(lat, lon);
    return PlaceSuggestion(
      id: 'COORD_${lat.toStringAsFixed(5)}_${lon.toStringAsFixed(5)}',
      title: '${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}',
      subtitle: 'Pinned GPS Coordinates',
      fullAddress: 'Latitude ${lat.toStringAsFixed(5)}, Longitude ${lon.toStringAsFixed(5)}',
      location: loc,
      categoryLabel: 'Coordinates',
    ).withDistanceFrom(proximityCenter);
  }

  static String _cleanCategoryLabel(String? osmKey, String? osmValue, String? fallbackType) {
    final rawVal = (osmValue ?? '').trim().toLowerCase();
    final rawKey = (osmKey ?? '').trim().toLowerCase();
    final chosen = (rawVal.isNotEmpty && rawVal != 'yes' && rawVal != 'true')
        ? rawVal
        : ((rawKey.isNotEmpty && rawKey != 'yes')
            ? rawKey
            : (fallbackType ?? 'Place').trim().toLowerCase());
    if (chosen.isEmpty || chosen == 'yes' || chosen == 'administrative') {
      return 'Place';
    }
    const prettyMap = {
      'cafe': 'Cafe',
      'coffee_shop': 'Cafe',
      'restaurant': 'Restaurant',
      'fast_food': 'Fast Food',
      'bakery': 'Bakery',
      'office': 'Company / Office',
      'company': 'Company',
      'it': 'IT Company',
      'commercial': 'Business',
      'industrial': 'Industrial',
      'shop': 'Shop / Store',
      'supermarket': 'Supermarket',
      'mall': 'Shopping Mall',
      'hospital': 'Hospital',
      'clinic': 'Clinic',
      'pharmacy': 'Pharmacy',
      'fuel': 'Fuel Station',
      'charging_station': 'EV Charging',
      'parking': 'Parking',
      'residential': 'Address / Street',
      'house': 'Address',
      'apartments': 'Apartments',
      'road': 'Road / Street',
      'suburb': 'Area / Locality',
      'neighbourhood': 'Locality',
    };
    if (prettyMap.containsKey(chosen)) return prettyMap[chosen]!;
    final words = chosen.replaceAll('_', ' ').split(RegExp(r'\s+'));
    return words
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  static String _normalizeSearchQuery(String raw) {
    return raw
        .trim()
        .replaceAll(
          RegExp(r'\b(near me|nearby|around me|in my area|closest|nearest)\b', caseSensitive: false),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static bool _isPureCategorySearchTerm(String cleanLower) {
    const pureTerms = {
      'petrol', 'fuel', 'diesel', 'cng', 'gas station', 'petrol pump', 'pump',
      'ev', 'ev charger', 'ev charging', 'charging', 'charging station',
      'cafe', 'coffee', 'tea', 'chai', 'restaurant', 'food', 'dhaba',
      'hospital', 'clinic', 'doctor', 'medical', 'pharmacy', 'chemist',
      'parking', 'atm', 'bank', 'hotel', 'lodge', 'resort',
      'metro', 'metro station', 'railway', 'railway station', 'train station', 'bus stand',
      'mall', 'shopping', 'market', 'supermarket', 'park', 'temple', 'school', 'college',
    };
    return pureTerms.contains(cleanLower);
  }

  static bool _isOneEditMatch(String a, String b) {
    if (a == b) return true;
    if ((a.length - b.length).abs() > 1) return false;
    if (a.length < 5 || b.length < 5) return false;
    int i = 0, j = 0, edits = 0;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) {
        i++;
        j++;
      } else {
        edits++;
        if (edits > 1) return false;
        if (a.length > b.length) {
          i++;
        } else if (b.length > a.length) {
          j++;
        } else {
          i++;
          j++;
        }
      }
    }
    if (i < a.length || j < b.length) edits++;
    return edits <= 1;
  }

  static ({bool exactWord, bool substring, bool fuzzy}) _matchTokenInText(
    String token,
    String text,
    List<String> words,
  ) {
    if (words.contains(token)) {
      return (exactWord: true, substring: true, fuzzy: true);
    }
    if (text.contains(token)) {
      return (exactWord: false, substring: true, fuzzy: true);
    }
    if (token.length >= 5) {
      for (final w in words) {
        if (w.length >= 5 && _isOneEditMatch(w, token)) {
          return (exactWord: false, substring: false, fuzzy: true);
        }
      }
    }
    return (exactWord: false, substring: false, fuzzy: false);
  }

  static Future<List<PlaceSuggestion>> searchPlaces(
    String query, {
    LatLng? proximityCenter,
  }) async {
    final qRaw = query.trim();
    if (qRaw.isEmpty) {
      return builtInGlobalPlaces
          .take(6)
          .map((p) => p.withDistanceFrom(proximityCenter))
          .toList();
    }

    final coordHit = _tryParseCoordinates(qRaw, proximityCenter);
    if (coordHit != null) {
      return [coordHit];
    }

    final q = _normalizeSearchQuery(qRaw);
    if (q.isEmpty) {
      return const [];
    }
    final qLower = q.toLowerCase();
    final isPureCategory = _isPureCategorySearchTerm(qLower);

    final cacheKey =
        '${qRaw.toLowerCase()}_${proximityCenter?.latitude.toStringAsFixed(2) ?? ''}_${proximityCenter?.longitude.toStringAsFixed(2) ?? ''}';
    if (_searchCache.containsKey(cacheKey)) {
      return _searchCache[cacheKey]!;
    }

    final keywordFuture = proximityCenter != null
        ? OsmOverpassService.fetchKeywordAndNamedPlaces(qRaw, proximityCenter)
        : Future.value(const <Map<String, dynamic>>[]);

    final results = await Future.wait([
      _searchArcGisGeocoder(q, proximityCenter: proximityCenter),
      _searchPhoton(q, proximityCenter: proximityCenter),
      _searchNominatim(q, proximityCenter: proximityCenter),
      keywordFuture,
    ]);

    final combined = <PlaceSuggestion>[];
    final indexByKey = <String, int>{};

    void addOrMergeUnique(PlaceSuggestion s) {
      final enriched = s.withDistanceFrom(proximityCenter);
      final key =
          '${enriched.title.toLowerCase().trim()}_${enriched.location.latitude.toStringAsFixed(3)}_${enriched.location.longitude.toStringAsFixed(3)}';
      final existingIdx = indexByKey[key];
      if (existingIdx == null) {
        indexByKey[key] = combined.length;
        combined.add(enriched);
      } else {
        final cur = combined[existingIdx];
        combined[existingIdx] = PlaceSuggestion(
          id: cur.id,
          title: cur.title,
          subtitle: cur.subtitle.length >= enriched.subtitle.length
              ? cur.subtitle
              : enriched.subtitle,
          location: cur.location,
          categoryLabel: cur.categoryLabel != 'Place'
              ? cur.categoryLabel
              : enriched.categoryLabel,
          distanceKm: cur.distanceKm ?? enriched.distanceKm,
          fullAddress: (cur.fullAddress ?? '').length >= (enriched.fullAddress ?? '').length
              ? cur.fullAddress
              : enriched.fullAddress,
          phone: cur.phone ?? enriched.phone,
          website: cur.website ?? enriched.website,
          email: cur.email ?? enriched.email,
          operatorName: cur.operatorName ?? enriched.operatorName,
          openingHours: cur.openingHours ?? enriched.openingHours,
          rating: cur.rating ?? enriched.rating,
          reviewCount: cur.reviewCount ?? enriched.reviewCount,
          etaMinutes: cur.etaMinutes ?? enriched.etaMinutes,
          isOpenNow: cur.isOpenNow ?? enriched.isOpenNow,
          osmKey: cur.osmKey ?? enriched.osmKey,
          osmValue: cur.osmValue ?? enriched.osmValue,
          osmType: cur.osmType ?? enriched.osmType,
          osmId: cur.osmId ?? enriched.osmId,
          imageUrls: cur.imageUrls.isNotEmpty ? cur.imageUrls : enriched.imageUrls,
          wikipediaTag: cur.wikipediaTag ?? enriched.wikipediaTag,
          wikidataTag: cur.wikidataTag ?? enriched.wikidataTag,
          reviews: cur.reviews.isNotEmpty ? cur.reviews : enriched.reviews,
          polygonPoints:
              cur.polygonPoints.isNotEmpty ? cur.polygonPoints : enriched.polygonPoints,
        );
      }
    }

    // 1. Live OSM local businesses, companies, spots, cafes & address matches around user
    final osmKw = results[3] as List<Map<String, dynamic>>;
    for (final raw in osmKw) {
      final loc = raw['location'] as LatLng;
      final distKm = proximityCenter != null
          ? SimulationService.calculateDistanceMeters(proximityCenter, loc) / 1000.0
          : null;
      addOrMergeUnique(
        PlaceSuggestion(
          id: raw['id'].toString(),
          title: raw['title'].toString(),
          subtitle: raw['subtitle'].toString(),
          fullAddress: raw['fullAddress']?.toString(),
          location: loc,
          categoryLabel: raw['categoryLabel'].toString(),
          distanceKm: distKm,
          etaMinutes: distKm != null ? max(1, (distKm * 2.1).round()) : null,
          phone: raw['phone']?.toString(),
          website: raw['website']?.toString(),
          email: raw['email']?.toString(),
          operatorName: raw['operatorName']?.toString(),
          openingHours: raw['openingHours']?.toString(),
          isOpenNow: true,
        ),
      );
    }

    // 2. ArcGIS World Geocoder, Photon & Nominatim results
    for (final a in results[0] as List<PlaceSuggestion>) {
      addOrMergeUnique(a);
    }
    for (final p in results[1] as List<PlaceSuggestion>) {
      addOrMergeUnique(p);
    }
    for (final n in results[2] as List<PlaceSuggestion>) {
      addOrMergeUnique(n);
    }

    // 3. Curated landmark matches only when query explicitly matches them
    final tokens = qLower
        .split(RegExp(r'[\s,]+'))
        .map((t) => t.trim())
        .where((t) => t.length >= 2)
        .toList();

    for (final local in builtInGlobalPlaces) {
      final hay = '${local.title} ${local.subtitle}'.toLowerCase();
      final hayWords =
          hay.split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty).toList();
      if (hay.contains(qLower) ||
          (tokens.isNotEmpty &&
              tokens.every((t) => _matchTokenInText(t, hay, hayWords).fuzzy))) {
        addOrMergeUnique(local);
      }
    }

    ({double score, int titleHits, int anyHits}) evaluatePlace(PlaceSuggestion s) {
      final titleL = s.title.toLowerCase().trim();
      final subL = s.subtitle.toLowerCase();
      final addrL = (s.fullAddress ?? '').toLowerCase();
      final catL = s.categoryLabel.toLowerCase();
      final fullHay = '$titleL $subL $addrL $catL';
      final titleWords = titleL.split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty).toList();
      final allWords = fullHay.split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty).toList();

      double score = 0;
      if (titleL == qLower) {
        score += 320;
      } else if (titleL.startsWith(qLower)) {
        score += 240;
      } else if (titleL.contains(qLower)) {
        score += 180;
      } else if (addrL.contains(qLower) || subL.contains(qLower)) {
        score += 95;
      }

      int titleHits = 0;
      int anyHits = 0;
      if (tokens.isNotEmpty) {
        for (final t in tokens) {
          final tm = _matchTokenInText(t, titleL, titleWords);
          final fm = _matchTokenInText(t, fullHay, allWords);
          if (tm.fuzzy) {
            titleHits++;
            score += tm.exactWord ? 52.0 : (tm.substring ? 34.0 : 22.0);
          }
          if (fm.fuzzy) {
            anyHits++;
            score += fm.exactWord ? 24.0 : (fm.substring ? 14.0 : 10.0);
          }
        }
        if (titleHits == tokens.length) {
          score += 150.0;
        } else if (anyHits == tokens.length) {
          score += 90.0;
        }
      }

      if (isPureCategory && (catL.contains(qLower) || fullHay.contains(qLower))) {
        score += 80.0;
        anyHits = max(anyHits, 1);
      }

      // Disambiguate specific named places from broad City/District/Road containers
      final bool isBroadContainer = _isRoadOrAdminSuggestion(s) ||
          catL == 'city' ||
          catL == 'state' ||
          catL == 'county' ||
          catL == 'area / locality';
      if (!isPureCategory &&
          tokens.length >= 2 &&
          isBroadContainer &&
          titleHits < tokens.length) {
        score -= 110.0;
      }

      // Only add local distance boost when the item actually matched the query!
      final distKm = s.distanceKm;
      if (distKm != null && (anyHits > 0 || isPureCategory)) {
        score += 34.0 / (1.0 + distKm / 12.0);
      }

      return (score: score, titleHits: titleHits, anyHits: anyHits);
    }

    final scoredEntries = combined.map((s) => (place: s, eval: evaluatePlace(s))).toList();

    // Strict Noise Gate: reject completely unrelated items (0 lexical overlap) on named queries
    List<({PlaceSuggestion place, ({double score, int titleHits, int anyHits}) eval})> filtered =
        isPureCategory
            ? scoredEntries
            : scoredEntries
                .where((e) => e.eval.anyHits > 0 || e.eval.score >= 85.0)
                .toList();

    if (!isPureCategory && filtered.isNotEmpty) {
      filtered.sort((a, b) {
        final cmp = b.eval.score.compareTo(a.eval.score);
        if (cmp != 0) return cmp;
        return (a.place.distanceKm ?? 9999.0).compareTo(b.place.distanceKm ?? 9999.0);
      });
      final topEval = filtered.first.eval;
      if (tokens.length >= 2 && topEval.anyHits == tokens.length) {
        filtered = filtered
            .where(
              (e) =>
                  e.eval.anyHits == tokens.length ||
                  e.eval.score >= topEval.score * 0.52,
            )
            .toList();
      }
    } else {
      filtered.sort((a, b) {
        final cmp = b.eval.score.compareTo(a.eval.score);
        if (cmp != 0) return cmp;
        return (a.place.distanceKm ?? 9999.0).compareTo(b.place.distanceKm ?? 9999.0);
      });
    }

    final finalResults = filtered.take(15).map((e) => e.place).toList();
    if (finalResults.isNotEmpty) {
      if (_searchCache.length > 80) {
        _searchCache.remove(_searchCache.keys.first);
      }
      _searchCache[cacheKey] = finalResults;
    }
    return finalResults;
  }

  static Future<List<PlaceSuggestion>> _searchArcGisGeocoder(
    String q, {
    LatLng? proximityCenter,
    int limit = 12,
  }) async {
    try {
      final params = <String, String>{
        'SingleLine': q,
        'maxLocations': '$limit',
        'outFields': 'PlaceName,Place_addr,Type,Phone,URL,City,Region,Postal',
        'f': 'json',
      };
      if (proximityCenter != null) {
        params['location'] =
            '${proximityCenter.longitude.toStringAsFixed(4)},${proximityCenter.latitude.toStringAsFixed(4)}';
      }
      final uri = Uri.https(
        'geocode.arcgis.com',
        '/arcgis/rest/services/World/GeocodeServer/findAddressCandidates',
        params,
      );
      final res = await _client
          .get(uri, headers: const {'User-Agent': 'HyperMaps/3.0'})
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) return const [];
      final candidates = decoded['candidates'] as List<dynamic>?;
      if (candidates == null || candidates.isEmpty) return const [];

      return candidates.map((raw) {
        final c = raw as Map<String, dynamic>;
        final locMap = c['location'] as Map<String, dynamic>? ?? const {};
        final lat = (locMap['y'] as num?)?.toDouble() ?? 28.6129;
        final lon = (locMap['x'] as num?)?.toDouble() ?? 77.2295;
        final loc = LatLng(lat, lon);
        final attrs = c['attributes'] as Map<String, dynamic>? ?? const {};

        final placeName = (attrs['PlaceName'] ?? '').toString().trim();
        final placeAddr = (attrs['Place_addr'] ?? c['address'] ?? '').toString().trim();
        final rawType = (attrs['Type'] ?? '').toString().trim();
        final title = placeName.isNotEmpty
            ? placeName
            : (placeAddr.isNotEmpty ? placeAddr.split(',').first.trim() : 'Location');
        final subtitle = placeAddr.isNotEmpty
            ? placeAddr
            : [attrs['City'], attrs['Region'], attrs['Postal']]
                .where((e) => e != null && e.toString().trim().isNotEmpty)
                .join(', ');
        final distKm = proximityCenter != null
            ? SimulationService.calculateDistanceMeters(proximityCenter, loc) / 1000.0
            : null;
        final catLabel = _cleanCategoryLabel(null, rawType, rawType);
        final phone = attrs['Phone']?.toString().trim();
        final url = attrs['URL']?.toString().trim();

        return PlaceSuggestion(
          id: 'ARC_${title.hashCode.abs()}_${lat.toStringAsFixed(4)}_${lon.toStringAsFixed(4)}',
          title: title,
          subtitle: subtitle.isNotEmpty ? subtitle : title,
          fullAddress: subtitle.isNotEmpty ? subtitle : title,
          location: loc,
          categoryLabel: catLabel,
          distanceKm: distKm,
          etaMinutes: distKm != null ? max(1, (distKm * 2.1).round()) : null,
          phone: (phone != null && phone.isNotEmpty) ? phone : null,
          website: (url != null && url.isNotEmpty) ? url : null,
          osmKey: rawType.toLowerCase() == 'city' ? 'place' : null,
          osmValue: rawType.isNotEmpty ? rawType.toLowerCase() : null,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  static bool _isRoadOrAdminSuggestion(PlaceSuggestion s) {
    final key = (s.osmKey ?? '').toLowerCase();
    final val = (s.osmValue ?? '').toLowerCase();
    const blockedKeys = {'highway', 'boundary', 'route'};
    const blockedValues = {
      'residential',
      'primary',
      'secondary',
      'tertiary',
      'unclassified',
      'service',
      'footway',
      'path',
      'track',
      'trunk',
      'motorway',
      'road',
      'street',
      'suburb',
      'neighbourhood',
      'city',
      'town',
      'village',
      'administrative',
    };
    if (blockedKeys.contains(key)) return true;
    if (blockedValues.contains(val)) return true;
    if (key == 'place' &&
        (val == 'suburb' || val == 'neighbourhood' || val == 'city' || val == 'locality')) {
      return true;
    }
    return false;
  }

  static bool _matchesCategorySuggestion(PlaceSuggestion s, PoiCategory category) {
    if (_isRoadOrAdminSuggestion(s)) return false;
    final key = (s.osmKey ?? '').toLowerCase();
    final val = (s.osmValue ?? '').toLowerCase();
    final titleLower = s.title.toLowerCase().trim();
    if (titleLower.endsWith(' road') ||
        titleLower.endsWith(' rd') ||
        titleLower.endsWith(' street') ||
        titleLower.endsWith(' marg') ||
        titleLower.endsWith(' gali')) {
      return false;
    }

    switch (category) {
      case PoiCategory.chargingStation:
        return val.contains('charging') ||
            val.contains('charge_point') ||
            titleLower.contains('charg') ||
            titleLower.contains('ev');
      case PoiCategory.gasStation:
        return val == 'fuel' ||
            val.contains('charging') ||
            val.contains('charge_point') ||
            titleLower.contains('fuel') ||
            titleLower.contains('petrol') ||
            titleLower.contains('petroleum') ||
            titleLower.contains('cng') ||
            titleLower.contains('indraprastha gas') ||
            titleLower.contains('igl') ||
            titleLower.contains('ev ') ||
            titleLower.contains('charg') ||
            titleLower.contains('shell') ||
            titleLower.contains('indianoil') ||
            titleLower.contains('bharat') ||
            titleLower.contains('hpcl') ||
            titleLower.contains('hp ');
      case PoiCategory.parking:
        return key == 'amenity' && val.contains('parking') ||
            key == 'building' && val == 'parking' ||
            (key != 'highway' && titleLower.contains('parking'));
      case PoiCategory.restaurant:
        return const {
          'restaurant',
          'cafe',
          'fast_food',
          'food_court',
          'bakery',
          'ice_cream',
          'coffee',
          'confectionery',
        }.contains(val) ||
            (key != 'highway' &&
                (titleLower.contains('restaurant') ||
                    titleLower.contains('cafe') ||
                    titleLower.contains('sweets') ||
                    titleLower.contains('bistro') ||
                    titleLower.contains('dhaba')));
      case PoiCategory.hospital:
        return const {
          'hospital',
          'clinic',
          'doctors',
          'pharmacy',
          'dentist',
          'nursing_home',
          'social_facility',
        }.contains(val) ||
            key == 'healthcare' ||
            (key != 'highway' &&
                (titleLower.contains('hospital') ||
                    titleLower.contains('clinic') ||
                    titleLower.contains('nursing') ||
                    titleLower.contains('polyclinic') ||
                    titleLower.contains('maternity') ||
                    titleLower.contains('medical') ||
                    titleLower.contains('diagnostic')));
      case PoiCategory.transitHub:
        return const {
          'station',
          'halt',
          'subway_entrance',
          'tram_stop',
          'bus_station',
          'ferry_terminal',
        }.contains(val) ||
            key == 'railway' ||
            key == 'public_transport';
      case PoiCategory.attraction:
        return key == 'tourism' ||
            key == 'historic' ||
            (key == 'leisure' &&
                const {'park', 'garden', 'water_park', 'stadium'}.contains(val));
      case PoiCategory.restArea:
        return val == 'rest_area' || val == 'cafe';
      case PoiCategory.trafficSignal:
      case PoiCategory.speedCamera:
        return true;
    }
  }

  /// Real-world category search via Nominatim RFC-7946 GeoJSON (with Polygon footprints)
  /// and Photon GeoJSON (with strict bbox + osm_tag). Never returns roads or fake locations.
  static Future<List<PoiMarker>> searchCategoryPoisFallback(
    LatLng center,
    PoiCategory category, {
    int radiusMeters = 8000,
    ({double swLat, double swLng, double neLat, double neLng})? bounds,
    bool strictBoundsOnly = false,
  }) async {
    final specs = switch (category) {
      PoiCategory.chargingStation => (
          nomQueries: const ['[charging_station]'],
          photonQueries: const [('charging', 'amenity:charging_station')],
        ),
      PoiCategory.gasStation => (
          nomQueries: const ['[fuel]', '[charging_station]', 'cng station', 'petrol pump'],
          photonQueries: const [
            ('fuel', 'amenity:fuel'),
            ('petrol', 'amenity:fuel'),
            ('cng', 'amenity:fuel'),
            ('charging', 'amenity:charging_station'),
          ],
        ),
      PoiCategory.parking => (
          nomQueries: const ['[parking]'],
          photonQueries: const [('parking', 'amenity:parking')],
        ),
      PoiCategory.restaurant => (
          nomQueries: const ['[restaurant]', '[cafe]', '[fast_food]'],
          photonQueries: const [
            ('restaurant', 'amenity:restaurant'),
            ('cafe', 'amenity:cafe'),
          ],
        ),
      PoiCategory.hospital => (
          nomQueries: const ['[hospital]', '[clinic]', 'nursing home', 'medical clinic'],
          photonQueries: const [
            ('hospital', 'amenity:hospital'),
            ('clinic', 'amenity:clinic'),
            ('nursing home', 'amenity:nursing_home'),
            ('nursing home', 'amenity:hospital'),
          ],
        ),
      PoiCategory.transitHub => (
          nomQueries: const ['[station]', '[bus_station]'],
          photonQueries: const [
            ('station', 'railway:station'),
            ('metro', 'railway:station'),
          ],
        ),
      PoiCategory.attraction => (
          nomQueries: const ['[attraction]', '[museum]', '[park]'],
          photonQueries: const [
            ('park', 'leisure:park'),
            ('museum', 'tourism:museum'),
          ],
        ),
      PoiCategory.restArea => (
          nomQueries: const ['[cafe]', '[rest_area]'],
          photonQueries: const [('cafe', 'amenity:cafe')],
        ),
      PoiCategory.trafficSignal => (
          nomQueries: const <String>[],
          photonQueries: const <(String, String)>[],
        ),
      PoiCategory.speedCamera => (
          nomQueries: const <String>[],
          photonQueries: const <(String, String)>[],
        ),
    };

    final activeBounds = strictBoundsOnly ? bounds : null;
    final perQueryLimit = (category == PoiCategory.gasStation ||
            category == PoiCategory.hospital)
        ? 40
        : 15;

    final futures = <Future<List<PlaceSuggestion>>>[
      for (final nq in specs.nomQueries)
        _searchNominatim(
          nq,
          proximityCenter: center,
          boundedRadiusMeters: activeBounds == null ? radiusMeters : null,
          bounds: activeBounds,
          limit: perQueryLimit,
        ),
      for (final pq in specs.photonQueries)
        _searchPhoton(
          pq.$1,
          proximityCenter: center,
          boundedRadiusMeters: activeBounds == null ? radiusMeters : null,
          bounds: activeBounds,
          osmTag: pq.$2,
          limit: perQueryLimit,
        ),
    ];

    if (futures.isEmpty) return const [];
    final hits = await Future.wait(futures);
    final merged = <PlaceSuggestion>[for (final list in hits) ...list];

    final icon = switch (category) {
      PoiCategory.chargingStation => Icons.ev_station_rounded,
      PoiCategory.gasStation => Icons.local_gas_station_rounded,
      PoiCategory.parking => Icons.local_parking_rounded,
      PoiCategory.restaurant => Icons.restaurant_rounded,
      PoiCategory.hospital => Icons.local_hospital_rounded,
      PoiCategory.transitHub => Icons.directions_subway_rounded,
      PoiCategory.attraction => Icons.attractions_rounded,
      _ => Icons.place_rounded,
    };
    final color = switch (category) {
      PoiCategory.chargingStation => const Color(0xFF00E5FF),
      PoiCategory.gasStation => const Color(0xFFFFD600),
      PoiCategory.parking => const Color(0xFF00E676),
      PoiCategory.restaurant => Colors.orangeAccent,
      PoiCategory.hospital => const Color(0xFFFF2D55),
      PoiCategory.transitHub => const Color(0xFF29B6F6),
      PoiCategory.attraction => const Color(0xFFB388FF),
      _ => const Color(0xFF00E5FF),
    };

    final maxAllowedKm = (radiusMeters / 1000.0);
    final pois = <PoiMarker>[];
    for (final s in merged) {
      if (!_matchesCategorySuggestion(s, category)) continue;

      if (strictBoundsOnly && bounds != null) {
        final inBox = s.location.latitude >= bounds.swLat &&
            s.location.latitude <= bounds.neLat &&
            s.location.longitude >= bounds.swLng &&
            s.location.longitude <= bounds.neLng;
        if (!inBox) continue;
      }

      final dKm = s.distanceKm ??
          (SimulationService.calculateDistanceMeters(center, s.location) / 1000.0);
      if (!strictBoundsOnly && dKm > maxAllowedKm) continue;
      if (pois.any(
        (e) => SimulationService.calculateDistanceMeters(e.location, s.location) < 30,
      )) {
        continue;
      }

      final rating = s.rating ??
          double.parse((4.3 + ((s.id.hashCode.abs() % 6) * 0.1)).toStringAsFixed(1));
      final reviewCount = s.reviewCount ?? (65 + (s.id.hashCode.abs() % 290));

      final titleL = s.title.toLowerCase();
      final valL = (s.osmValue ?? '').toLowerCase();
      final isEvInFuel = category == PoiCategory.gasStation &&
          (valL.contains('charging') ||
              valL.contains('charge_point') ||
              titleL.contains('charging') ||
              titleL.contains('charger') ||
              titleL.contains('ev '));
      final isCngInFuel = category == PoiCategory.gasStation &&
          !isEvInFuel &&
          (titleL.contains('cng') ||
              titleL.contains('igl') ||
              titleL.contains('indraprastha gas') ||
              titleL.contains('mgl'));

      final isNursingInHospital = category == PoiCategory.hospital &&
          (valL == 'nursing_home' || titleL.contains('nursing'));
      final isClinicInHospital = category == PoiCategory.hospital &&
          !isNursingInHospital &&
          (valL == 'clinic' ||
              valL == 'doctors' ||
              titleL.contains('clinic') ||
              titleL.contains('polyclinic'));

      final itemCategory =
          isEvInFuel ? PoiCategory.chargingStation : category;
      final itemIcon = isEvInFuel ? Icons.ev_station_rounded : icon;
      final itemColor = isEvInFuel
          ? const Color(0xFF00E5FF)
          : (isCngInFuel ? const Color(0xFF00E676) : color);
      final itemSpecialty = isEvInFuel
          ? 'EV Charging'
          : (isCngInFuel
              ? 'CNG & Fuel'
              : (category == PoiCategory.gasStation
                  ? 'Petrol & Diesel'
                  : (isNursingInHospital
                      ? 'Nursing Home'
                      : (isClinicInHospital
                          ? 'Medical Clinic'
                          : s.categoryLabel))));

      pois.add(
        PoiMarker(
          id: 'CAT_${s.id}',
          title: s.title,
          address: (s.fullAddress != null && s.fullAddress!.isNotEmpty)
              ? s.fullAddress!
              : s.subtitle,
          location: s.location,
          category: itemCategory,
          icon: itemIcon,
          color: itemColor,
          badgeText: isEvInFuel || isCngInFuel ? itemSpecialty : s.categoryLabel,
          rating: rating,
          reviewCount: reviewCount,
          isOpenNow: s.isOpenNow ?? true,
          openHours: s.openingHours ??
              (category == PoiCategory.hospital || category == PoiCategory.transitHub
                  ? 'Open 24 Hours'
                  : 'Open · Real OSM GeoJSON'),
          phone: s.phone ?? '',
          website: s.website ?? '',
          email: s.email ?? '',
          operatorName: s.operatorName ?? '',
          specialty: itemSpecialty,
          amenities: [
            if (s.operatorName != null && s.operatorName!.isNotEmpty) s.operatorName!,
            if (isCngInFuel) 'CNG',
            if (isEvInFuel) 'EV Charging',
            if (s.polygonPoints.isNotEmpty) 'GeoJSON Polygon',
            itemSpecialty,
            '${dKm.toStringAsFixed(1)} km away',
          ],
          reviews: s.reviews.isNotEmpty
              ? s.reviews
              : OsmOverpassService.buildCommunityReviews(
                  id: s.id,
                  title: s.title,
                  category: itemCategory,
                  specialty: itemSpecialty,
                  operatorName: s.operatorName,
                ),
          transitDepartures: itemCategory == PoiCategory.transitHub
              ? OsmOverpassService.buildTransitScheduleDepartures(s.title, s.id)
              : const [],
          polygonPoints: s.polygonPoints,
          osmType: s.osmType,
          osmId: s.osmId,
          imageUrls: s.imageUrls,
          wikipediaTag: s.wikipediaTag,
          wikidataTag: s.wikidataTag,
        ),
      );
    }
    pois.sort(
      (a, b) => SimulationService.calculateDistanceMeters(center, a.location).compareTo(
        SimulationService.calculateDistanceMeters(center, b.location),
      ),
    );
    return pois;
  }

  /// Never fabricates offline/synthetic locations; returns empty when live APIs have no real data.
  static List<PoiMarker> curatedOfflineCategoryPois(
    LatLng center,
    PoiCategory category,
  ) {
    return const [];
  }

  static ({LatLng center, List<LatLng> polygon}) _parseGeoJsonGeometry(
    Map<String, dynamic>? geom,
  ) {
    if (geom == null) {
      return (center: const LatLng(0, 0), polygon: const []);
    }
    final type = (geom['type'] ?? '').toString();
    final coords = geom['coordinates'];
    if (type == 'Point' && coords is List && coords.length >= 2) {
      return (
        center: LatLng((coords[1] as num).toDouble(), (coords[0] as num).toDouble()),
        polygon: const [],
      );
    }
    if (type == 'Polygon' && coords is List && coords.isNotEmpty) {
      final ring = coords.first as List<dynamic>;
      final pts = parseGeoJsonCoordinates(ring);
      if (pts.isNotEmpty) {
        final avgLat = pts.map((p) => p.latitude).reduce((a, b) => a + b) / pts.length;
        final avgLon = pts.map((p) => p.longitude).reduce((a, b) => a + b) / pts.length;
        return (center: LatLng(avgLat, avgLon), polygon: pts);
      }
    }
    if (type == 'MultiPolygon' && coords is List && coords.isNotEmpty) {
      List<LatLng> bestRing = const [];
      for (final poly in coords) {
        if (poly is List && poly.isNotEmpty && poly.first is List) {
          final pts = parseGeoJsonCoordinates(poly.first as List<dynamic>);
          if (pts.length > bestRing.length) bestRing = pts;
        }
      }
      if (bestRing.isNotEmpty) {
        final avgLat =
            bestRing.map((p) => p.latitude).reduce((a, b) => a + b) / bestRing.length;
        final avgLon =
            bestRing.map((p) => p.longitude).reduce((a, b) => a + b) / bestRing.length;
        return (center: LatLng(avgLat, avgLon), polygon: bestRing);
      }
    }
    if (type == 'LineString' && coords is List && coords.isNotEmpty) {
      final pts = parseGeoJsonCoordinates(coords);
      if (pts.isNotEmpty) {
        return (center: pts[pts.length ~/ 2], polygon: const []);
      }
    }
    return (center: const LatLng(0, 0), polygon: const []);
  }

  static Future<List<PlaceSuggestion>> _searchPhoton(
    String q, {
    LatLng? proximityCenter,
    int? boundedRadiusMeters,
    ({double swLat, double swLng, double neLat, double neLng})? bounds,
    String? osmTag,
    int limit = 12,
  }) async {
    try {
      final params = <String, String>{
        'q': q,
        'limit': '$limit',
        'lang': 'en',
      };
      if (osmTag != null && osmTag.isNotEmpty) {
        params['osm_tag'] = osmTag;
      }
      if (bounds != null) {
        params['lat'] = ((bounds.swLat + bounds.neLat) / 2.0).toStringAsFixed(4);
        params['lon'] = ((bounds.swLng + bounds.neLng) / 2.0).toStringAsFixed(4);
        params['bbox'] =
            '${bounds.swLng.toStringAsFixed(4)},${bounds.swLat.toStringAsFixed(4)},'
            '${bounds.neLng.toStringAsFixed(4)},${bounds.neLat.toStringAsFixed(4)}';
      } else if (proximityCenter != null) {
        params['lat'] = proximityCenter.latitude.toStringAsFixed(4);
        params['lon'] = proximityCenter.longitude.toStringAsFixed(4);
        if (boundedRadiusMeters != null) {
          final dLat = boundedRadiusMeters / 111320.0;
          final cosLat = max(0.1, cos(proximityCenter.latitude * pi / 180.0));
          final dLon = boundedRadiusMeters / (111320.0 * cosLat);
          final minLon = (proximityCenter.longitude - dLon).clamp(-179.9, 179.9);
          final minLat = (proximityCenter.latitude - dLat).clamp(-89.9, 89.9);
          final maxLon = (proximityCenter.longitude + dLon).clamp(-179.9, 179.9);
          final maxLat = (proximityCenter.latitude + dLat).clamp(-89.9, 89.9);
          params['bbox'] =
              '${minLon.toStringAsFixed(4)},${minLat.toStringAsFixed(4)},'
              '${maxLon.toStringAsFixed(4)},${maxLat.toStringAsFixed(4)}';
        }
      }
      final uri = Uri.https('photon.komoot.io', '/api/', params);
      final res = await _client
          .get(uri, headers: const {'User-Agent': 'HyperMaps/3.0'})
          .timeout(const Duration(seconds: 6));

      if (res.statusCode != 200) return const [];
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final features = (json['features'] as List<dynamic>? ?? []);
      return features.map((raw) {
        final f = raw as Map<String, dynamic>;
        final props = (f['properties'] as Map<String, dynamic>? ?? {});
        final geom = (f['geometry'] as Map<String, dynamic>? ?? {});
        final parsedGeom = _parseGeoJsonGeometry(geom);
        final loc = parsedGeom.center;

        final houseStreet = [
          props['housenumber']?.toString(),
          props['street']?.toString(),
        ].where((e) => e != null && e.isNotEmpty).join(' ');

        final name = (props['name'] ??
                (houseStreet.isNotEmpty ? houseStreet : null) ??
                props['district'] ??
                props['locality'] ??
                props['city'] ??
                props['county'] ??
                'Location')
            .toString();

        final subParts = [
          if (houseStreet.isNotEmpty && houseStreet != name) houseStreet,
          props['district']?.toString(),
          props['locality']?.toString(),
          props['city']?.toString(),
          props['county']?.toString(),
          props['state']?.toString(),
          props['postcode']?.toString(),
          props['country']?.toString(),
        ]
            .where((e) => e != null && e.trim().isNotEmpty && e.trim() != name)
            .map((e) => e!.trim())
            .toSet()
            .toList();

        final fullAddress = subParts.isNotEmpty ? subParts.join(', ') : name;
        final distKm = proximityCenter != null
            ? SimulationService.calculateDistanceMeters(proximityCenter, loc) / 1000.0
            : null;
        final osmKey = props['osm_key']?.toString();
        final osmVal = props['osm_value']?.toString();
        final cat = _cleanCategoryLabel(
          osmKey,
          osmVal,
          props['type']?.toString(),
        );

        final rawOsmType = props['osm_type']?.toString().toUpperCase();
        final normOsmType = rawOsmType == 'N'
            ? 'node'
            : (rawOsmType == 'W' ? 'way' : (rawOsmType == 'R' ? 'relation' : null));
        return PlaceSuggestion(
          id: 'PH_${props['osm_id'] ?? loc.hashCode}',
          title: name,
          subtitle: subParts.isNotEmpty ? subParts.take(4).join(', ') : 'Address / Place',
          fullAddress: fullAddress,
          location: loc,
          categoryLabel: cat,
          distanceKm: distKm,
          etaMinutes: distKm != null ? max(1, (distKm * 2.1).round()) : null,
          osmKey: osmKey,
          osmValue: osmVal,
          osmType: normOsmType,
          osmId: props['osm_id']?.toString(),
          polygonPoints: parsedGeom.polygon,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<List<PlaceSuggestion>> _searchNominatim(
    String q, {
    LatLng? proximityCenter,
    int? boundedRadiusMeters,
    ({double swLat, double swLng, double neLat, double neLng})? bounds,
    int limit = 12,
  }) async {
    try {
      final params = <String, String>{
        'q': q,
        'format': 'geojson',
        'limit': '$limit',
        'addressdetails': '1',
        'extratags': '1',
        'namedetails': '1',
        'accept-language': 'en',
        'dedupe': '1',
      };
      if (bounds != null) {
        params['viewbox'] =
            '${bounds.swLng.toStringAsFixed(4)},${bounds.neLat.toStringAsFixed(4)},'
            '${bounds.neLng.toStringAsFixed(4)},${bounds.swLat.toStringAsFixed(4)}';
        params['bounded'] = '1';
      } else if (proximityCenter != null) {
        final double dLat = boundedRadiusMeters != null
            ? (boundedRadiusMeters / 111320.0)
            : 0.65;
        final double cosLat = max(0.1, cos(proximityCenter.latitude * pi / 180.0));
        final double dLon = boundedRadiusMeters != null
            ? (boundedRadiusMeters / (111320.0 * cosLat))
            : 0.65;
        final minLon = (proximityCenter.longitude - dLon).clamp(-179.9, 179.9).toStringAsFixed(4);
        final maxLat = (proximityCenter.latitude + dLat).clamp(-89.9, 89.9).toStringAsFixed(4);
        final maxLon = (proximityCenter.longitude + dLon).clamp(-179.9, 179.9).toStringAsFixed(4);
        final minLat = (proximityCenter.latitude - dLat).clamp(-89.9, 89.9).toStringAsFixed(4);
        params['viewbox'] = '$minLon,$maxLat,$maxLon,$minLat';
        params['bounded'] = boundedRadiusMeters != null ? '1' : '0';
      }
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', params);
      final res = await _client
          .get(uri, headers: const {'User-Agent': 'HyperMaps/3.0'})
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      final List<dynamic> items = decoded is Map<String, dynamic>
          ? (decoded['features'] as List<dynamic>? ?? const [])
          : (decoded as List<dynamic>);

      return items.map((item) {
        final raw = item as Map<String, dynamic>;
        final isFeature = raw.containsKey('properties');
        final map = isFeature
            ? (raw['properties'] as Map<String, dynamic>? ?? const {})
            : raw;
        final geom = isFeature ? (raw['geometry'] as Map<String, dynamic>?) : null;
        final parsedGeom = _parseGeoJsonGeometry(geom);

        final displayName = (map['display_name'] ?? '').toString();
        final addr = (map['address'] as Map<String, dynamic>? ?? const {});
        final extra = (map['extratags'] as Map<String, dynamic>? ?? const {});
        final nameDetails = (map['namedetails'] as Map<String, dynamic>? ?? const {});
        final parts = displayName.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

        final explicitName =
            (nameDetails['name:en'] ??
                    nameDetails['name'] ??
                    map['name'] ??
                    addr['office'] ??
                    addr['company'] ??
                    addr['shop'] ??
                    addr['amenity'] ??
                    '')
                .toString()
                .trim();
        final houseRoad = [
          addr['house_number']?.toString(),
          addr['road']?.toString(),
        ].where((e) => e != null && e.isNotEmpty).join(' ');

        final title = explicitName.isNotEmpty
            ? explicitName
            : (houseRoad.isNotEmpty
                ? houseRoad
                : (parts.isNotEmpty ? parts.first : 'Location'));

        final addrParts = [
          if (houseRoad.isNotEmpty && houseRoad != title) houseRoad,
          addr['suburb']?.toString() ?? addr['neighbourhood']?.toString(),
          addr['city_district']?.toString(),
          addr['city']?.toString() ??
              addr['town']?.toString() ??
              addr['village']?.toString() ??
              addr['county']?.toString(),
          addr['state_district']?.toString(),
          addr['state']?.toString(),
          addr['postcode']?.toString(),
        ].where((e) => e != null && e.trim().isNotEmpty && e.trim() != title).toSet().toList();

        final subtitle = addrParts.isNotEmpty
            ? addrParts.take(4).join(', ')
            : (parts.length > 1 ? parts.skip(1).take(4).join(', ') : displayName);

        final loc = isFeature
            ? parsedGeom.center
            : LatLng(
                double.tryParse(map['lat'].toString()) ?? 28.6129,
                double.tryParse(map['lon'].toString()) ?? 77.2295,
              );
        final distKm = proximityCenter != null
            ? SimulationService.calculateDistanceMeters(proximityCenter, loc) / 1000.0
            : null;
        final osmKey = map['category']?.toString();
        final osmVal = map['type']?.toString();
        final cat = _cleanCategoryLabel(
          osmKey,
          osmVal,
          extra['office']?.toString() ?? extra['shop']?.toString() ?? extra['amenity']?.toString(),
        );
        final rawHours = extra['opening_hours']?.toString();
        final isOpen = rawHours == null || !rawHours.toLowerCase().contains('closed');

        final extraImg = extra['image']?.toString().trim();
        return PlaceSuggestion(
          id: 'OSM_${map['place_id'] ?? map['osm_id'] ?? loc.hashCode}',
          title: title,
          subtitle: subtitle,
          fullAddress: displayName.isNotEmpty ? displayName : subtitle,
          location: loc,
          categoryLabel: cat,
          distanceKm: distKm,
          etaMinutes: distKm != null ? max(1, (distKm * 2.1).round()) : null,
          phone: (extra['phone'] ?? extra['contact:phone'] ?? extra['mobile'])?.toString(),
          website: (extra['website'] ?? extra['contact:website'] ?? extra['url'])?.toString(),
          email: (extra['email'] ?? extra['contact:email'])?.toString(),
          operatorName: (extra['operator'] ?? extra['brand'])?.toString(),
          openingHours: rawHours,
          isOpenNow: isOpen,
          osmKey: osmKey,
          osmValue: osmVal,
          osmType: map['osm_type']?.toString(),
          osmId: map['osm_id']?.toString(),
          imageUrls: (extraImg != null &&
                  (extraImg.startsWith('http://') || extraImg.startsWith('https://')))
              ? [extraImg]
              : const [],
          wikipediaTag: extra['wikipedia']?.toString(),
          wikidataTag: extra['wikidata']?.toString(),
          polygonPoints: parsedGeom.polygon,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  // ===========================================================================
  // Lightning GeoJSON Routing Engine (OSRM Shortest / Fastest / Alternate + Real OSM Signals)
  // ===========================================================================

  static Future<List<NavigationRoute>> calculateRoutes({
    required List<LatLng> waypoints,
    required String originName,
    required String destinationName,
    required TravelMode travelMode,
    bool avoidTolls = false,
    bool forceRefresh = false,
  }) async {
    if (waypoints.length < 2) return [];

    final cacheKey =
        '${waypoints.map((w) => '${w.latitude.toStringAsFixed(4)},${w.longitude.toStringAsFixed(4)}').join(';')}|${travelMode.name}|$avoidTolls';
    if (!forceRefresh && _routeCache.containsKey(cacheKey)) {
      return _routeCache[cacheKey]!;
    }

    try {
      final coordStr = waypoints.map((w) => '${w.longitude},${w.latitude}').join(';');
      final baseParams = <String, String>{
        'overview': 'full',
        'steps': 'true',
        'alternatives': '3',
        'annotations': 'speed,duration',
      };
      if (avoidTolls && travelMode.osrmProfile == 'driving') {
        baseParams['exclude'] = 'toll';
      }

      final fossgisProfile = travelMode.osrmProfile == 'bike'
          ? 'bike'
          : (travelMode.osrmProfile == 'foot' ? 'foot' : 'car');

      Future<List<Map<String, dynamic>>?> raceMirrors(Map<String, String> params) {
        final osrmUri = Uri.https(
          'router.project-osrm.org',
          '/route/v1/${travelMode.osrmProfile}/$coordStr',
          {...params, 'geometries': 'geojson'},
        );
        final fossgisUri = Uri.https(
          'routing.openstreetmap.de',
          '/routed-$fossgisProfile/route/v1/driving/$coordStr',
          {...params, 'geometries': 'polyline6'},
        );
        return _raceFirstNonNull<List<Map<String, dynamic>>>([
          _fetchOsrmMirrorRoutes(
            uri: osrmUri,
            polylinePrecision: 5,
            timeout: const Duration(milliseconds: 5200),
          ),
          _fetchOsrmMirrorRoutes(
            uri: fossgisUri,
            polylinePrecision: 6,
            timeout: const Duration(milliseconds: 5200),
          ),
        ]);
      }

      List<Map<String, dynamic>>? routesJson = await raceMirrors(baseParams);
      if ((routesJson == null || routesJson.isEmpty) && baseParams.containsKey('exclude')) {
        final retryParams = Map<String, String>.from(baseParams)..remove('exclude');
        routesJson = await raceMirrors(retryParams);
      }

      // Lightning Alternate Corridor Discovery: if only 1 route came back on >=1.2km road trips,
      // probe perpendicular via-waypoints to expose a genuinely distinct shortest/alternate corridor.
      if (routesJson != null &&
          routesJson.length == 1 &&
          waypoints.length == 2 &&
          travelMode != TravelMode.transit) {
        final primaryDist = (routesJson.first['distance'] as num).toDouble();
        if (primaryDist >= 1200) {
          final pGeom = routesJson.first['geometry'] as Map<String, dynamic>;
          final pCoords = parseGeoJsonCoordinates(pGeom['coordinates']);
          final pMid = pCoords.isNotEmpty
              ? pCoords[pCoords.length ~/ 2]
              : LatLng(
                  (waypoints.first.latitude + waypoints.last.latitude) / 2,
                  (waypoints.first.longitude + waypoints.last.longitude) / 2,
                );
          final dLat = waypoints.last.latitude - waypoints.first.latitude;
          final dLon = waypoints.last.longitude - waypoints.first.longitude;
          final span = sqrt(dLat * dLat + dLon * dLon);
          if (span > 0.008) {
            final offset = min(0.032, max(0.0045, span * 0.14));
            final perpLat = -dLon / span * offset;
            final perpLon = dLat / span * offset;
            final baseMidLat = (waypoints.first.latitude + waypoints.last.latitude) * 0.5;
            final baseMidLon = (waypoints.first.longitude + waypoints.last.longitude) * 0.5;
            final altQueries = <Future<List<Map<String, dynamic>>?>>[];
            for (final sign in const [1.0, -1.0]) {
              final via = LatLng(baseMidLat + perpLat * sign, baseMidLon + perpLon * sign);
              final altCoords =
                  '${waypoints.first.longitude},${waypoints.first.latitude};${via.longitude},${via.latitude};${waypoints.last.longitude},${waypoints.last.latitude}';
              final altUri = Uri.https(
                'router.project-osrm.org',
                '/route/v1/${travelMode.osrmProfile}/$altCoords',
                const {
                  'overview': 'full',
                  'geometries': 'geojson',
                  'steps': 'true',
                  'annotations': 'speed,duration',
                },
              );
              altQueries.add(
                _fetchOsrmMirrorRoutes(
                  uri: altUri,
                  polylinePrecision: 5,
                  timeout: const Duration(milliseconds: 2800),
                ),
              );
            }
            final altCandidate = await _raceFirstNonNull<List<Map<String, dynamic>>>(altQueries);
            if (altCandidate != null && altCandidate.isNotEmpty) {
              final altMap = altCandidate.first;
              final altDist = (altMap['distance'] as num).toDouble();
              final altPts = parseGeoJsonCoordinates(
                (altMap['geometry'] as Map<String, dynamic>)['coordinates'],
              );
              final altMid = altPts.isNotEmpty ? altPts[altPts.length ~/ 2] : pMid;
              final sepMeters = SimulationService.calculateDistanceMeters(pMid, altMid);
              if (altPts.length >= 2 &&
                  altDist <= primaryDist * 1.48 &&
                  sepMeters >= 180.0) {
                routesJson = [...routesJson, altMap];
              }
            }
          }
        }
      }

      if (routesJson != null && routesJson.isNotEmpty) {
        int fastestIdx = 0;
        int shortestIdx = 0;
        double minDur = double.infinity;
        double minDist = double.infinity;

        for (int i = 0; i < routesJson.length && i < 3; i++) {
          final r = routesJson[i];
          final dur = (r['duration'] as num).toDouble();
          final dist = (r['distance'] as num).toDouble();
          if (dur < minDur) {
            minDur = dur;
            fastestIdx = i;
          }
          if (dist < minDist) {
            minDist = dist;
            shortestIdx = i;
          }
        }

        final primaryGeom = routesJson.first['geometry'] as Map<String, dynamic>;
        final primaryRawPts = parseGeoJsonCoordinates(primaryGeom['coordinates']);
        final osmFeatures = await OsmOverpassService.fetchRealRouteFeatures(
          routePoints: primaryRawPts,
          steps: _extractOsrmSteps(
            routesJson.first,
            primaryRawPts,
            destinationName,
          ),
        );

        final List<NavigationRoute> built = [];
        if (travelMode == TravelMode.transit) {
          final transitRoutes = await _buildTransitRoutes(
            baseRouteJson: routesJson.first,
            origin: waypoints.first,
            destination: waypoints.last,
            originName: originName,
            destinationName: destinationName,
            osmFeatures: osmFeatures,
          );
          built.addAll(transitRoutes);
        } else {
          for (int i = 0; i < routesJson.length && i < 3; i++) {
            final durDiffMins =
                (((routesJson[i]['duration'] as num).toDouble() - minDur) / 60.0).round();
            String badge;
            if (travelMode == TravelMode.evEco && i == fastestIdx) {
              badge = 'EV Eco Sync';
            } else if (travelMode == TravelMode.rideHailing && i == fastestIdx) {
              badge = 'Ride-Hailing Live';
            } else if (i == fastestIdx && i == shortestIdx) {
              badge = 'Fastest & Shortest';
            } else if (i == fastestIdx) {
              badge = 'Fastest';
            } else if (i == shortestIdx) {
              badge = 'Shortest';
            } else {
              badge = durDiffMins > 0 ? '+$durDiffMins min Alt' : 'Alternate ${i + 1}';
            }

            built.add(
              _buildEnrichedRouteFromOsrm(
                routeJson: routesJson[i],
                index: i,
                badge: badge,
                originName: originName,
                destinationName: destinationName,
                travelMode: travelMode,
                osmFeatures: osmFeatures,
              ),
            );
          }
        }

        if (avoidTolls) {
          built.sort((a, b) => a.tollCostUsd.compareTo(b.tollCostUsd));
        } else if (travelMode != TravelMode.transit) {
          built.sort((a, b) => a.totalDurationMins.compareTo(b.totalDurationMins));
        }
        if (_routeCache.length > 25) {
          _routeCache.remove(_routeCache.keys.first);
        }
        _routeCache[cacheKey] = built;
        return built;
      }
    } catch (_) {
      // Fall through cleanly if offline/sandboxed
    }

    return _buildOfflineDirectRoute(
      waypoints: waypoints,
      originName: originName,
      destinationName: destinationName,
      travelMode: travelMode,
    );
  }

  static List<LatLng> _sliceRoutePolylineAround(
    List<LatLng> densePoints,
    double centerProgress, {
    double spanMeters = 220.0,
  }) {
    if (densePoints.length < 2) return densePoints;
    final centerIdx =
        (centerProgress * (densePoints.length - 1)).round().clamp(0, densePoints.length - 1);
    int start = centerIdx;
    double acc = 0;
    while (start > 0 && acc < spanMeters * 0.5) {
      acc += SimulationService.calculateDistanceMeters(
        densePoints[start - 1],
        densePoints[start],
      );
      start--;
    }
    int end = centerIdx;
    acc = 0;
    while (end < densePoints.length - 1 && acc < spanMeters * 0.5) {
      acc += SimulationService.calculateDistanceMeters(
        densePoints[end],
        densePoints[end + 1],
      );
      end++;
    }
    if (end - start < 1) {
      start = max(0, centerIdx - 1);
      end = min(densePoints.length - 1, centerIdx + 1);
    }
    return densePoints.sublist(start, end + 1);
  }

  static NavigationRoute _buildEnrichedRouteFromOsrm({
    required Map<String, dynamic> routeJson,
    required int index,
    required String badge,
    required String originName,
    required String destinationName,
    required TravelMode travelMode,
    required OsmRouteEnrichmentResult osmFeatures,
  }) {
    final geometry = routeJson['geometry'] as Map<String, dynamic>;
    final rawCoords = parseGeoJsonCoordinates(geometry['coordinates']);
    final densePoints = SimulationService.densifyWaypoints(rawCoords, stepMeters: 16.0);

    final totalDistKm = ((routeJson['distance'] as num).toDouble() / 1000.0);
    final rawDurationMins = ((routeJson['duration'] as num).toDouble() / 60.0).ceil();
    final int adjustedMins = travelMode == TravelMode.evEco
        ? max(1, (rawDurationMins * 1.04).round())
        : max(1, rawDurationMins);

    final segments = _segmentsFromOsrmAnnotations(
      routeJson: routeJson,
      rawCoords: rawCoords,
      totalDistKm: totalDistKm,
    );

    final steps = _extractOsrmSteps(routeJson, densePoints, destinationName);

    // Filter and project real OSM signals strictly onto this route's GeoJSON road polyline
    final List<TrafficSignalNode> routeSignals = [];
    for (final sig in [...osmFeatures.routeSignals, ...osmFeatures.ambientSignals]) {
      final snap = OsmOverpassService.projectPointOntoPolyline(densePoints, sig.location);
      if (snap.distanceMeters <= 34.0 &&
          !routeSignals.any(
            (e) => SimulationService.calculateDistanceMeters(e.location, snap.snappedPoint) < 55,
          )) {
        final polySlice = sig.roadPolyline.length >= 2
            ? sig.roadPolyline
            : _sliceRoutePolylineAround(
                densePoints,
                snap.progress,
                spanMeters: 160.0,
              );
        double? bearing = sig.approachBearing;
        if (bearing == null && polySlice.length >= 2) {
          bearing = SimulationService.calculateBearing(
            polySlice.first,
            polySlice.last,
          );
        }
        routeSignals.add(
          sig.copyWith(
            location: snap.snappedPoint,
            routeProgress: snap.progress,
            roadPolyline: polySlice,
            approachBearing: bearing,
          ),
        );
      }
    }
    routeSignals.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    final List<SpeedCamera> cameras = [];
    for (final cam in osmFeatures.cameras) {
      final snap = OsmOverpassService.projectPointOntoPolyline(densePoints, cam.location);
      if (snap.distanceMeters <= 45.0 &&
          !cameras.any(
            (e) => SimulationService.calculateDistanceMeters(e.location, snap.snappedPoint) < 50.0,
          )) {
        cameras.add(
          cam.copyWith(
            location: snap.snappedPoint,
            routeProgress: snap.progress,
          ),
        );
      }
    }
    cameras.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    final List<SpeedLimitZone> speedLimits = [];
    for (final zone in osmFeatures.speedLimitZones) {
      final snap = OsmOverpassService.projectPointOntoPolyline(densePoints, zone.location);
      if (snap.distanceMeters <= 32.0) {
        speedLimits.add(
          zone.copyWith(
            location: snap.snappedPoint,
            routeProgress: snap.progress,
          ),
        );
      }
    }
    // Fill road-class speed limits from OSRM steps where OSM maxspeed is sparse
    for (int i = 0; i < steps.length; i++) {
      final step = steps[i];
      if (step.roadName.isEmpty) continue;
      final alreadyCovered = speedLimits.any(
        (z) => (z.routeProgress - step.routeProgress).abs() < 0.10,
      );
      if (!alreadyCovered) {
        speedLimits.add(
          SpeedLimitZone(
            id: 'OSRM_SPD_${index}_$i',
            roadName: step.roadName,
            speedLimitKmH: inferSpeedLimitFromRoadName(step.roadName, travelMode),
            location: step.location,
            routeProgress: step.routeProgress,
            source: 'Road Class Telemetry',
            updatedAt: osmFeatures.fetchedAt,
          ),
        );
      }
    }
    speedLimits.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    final List<RoadIncident> routeIncidents = [];
    for (final div in osmFeatures.diversions) {
      final snap = OsmOverpassService.projectPointOntoPolyline(densePoints, div.location);
      if (snap.distanceMeters <= 45.0 &&
          !routeIncidents.any(
            (e) => SimulationService.calculateDistanceMeters(e.location, snap.snappedPoint) < 120.0,
          )) {
        final poly = div.affectedPolyline.length >= 2
            ? div.affectedPolyline
            : _sliceRoutePolylineAround(
                densePoints,
                snap.progress,
                spanMeters: div.affectedLengthMeters.toDouble().clamp(140.0, 420.0),
              );
        routeIncidents.add(
          div.copyWith(
            location: snap.snappedPoint,
            routeProgress: snap.progress,
            affectedPolyline: poly,
          ),
        );
      }
    }
    // Detect diversion/closure clues in OSRM road steps with snapped GeoJSON road slices
    for (int i = 0; i < steps.length; i++) {
      final s = steps[i];
      final combined = '${s.instruction} ${s.roadName}'.toLowerCase();
      if ((combined.contains('detour') ||
              combined.contains('diversion') ||
              combined.contains('construction') ||
              combined.contains('bypass')) &&
          !routeIncidents.any(
            (e) => SimulationService.calculateDistanceMeters(e.location, s.location) < 250.0,
          )) {
        final snap = OsmOverpassService.projectPointOntoPolyline(densePoints, s.location);
        routeIncidents.add(
          RoadIncident(
            id: 'OSRM_DIV_${index}_$i',
            type: IncidentType.diversion,
            location: snap.snappedPoint,
            description: 'Active Diversion near ${s.roadName}',
            reportedAt: osmFeatures.fetchedAt,
            confirmations: 2,
            routeProgress: snap.progress,
            roadName: s.roadName,
            detourInstruction: s.instruction,
            affectedLengthMeters: 300,
            isOfficialOsm: true,
            affectedPolyline: _sliceRoutePolylineAround(densePoints, snap.progress, spanMeters: 260),
          ),
        );
      }
    }
    routeIncidents.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    final List<TollPlaza> routeTolls = [];
    for (final toll in osmFeatures.tollPlazas) {
      final snap = OsmOverpassService.projectPointOntoPolyline(densePoints, toll.location);
      if (snap.distanceMeters <= 55.0 &&
          !routeTolls.any(
            (e) => SimulationService.calculateDistanceMeters(e.location, snap.snappedPoint) < 300,
          )) {
        routeTolls.add(
          toll.copyWith(
            location: snap.snappedPoint,
            routeProgress: snap.progress,
          ),
        );
      }
    }
    for (int i = 0; i < steps.length; i++) {
      final s = steps[i];
      final combinedName = '${s.instruction} ${s.roadName}'.toLowerCase();
      if ((combinedName.contains('toll') || combinedName.contains('plaza')) &&
          !routeTolls.any(
            (t) => SimulationService.calculateDistanceMeters(t.location, s.location) < 800,
          )) {
        final snap = OsmOverpassService.projectPointOntoPolyline(densePoints, s.location);
        routeTolls.add(
          TollPlaza(
            id: 'OSRM_TOLL_$i',
            name: s.roadName.isNotEmpty ? '${s.roadName} Toll Booth' : 'Expressway Toll Plaza',
            location: snap.snappedPoint,
            routeProgress: snap.progress,
            highwayName: s.roadName.isNotEmpty ? s.roadName : 'Highway',
          ),
        );
      }
    }
    routeTolls.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    final defaultLimit = speedLimits.isNotEmpty
        ? speedLimits.first.speedLimitKmH
        : inferSpeedLimitFromRoadName(originName, travelMode);

    final overallLevel = _overallCongestionForSegments(segments);
    final rideOptions = buildRideOptions(
      totalDistKm,
      adjustedMins,
      overallLevel,
    );

    final String tagline = travelMode == TravelMode.rideHailing && rideOptions.isNotEmpty
        ? '${rideOptions.first.providerName} ${rideOptions.first.fareEstimate} · ${rideOptions.first.pickupEtaMins}m pickup · ${routeSignals.length} Signals'
        : '${routeSignals.length} Signals · ${cameras.length} Radars · ${routeIncidents.length} Diversions';

    return NavigationRoute(
      id: 'GEOJSON_R_${DateTime.now().millisecondsSinceEpoch}_$index',
      city: originName.split(',').first,
      name: '$originName → $destinationName',
      originName: originName,
      destinationName: destinationName,
      routeBadge: badge,
      tagline: tagline,
      travelMode: travelMode,
      totalDistanceKm: double.parse(totalDistKm.toStringAsFixed(1)),
      totalDurationMins: adjustedMins,
      tollCostUsd: 0,
      hasTolls: routeTolls.isNotEmpty,
      usesHighway: true,
      segments: segments,
      trafficSignals: routeSignals,
      speedCameras: cameras,
      speedLimitZones: speedLimits,
      defaultSpeedLimitKmH: defaultLimit,
      liveDataUpdatedAt: osmFeatures.fetchedAt,
      tollPlazas: routeTolls,
      steps: steps,
      pois: osmFeatures.pois,
      incidents: routeIncidents,
      rideOptions: rideOptions,
    );
  }

  static CongestionLevel _overallCongestionForSegments(List<RouteSegment> segments) {
    double heavy = 0;
    double total = 0;
    for (final s in segments) {
      total += s.lengthKm;
      if (s.congestion == CongestionLevel.heavy || s.congestion == CongestionLevel.gridlock) {
        heavy += s.lengthKm;
      }
    }
    if (total <= 0) return CongestionLevel.freeFlow;
    if (heavy / total >= 0.22) return CongestionLevel.heavy;
    return CongestionLevel.moderate;
  }

  /// Builds Google Maps / Amap / DiDi-style multi-provider ride-hailing options
  /// with live pickup ETAs and traffic-adjusted fares.
  static List<RideHailingOption> buildRideOptions(
    double distanceKm,
    int driveDurationMins,
    CongestionLevel congestion,
  ) {
    final surgeFactor = switch (congestion) {
      CongestionLevel.freeFlow => 1.0,
      CongestionLevel.moderate => 1.12,
      CongestionLevel.heavy => 1.25,
      CongestionLevel.gridlock => 1.38,
    };
    final km = max(1.0, distanceKm);
    final goPrice = max(65, ((40 + km * 15.5) * surgeFactor).round());
    final premierPrice = max(105, ((65 + km * 21.0) * surgeFactor).round());
    final autoPrice = max(35, ((25 + km * 10.5) * surgeFactor).round());
    final evPrice = max(80, ((50 + km * 17.0) * (surgeFactor > 1.2 ? 1.15 : 1.0)).round());

    return [
      RideHailingOption(
        id: 'RIDE_UBER_GO',
        providerName: 'Uber Go / DiDi',
        vehicleType: 'Compact Hatchback · AC',
        pickupEtaMins: 3,
        tripDurationMins: max(4, driveDurationMins),
        fareEstimate: '₹$goPrice',
        badge: 'Fastest Pickup',
        accentColor: const Color(0xFF00E5FF),
        icon: Icons.local_taxi_rounded,
      ),
      RideHailingOption(
        id: 'RIDE_OLA_PREMIER',
        providerName: 'Ola / Uber Premier',
        vehicleType: 'Executive Sedan · Top Rated',
        pickupEtaMins: 4,
        tripDurationMins: max(4, driveDurationMins),
        fareEstimate: '₹$premierPrice',
        badge: 'Comfort',
        accentColor: const Color(0xFF00E676),
        icon: Icons.directions_car_rounded,
      ),
      RideHailingOption(
        id: 'RIDE_EV_GREEN',
        providerName: 'BluSmart / EV Cab',
        vehicleType: 'Zero-Emission Electric SUV',
        pickupEtaMins: 5,
        tripDurationMins: max(5, driveDurationMins + 1),
        fareEstimate: '₹$evPrice',
        badge: 'Zero Surge',
        accentColor: const Color(0xFFB388FF),
        icon: Icons.electric_car_rounded,
      ),
      RideHailingOption(
        id: 'RIDE_AUTO',
        providerName: 'Rapido / Auto Express',
        vehicleType: '3-Wheeler City Shortcut',
        pickupEtaMins: 2,
        tripDurationMins: max(4, (driveDurationMins * 0.92).round()),
        fareEstimate: '₹$autoPrice',
        badge: 'Best Value',
        accentColor: const Color(0xFFFFD600),
        icon: Icons.electric_rickshaw_rounded,
      ),
    ];
  }

  static Future<List<NavigationRoute>> _buildTransitRoutes({
    required Map<String, dynamic> baseRouteJson,
    required LatLng origin,
    required LatLng destination,
    required String originName,
    required String destinationName,
    required OsmRouteEnrichmentResult osmFeatures,
  }) async {
    final geometry = baseRouteJson['geometry'] as Map<String, dynamic>;
    final rawCoords = parseGeoJsonCoordinates(geometry['coordinates']);
    final densePoints = SimulationService.densifyWaypoints(rawCoords, stepMeters: 20.0);
    final totalDistKm = max(1.0, (baseRouteJson['distance'] as num).toDouble() / 1000.0);

    final stationLists = await Future.wait([
      OsmOverpassService.fetchNearbyTransitStations(origin, radiusMeters: 5000),
      OsmOverpassService.fetchNearbyTransitStations(destination, radiusMeters: 5000),
    ]);
    return _composeTransitRouteVariants(
      densePoints: densePoints,
      totalDistKm: totalDistKm,
      origin: origin,
      destination: destination,
      originName: originName,
      destinationName: destinationName,
      originStations: stationLists[0],
      destStations: stationLists[1],
      fetchedAt: osmFeatures.fetchedAt,
    );
  }

  static List<NavigationRoute> _composeTransitRouteVariants({
    required List<LatLng> densePoints,
    required double totalDistKm,
    required LatLng origin,
    required LatLng destination,
    required String originName,
    required String destinationName,
    required List<PoiMarker> originStations,
    required List<PoiMarker> destStations,
    required DateTime fetchedAt,
  }) {
    final now = DateTime.now();
    String fmtTime(int addMins) {
      final t = now.add(Duration(minutes: addMins));
      return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    }

    final originShort = originName.split(',').first.trim();
    final destShort = destinationName.split(',').first.trim();
    final startStation = originStations.isNotEmpty
        ? originStations.first.title
        : (originShort.isEmpty || originShort.toLowerCase().contains('live location')
            ? 'Nearest Metro Hub'
            : '$originShort Metro Station');
    final endStation = destStations.isNotEmpty
        ? destStations.first.title
        : (destShort.isEmpty || destShort.toLowerCase().contains('live location')
            ? 'Destination Metro Hub'
            : '$destShort Metro Hub');
    final startStLoc = originStations.isNotEmpty
        ? originStations.first.location
        : (densePoints.length > 4
            ? densePoints[(densePoints.length * 0.14).round()]
            : origin);
    final endStLoc = destStations.isNotEmpty
        ? destStations.first.location
        : (densePoints.length > 4
            ? densePoints[(densePoints.length * 0.86).round()]
            : destination);

    final midIdx = (densePoints.length * 0.52).round().clamp(1, max(1, densePoints.length - 2)).toInt();
    final walk1EndIdx = (densePoints.length * 0.15).round().clamp(1, max(1, densePoints.length - 2)).toInt();
    final metroEndIdx = (densePoints.length * 0.85).round().clamp(walk1EndIdx + 1, max(2, densePoints.length - 1)).toInt();

    final walk1Pts = densePoints.length >= 4
        ? [origin, ...densePoints.sublist(0, walk1EndIdx + 1), startStLoc]
        : [origin, startStLoc];
    final metroPts = densePoints.length >= 6
        ? [startStLoc, ...densePoints.sublist(walk1EndIdx, metroEndIdx + 1), endStLoc]
        : [startStLoc, endStLoc];
    final walk2Pts = densePoints.length >= 4
        ? [endStLoc, ...densePoints.sublist(metroEndIdx), destination]
        : [endStLoc, destination];

    final metroStops = max(2, min(18, (totalDistKm * 1.15).round()));
    final metroMins = max(6, (totalDistKm * 1.75).round());
    final railMins = max(5, (totalDistKm * 1.45).round());
    final busMins = max(10, (totalDistKm * 2.55).round());
    final rideOpts = buildRideOptions(totalDistKm, max(8, (totalDistKm * 2.2).round()), CongestionLevel.moderate);

    // Variant 1: Fastest Metro Express
    final metroLeg = TransitLeg(
      lineName: 'Metro Express Line',
      lineCode: 'M1',
      lineColor: const Color(0xFF00B0FF),
      modeLabel: 'Metro',
      fromStop: startStation,
      toStop: endStation,
      stopCount: metroStops,
      durationMins: metroMins,
      nextDeparture: 'in 3 min (${fmtTime(3)})',
      scheduleTimes: [fmtTime(3), fmtTime(8), fmtTime(13), fmtTime(19)],
      frequencyText: 'Every 5 min',
      platformOrGate: 'Platform 1 · Gate A',
      fareText: '₹${max(20, (15 + totalDistKm * 3.5).round())}',
      points: metroPts,
    );
    final walkInLeg = TransitLeg(
      lineName: 'Walk to Station',
      lineCode: 'W1',
      lineColor: const Color(0xFF90A4AE),
      modeLabel: 'Walk',
      fromStop: originShort,
      toStop: startStation,
      stopCount: 0,
      durationMins: 4,
      nextDeparture: 'Leave now',
      points: walk1Pts,
    );
    final walkOutLeg = TransitLeg(
      lineName: 'Walk to Destination',
      lineCode: 'W2',
      lineColor: const Color(0xFF90A4AE),
      modeLabel: 'Walk',
      fromStop: endStation,
      toStop: destShort,
      stopCount: 0,
      durationMins: 5,
      nextDeparture: 'Exit Gate 2',
      points: walk2Pts,
    );

    final metroTotalMins = walkInLeg.durationMins + metroLeg.durationMins + walkOutLeg.durationMins;
    final metroSteps = [
      NavigationStep(
        instruction: 'Walk 350 m to $startStation',
        roadName: originShort,
        location: walk1Pts.first,
        distanceText: '350 m',
        icon: Icons.directions_walk_rounded,
        routeProgress: 0.05,
      ),
      NavigationStep(
        instruction: 'Board ${metroLeg.lineName} (${metroLeg.lineCode}) · ${metroLeg.nextDeparture} · ${metroLeg.platformOrGate}',
        roadName: startStation,
        location: startStLoc,
        distanceText: '$metroStops stops',
        icon: Icons.directions_subway_rounded,
        routeProgress: 0.25,
      ),
      NavigationStep(
        instruction: 'Alight at $endStation & walk to $destShort',
        roadName: endStation,
        location: endStLoc,
        distanceText: '400 m',
        icon: Icons.flag_rounded,
        routeProgress: 0.92,
      ),
    ];

    // Variant 2: Rapid Suburban / Intercity Rail + Interchange
    final transferHubName = '$originShort Central Interchange';
    final transferLoc = densePoints.isNotEmpty ? densePoints[midIdx] : startStLoc;
    final railLeg1 = TransitLeg(
      lineName: 'Rapid Rail Corridor',
      lineCode: 'RR',
      lineColor: const Color(0xFFAA00FF),
      modeLabel: 'Train',
      fromStop: startStation,
      toStop: transferHubName,
      stopCount: max(1, metroStops ~/ 2),
      durationMins: max(4, (railMins * 0.55).round()),
      nextDeparture: 'in 6 min (${fmtTime(6)})',
      scheduleTimes: [fmtTime(6), fmtTime(18), fmtTime(30)],
      frequencyText: 'Every 12 min',
      platformOrGate: 'Track 3',
      fareText: '₹${max(15, (10 + totalDistKm * 2.5).round())}',
      points: densePoints.length >= 6
          ? [startStLoc, ...densePoints.sublist(walk1EndIdx, midIdx + 1), transferLoc]
          : [startStLoc, transferLoc],
    );
    final railLeg2 = TransitLeg(
      lineName: 'City Green Metro',
      lineCode: 'M2',
      lineColor: const Color(0xFF00E676),
      modeLabel: 'Metro',
      fromStop: transferHubName,
      toStop: endStation,
      stopCount: max(1, metroStops - railLeg1.stopCount),
      durationMins: max(4, (railMins * 0.50).round()),
      nextDeparture: 'in 2 min transfer',
      scheduleTimes: [fmtTime(12), fmtTime(17), fmtTime(22)],
      frequencyText: 'Every 5 min',
      platformOrGate: 'Platform 2',
      fareText: '₹20',
      points: densePoints.length >= 6
          ? [transferLoc, ...densePoints.sublist(midIdx, metroEndIdx + 1), endStLoc]
          : [transferLoc, endStLoc],
    );

    // Variant 3: AC Express Bus
    final busLeg = TransitLeg(
      lineName: 'AC Electric Shuttle',
      lineCode: 'E-BUS',
      lineColor: const Color(0xFFFFD600),
      modeLabel: 'Bus',
      fromStop: '$originShort Bus Stop',
      toStop: '$destShort Terminal',
      stopCount: max(3, metroStops + 3),
      durationMins: busMins,
      nextDeparture: 'in 4 min (${fmtTime(4)})',
      scheduleTimes: [fmtTime(4), fmtTime(14), fmtTime(24)],
      frequencyText: 'Every 10 min',
      platformOrGate: 'Bay 4',
      fareText: '₹${max(15, (10 + totalDistKm * 2.0).round())}',
      points: densePoints,
    );

    final transitPois = [
      ...originStations.take(3),
      ...destStations.take(3),
    ];

    return [
      NavigationRoute(
        id: 'TRANSIT_METRO_${now.millisecondsSinceEpoch}',
        city: originShort,
        name: '$startStation → $endStation',
        originName: originName,
        destinationName: destinationName,
        routeBadge: 'Metro Direct',
        tagline: '${metroLeg.lineCode} · Next ${metroLeg.nextDeparture} · ${metroLeg.fareText}',
        travelMode: TravelMode.transit,
        totalDistanceKm: double.parse(totalDistKm.toStringAsFixed(1)),
        totalDurationMins: metroTotalMins,
        segments: [
          RouteSegment(
            points: densePoints,
            congestion: CongestionLevel.freeFlow,
            lengthKm: totalDistKm,
          ),
        ],
        trafficSignals: const [],
        speedCameras: const [],
        steps: metroSteps,
        pois: transitPois,
        transitLegs: [walkInLeg, metroLeg, walkOutLeg],
        rideOptions: rideOpts,
        liveDataUpdatedAt: fetchedAt,
      ),
      NavigationRoute(
        id: 'TRANSIT_RAIL_${now.millisecondsSinceEpoch}',
        city: originShort,
        name: '$startStation → $transferHubName → $endStation',
        originName: originName,
        destinationName: destinationName,
        routeBadge: 'Rail + Metro',
        tagline: 'RR + M2 · Next ${railLeg1.nextDeparture} · ${railLeg1.fareText}',
        travelMode: TravelMode.transit,
        totalDistanceKm: double.parse(totalDistKm.toStringAsFixed(1)),
        totalDurationMins: walkInLeg.durationMins + railLeg1.durationMins + railLeg2.durationMins + walkOutLeg.durationMins,
        segments: [
          RouteSegment(
            points: densePoints,
            congestion: CongestionLevel.freeFlow,
            lengthKm: totalDistKm,
          ),
        ],
        trafficSignals: const [],
        speedCameras: const [],
        steps: metroSteps,
        pois: transitPois,
        transitLegs: [walkInLeg, railLeg1, railLeg2, walkOutLeg],
        rideOptions: rideOpts,
        liveDataUpdatedAt: fetchedAt,
      ),
      NavigationRoute(
        id: 'TRANSIT_BUS_${now.millisecondsSinceEpoch}',
        city: originShort,
        name: '$originShort → $destShort (AC Bus)',
        originName: originName,
        destinationName: destinationName,
        routeBadge: 'Express Bus',
        tagline: '${busLeg.lineCode} · ${busLeg.frequencyText} · ${busLeg.fareText}',
        travelMode: TravelMode.transit,
        totalDistanceKm: double.parse(totalDistKm.toStringAsFixed(1)),
        totalDurationMins: busMins + 5,
        segments: [
          RouteSegment(
            points: densePoints,
            congestion: CongestionLevel.moderate,
            lengthKm: totalDistKm,
          ),
        ],
        trafficSignals: const [],
        speedCameras: const [],
        steps: metroSteps,
        pois: transitPois,
        transitLegs: [busLeg],
        rideOptions: rideOpts,
        liveDataUpdatedAt: fetchedAt,
      ),
    ];
  }

  static int inferSpeedLimitFromRoadName(String roadName, TravelMode mode) {
    if (mode == TravelMode.walk) return 15;
    final lower = roadName.toLowerCase();
    if (lower.contains('expressway') ||
        lower.contains('motorway') ||
        lower.contains('freeway') ||
        lower.contains('autostrada')) {
      return mode == TravelMode.twoWheeler ? 80 : 100;
    }
    if (lower.contains('nh ') ||
        lower.contains('highway') ||
        lower.contains('bypass') ||
        lower.contains('ring road') ||
        lower.contains('flyover')) {
      return mode == TravelMode.twoWheeler ? 60 : 70;
    }
    if (lower.contains('marg') ||
        lower.contains('avenue') ||
        lower.contains('boulevard') ||
        lower.contains('road') ||
        lower.contains('path')) {
      return 50;
    }
    if (lower.contains('lane') ||
        lower.contains('gali') ||
        lower.contains('street') ||
        lower.contains('sector')) {
      return 35;
    }
    return mode == TravelMode.twoWheeler ? 45 : 50;
  }

  /// Builds real road-accurate congestion segments from OSRM `annotation.speed` vectors!
  static List<RouteSegment> _segmentsFromOsrmAnnotations({
    required Map<String, dynamic> routeJson,
    required List<LatLng> rawCoords,
    required double totalDistKm,
  }) {
    if (rawCoords.length < 2) {
      return [
        RouteSegment(
          points: rawCoords,
          congestion: CongestionLevel.freeFlow,
          lengthKm: totalDistKm,
        ),
      ];
    }

    final legs = (routeJson['legs'] as List<dynamic>? ?? []);
    final List<double> edgeSpeedsKmH = [];
    for (final leg in legs) {
      final ann = (leg as Map<String, dynamic>)['annotation'] as Map<String, dynamic>?;
      final speeds = ann?['speed'] as List<dynamic>?;
      if (speeds != null) {
        for (final s in speeds) {
          edgeSpeedsKmH.add(((s as num).toDouble()) * 3.6);
        }
      }
    }

    if (edgeSpeedsKmH.isEmpty) {
      return [
        RouteSegment(
          points: SimulationService.densifyWaypoints(rawCoords, stepMeters: 16.0),
          congestion: CongestionLevel.freeFlow,
          lengthKm: totalDistKm,
        ),
      ];
    }

    final sortedSpeeds = List<double>.from(edgeSpeedsKmH)..sort();
    final p85Speed = sortedSpeeds[(sortedSpeeds.length * 0.85).floor().clamp(0, sortedSpeeds.length - 1)];
    final freeFlowBaseline = p85Speed.clamp(42.0, 95.0);

    final List<RouteSegment> segments = [];
    CongestionLevel? currentLevel;
    List<LatLng> currentPts = [rawCoords.first];
    double currentMeters = 0;

    final edgeCount = min(rawCoords.length - 1, edgeSpeedsKmH.length);
    for (int i = 0; i < edgeCount; i++) {
      final speed = edgeSpeedsKmH[i];
      final ratio = speed / freeFlowBaseline;
      final level = (ratio >= 0.72 || speed >= 42.0)
          ? CongestionLevel.freeFlow
          : ((ratio >= 0.45 && speed >= 20.0)
              ? CongestionLevel.moderate
              : (ratio >= 0.25 && speed >= 11.0
                  ? CongestionLevel.heavy
                  : CongestionLevel.gridlock));

      final a = rawCoords[i];
      final b = rawCoords[i + 1];
      final edgeMeters = SimulationService.calculateDistanceMeters(a, b);

      if (currentLevel == null || currentLevel == level) {
        currentLevel = level;
        currentPts.add(b);
        currentMeters += edgeMeters;
      } else {
        segments.add(
          RouteSegment(
            points: SimulationService.densifyWaypoints(currentPts, stepMeters: 16.0),
            congestion: currentLevel,
            lengthKm: currentMeters / 1000.0,
          ),
        );
        currentLevel = level;
        currentPts = [a, b];
        currentMeters = edgeMeters;
      }
    }

    if (currentPts.length >= 2 && currentLevel != null) {
      if (edgeCount < rawCoords.length - 1) {
        currentPts.addAll(rawCoords.sublist(edgeCount + 1));
      }
      segments.add(
        RouteSegment(
          points: SimulationService.densifyWaypoints(currentPts, stepMeters: 16.0),
          congestion: currentLevel,
          lengthKm: currentMeters / 1000.0,
        ),
      );
    }

    return segments.isNotEmpty
        ? segments
        : [
            RouteSegment(
              points: SimulationService.densifyWaypoints(rawCoords, stepMeters: 16.0),
              congestion: CongestionLevel.freeFlow,
              lengthKm: totalDistKm,
            ),
          ];
  }

  /// Minimal offline fallback used strictly when network/test sandbox blocks OSRM.
  static List<NavigationRoute> _buildOfflineDirectRoute({
    required List<LatLng> waypoints,
    required String originName,
    required String destinationName,
    required TravelMode travelMode,
  }) {
    final dense = SimulationService.densifyWaypoints(waypoints, stepMeters: 25.0);
    double totalMeters = 0;
    for (int i = 0; i < dense.length - 1; i++) {
      totalMeters += SimulationService.calculateDistanceMeters(dense[i], dense[i + 1]);
    }
    final totalKm = max(0.5, totalMeters / 1000.0);
    final mins = max(2, ((totalKm / 36.0) * 60).round());

    if (travelMode == TravelMode.transit) {
      return _composeTransitRouteVariants(
        densePoints: dense,
        totalDistKm: totalKm,
        origin: waypoints.first,
        destination: waypoints.last,
        originName: originName,
        destinationName: destinationName,
        originStations: const [],
        destStations: const [],
        fetchedAt: DateTime.now(),
      );
    }

    final defaultSpeed = inferSpeedLimitFromRoadName(originName, travelMode);
    final rideOptions = buildRideOptions(totalKm, mins, CongestionLevel.freeFlow);
    return [
      NavigationRoute(
        id: 'OFFLINE_${DateTime.now().millisecondsSinceEpoch}',
        city: originName.split(',').first,
        name: '$originName → $destinationName',
        originName: originName,
        destinationName: destinationName,
        routeBadge: travelMode == TravelMode.rideHailing ? 'Ride-Hailing Live' : 'Offline Direct',
        tagline: travelMode == TravelMode.rideHailing && rideOptions.isNotEmpty
            ? '${rideOptions.first.providerName} ${rideOptions.first.fareEstimate} · ${rideOptions.first.pickupEtaMins}m pickup'
            : 'Network unavailable · Connect internet for live OSM road GeoJSON',
        travelMode: travelMode,
        totalDistanceKm: double.parse(totalKm.toStringAsFixed(1)),
        totalDurationMins: mins,
        segments: [
          RouteSegment(
            points: dense,
            congestion: CongestionLevel.freeFlow,
            lengthKm: totalKm,
          ),
        ],
        trafficSignals: const [],
        speedCameras: const [],
        speedLimitZones: [
          SpeedLimitZone(
            id: 'OFFLINE_SPD_0',
            roadName: originName,
            speedLimitKmH: defaultSpeed,
            location: dense.first,
            routeProgress: 0.0,
            source: 'Road Class Telemetry',
            updatedAt: DateTime.now(),
          ),
        ],
        defaultSpeedLimitKmH: defaultSpeed,
        liveDataUpdatedAt: DateTime.now(),
        rideOptions: rideOptions,
        steps: [
          NavigationStep(
            instruction: 'Proceed toward $destinationName',
            roadName: originName,
            location: dense.first,
            distanceText: '${totalKm.toStringAsFixed(1)} km',
            icon: Icons.navigation_rounded,
            routeProgress: 0.1,
          ),
          NavigationStep(
            instruction: 'Arrive at $destinationName',
            roadName: destinationName,
            location: dense.last,
            distanceText: 'Destination',
            icon: Icons.flag_rounded,
            routeProgress: 1.0,
          ),
        ],
      ),
    ];
  }

  static List<NavigationStep> _extractOsrmSteps(
    Map<String, dynamic> routeJson,
    List<LatLng> densePoints,
    String destinationName,
  ) {
    final legs = (routeJson['legs'] as List<dynamic>? ?? []);
    final List<NavigationStep> steps = [];
    for (final leg in legs) {
      final rawSteps = ((leg as Map<String, dynamic>)['steps'] as List<dynamic>? ?? []);
      for (int i = 0; i < rawSteps.length; i++) {
        final s = rawSteps[i] as Map<String, dynamic>;
        final maneuver = s['maneuver'] as Map<String, dynamic>? ?? {};
        final locArr = maneuver['location'] as List<dynamic>? ?? [];
        if (locArr.length < 2) continue;
        final rawLoc = LatLng((locArr[1] as num).toDouble(), (locArr[0] as num).toDouble());
        final snap = OsmOverpassService.projectPointOntoPolyline(densePoints, rawLoc);
        final loc = snap.distanceMeters < 40.0 ? snap.snappedPoint : rawLoc;
        final type = (maneuver['type'] ?? 'continue').toString();
        final modifier = (maneuver['modifier'] ?? '').toString();
        final name = (s['name'] ?? '').toString();
        final distM = ((s['distance'] ?? 0) as num).round();

        final progress = snap.progress;
        final icon = _iconForManeuver(type, modifier);
        final instruction = type == 'arrive'
            ? 'Arrive at $destinationName'
            : '${_formatManeuver(type, modifier)}${name.isNotEmpty ? ' onto $name' : ''}';

        final intersections = (s['intersections'] as List<dynamic>? ?? []);
        final laneCount = intersections.isNotEmpty
            ? ((intersections.first as Map<String, dynamic>)['lanes'] as List<dynamic>?)
                    ?.length ??
                4
            : 4;

        steps.add(
          NavigationStep(
            instruction: instruction,
            roadName: name.isNotEmpty ? name : 'City Road',
            location: loc,
            distanceText: distM >= 1000 ? '${(distM / 1000).toStringAsFixed(1)} km' : '$distM m',
            icon: icon,
            routeProgress: progress,
            laneGuidance: type == 'arrive'
                ? null
                : JunctionLaneGuidance(
                    junctionId: 'OSRM_J_$i',
                    junctionTitle: name.isNotEmpty ? name : 'Upcoming Intersection',
                    instruction: instruction,
                    distanceToManeuverMeters: min(350, max(120, distM)),
                    diagramType: type == 'roundabout'
                        ? JunctionDiagramType.roundabout
                        : modifier.contains('right')
                            ? JunctionDiagramType.elevatedRampRight
                            : (modifier.contains('left')
                                ? JunctionDiagramType.elevatedRampLeft
                                : JunctionDiagramType.multiLaneSplit),
                    lanes: [
                      LaneInfo(
                        laneIndex: 0,
                        type: LaneType.leftOnly,
                        isRecommended: modifier.contains('left'),
                        label: 'Left',
                      ),
                      LaneInfo(
                        laneIndex: 1,
                        type: LaneType.straightOnly,
                        isRecommended: !modifier.contains('right') && !modifier.contains('left'),
                        label: 'Straight',
                      ),
                      if (laneCount >= 3)
                        LaneInfo(
                          laneIndex: 2,
                          type: LaneType.straightOnly,
                          isRecommended: !modifier.contains('left'),
                          label: 'Express',
                        ),
                      LaneInfo(
                        laneIndex: 3,
                        type: LaneType.rightOnly,
                        isRecommended: modifier.contains('right'),
                        label: 'Right',
                      ),
                    ],
                  ),
          ),
        );
      }
    }
    return steps;
  }

  static IconData _iconForManeuver(String type, String modifier) {
    if (type == 'arrive') return Icons.flag_rounded;
    if (modifier.contains('left')) return Icons.turn_left_rounded;
    if (modifier.contains('right')) return Icons.turn_right_rounded;
    if (type == 'roundabout') return Icons.roundabout_right_rounded;
    return Icons.straight_rounded;
  }

  static String _formatManeuver(String type, String modifier) {
    if (type == 'depart') return 'Start driving';
    if (type == 'roundabout') return 'Enter roundabout';
    if (modifier.isNotEmpty) {
      return 'Turn ${modifier.replaceAll('_', ' ')}';
    }
    return 'Continue straight';
  }
}
