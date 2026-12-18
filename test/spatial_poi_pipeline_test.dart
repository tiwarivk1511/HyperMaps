import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_maps/models/poi_marker.dart';
import 'package:hyper_maps/providers/navigation_provider.dart';
import 'package:hyper_maps/services/osm_overpass_service.dart';
import 'package:hyper_maps/services/place_enrichment_service.dart';
import 'package:hyper_maps/services/spatial_poi_pipeline_service.dart';
import 'package:latlong2/latlong.dart';

class _GeoJsonMockHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _GeoJsonMockHttpClient();
}

class _GeoJsonMockHttpClient implements HttpClient {
  static int requestCount = 0;

  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requestCount++;
    return _GeoJsonMockRequest(url);
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    requestCount++;
    return _GeoJsonMockRequest(url);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _GeoJsonMockRequest implements HttpClientRequest {
  final Uri url;
  _GeoJsonMockRequest(this.url);
  @override
  final HttpHeaders headers = _MockHeaders();
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  int contentLength = -1;
  @override
  bool persistentConnection = true;
  @override
  Future<void> addStream(Stream<List<int>> stream) async => stream.drain<void>();
  @override
  Future<HttpClientResponse> close() async => _GeoJsonMockResponse(url);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _MockHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void forEach(void Function(String name, List<String> values) action) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _GeoJsonMockResponse extends Stream<List<int>> implements HttpClientResponse {
  final Uri url;
  _GeoJsonMockResponse(this.url);

  @override
  int get statusCode => 200;
  @override
  int get contentLength => -1;
  @override
  String get reasonPhrase => 'OK';
  @override
  bool get isRedirect => false;
  @override
  bool get persistentConnection => false;
  @override
  List<RedirectInfo> get redirects => const [];
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  HttpHeaders get headers => _MockHeaders();

  String _payload() {
    // Empty remote location simulation (no real POIs anywhere)
    if (url.toString().contains('0.0000') && url.toString().contains('0.000')) {
      return jsonEncode(
        url.host.contains('overpass')
            ? {'elements': []}
            : {'type': 'FeatureCollection', 'features': []},
      );
    }

    if (url.host.contains('nominatim.openstreetmap.org')) {
      final q = (url.queryParameters['q'] ?? '').toLowerCase();
      if (q.contains('fuel')) {
        // Real GeoJSON Polygon feature in London or Tokyo based on viewbox
        final vb = url.queryParameters['viewbox'] ?? '';
        if (vb.contains('139.')) {
          return jsonEncode({
            'type': 'FeatureCollection',
            'features': [
              {
                'type': 'Feature',
                'geometry': {
                  'type': 'Polygon',
                  'coordinates': [
                    [
                      [139.6510, 35.6765],
                      [139.6515, 35.6765],
                      [139.6515, 35.6770],
                      [139.6510, 35.6770],
                      [139.6510, 35.6765],
                    ]
                  ],
                },
                'properties': {
                  'place_id': 8801,
                  'category': 'amenity',
                  'type': 'fuel',
                  'display_name': 'ENEOS Shinjuku Service Station, Tokyo',
                  'extratags': {'opening_hours': '24/7'},
                },
              },
            ],
          });
        }
        return jsonEncode({
          'type': 'FeatureCollection',
          'features': [
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [-0.1280, 51.5080],
              },
              'properties': {
                'place_id': 8802,
                'category': 'amenity',
                'type': 'fuel',
                'display_name': 'Shell Trafalgar Station, London',
              },
            },
          ],
        });
      }
      if (q.contains('hospital')) {
        return jsonEncode({
          'type': 'FeatureCollection',
          'features': [
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [139.6520, 35.6775],
              },
              'properties': {
                'place_id': 8803,
                'category': 'amenity',
                'type': 'hospital',
                'display_name': 'Tokyo Metropolitan Hospital, Shibuya',
              },
            },
          ],
        });
      }
      return jsonEncode({'type': 'FeatureCollection', 'features': []});
    }

    if (url.host.contains('photon.komoot.io')) {
      return jsonEncode({'type': 'FeatureCollection', 'features': []});
    }

    if (url.host.contains('api.openstreetmap.org') && url.path.contains('/api/0.6/node/7035164731')) {
      return jsonEncode({
        'elements': [
          {
            'type': 'node',
            'id': 7035164731,
            'tags': {
              'name': 'Shree Tilak Hospital and Trauma Hospital',
              'addr:full': '183, Sarvodaya Nagar, Vijay Nagar, By Pass Chowk',
              'addr:city': 'Ghaziabad',
              'addr:postcode': '201001',
              'contact:phone': '+91-120-2841000',
              'website': 'https://shreetilakhospital.example',
              'email': 'care@shreetilakhospital.example',
              'operator': 'Tilak Healthcare',
              'opening_hours': '24/7',
              'wikidata': 'Q999001',
            },
          }
        ],
      });
    }

    if (url.host.contains('wikidata.org') && url.path.contains('Q999001')) {
      return jsonEncode({
        'entities': {
          'Q999001': {
            'claims': {
              'P18': [
                {
                  'mainsnak': {
                    'datavalue': {'value': 'Tilak_Hospital_Exterior.jpg'},
                  },
                },
              ],
            },
          },
        },
      });
    }

    if (url.host.contains('wikipedia.org') || url.host.contains('commons.wikimedia.org')) {
      return jsonEncode({'query': {'search': [], 'pages': {}}});
    }

    if (url.path.contains('/api/interpreter')) {
      final ql = url.queryParameters['data'] ?? '';
      // Ghaziabad / Noida Fuel 0-15km + strict bounds test fixture
      if (ql.contains('fuel') &&
          (ql.contains('28.624') ||
              ql.contains('28.610') ||
              ql.contains('28.6200,77.4250'))) {
        return jsonEncode({
          'elements': [
            {
              'type': 'node',
              'id': 50001,
              'lat': 28.6250,
              'lon': 77.4290,
              'tags': {
                'amenity': 'fuel',
                'name': 'IGL CNG Station Girdharpur',
                'fuel:cng': 'yes',
              },
            },
            {
              'type': 'node',
              'id': 50002,
              'lat': 28.6260,
              'lon': 77.4310,
              'tags': {
                'amenity': 'fuel',
                'name': 'Bharat Petroleum Pump',
              },
            },
            {
              'type': 'node',
              'id': 50003,
              'lat': 28.6270,
              'lon': 77.4320,
              'tags': {
                'amenity': 'charging_station',
                'name': 'Tata Power EV Hub',
              },
            },
            {
              'type': 'node',
              'id': 50004,
              'lat': 28.7200,
              'lon': 77.4900,
              'tags': {
                'amenity': 'fuel',
                'name': '12km Highway Petrol & CNG',
                'fuel:cng': 'yes',
              },
            },
          ],
        });
      }
      if (ql.contains('hospital') &&
          (ql.contains('28.624') || ql.contains('28.6200,77.4250'))) {
        return jsonEncode({
          'elements': [
            {
              'type': 'node',
              'id': 60001,
              'lat': 28.6252,
              'lon': 77.4292,
              'tags': {
                'amenity': 'hospital',
                'name': 'Anand Multi-Specialty Hospital',
              },
            },
            {
              'type': 'node',
              'id': 60002,
              'lat': 28.6264,
              'lon': 77.4314,
              'tags': {
                'amenity': 'clinic',
                'name': 'City Care Polyclinic & Clinic',
              },
            },
            {
              'type': 'node',
              'id': 60003,
              'lat': 28.6275,
              'lon': 77.4325,
              'tags': {
                'amenity': 'nursing_home',
                'name': 'Shanti Nursing Home',
              },
            },
            {
              'type': 'node',
              'id': 60004,
              'lat': 28.7210,
              'lon': 77.4910,
              'tags': {
                'amenity': 'hospital',
                'name': '12km Regional Medical Center',
              },
            },
          ],
        });
      }
    }

    return jsonEncode({'elements': []});
  }

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final bytes = utf8.encode(_payload());
    return Stream<List<int>>.fromIterable([bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

PoiMarker _poi({
  required String id,
  required String title,
  required LatLng loc,
  required PoiCategory category,
  double rating = 4.5,
  int reviews = 100,
  bool isOpen = true,
  String openHours = 'Open Now',
}) {
  return PoiMarker(
    id: id,
    title: title,
    address: 'Test Address',
    location: loc,
    category: category,
    icon: Icons.place_rounded,
    color: Colors.cyan,
    rating: rating,
    reviewCount: reviews,
    isOpenNow: isOpen,
    openHours: openHours,
  );
}

void main() {
  setUpAll(() {
    HttpOverrides.global = _GeoJsonMockHttpOverrides();
  });

  setUp(() {
    OsmOverpassService.resetCachesForTesting();
    _GeoJsonMockHttpClient.requestCount = 0;
  });

  test('Bayesian prominence prevents 5-star 1-review from beating 4.6-star 500-reviews', () {
    const anchor = LatLng(51.5074, -0.1278);
    final lowSample = _poi(
      id: 'low',
      title: 'New Cafe',
      loc: const LatLng(51.5080, -0.1278),
      category: PoiCategory.restaurant,
      rating: 5.0,
      reviews: 1,
    );
    final established = _poi(
      id: 'high',
      title: 'Popular Bistro',
      loc: const LatLng(51.5080, -0.1278),
      category: PoiCategory.restaurant,
      rating: 4.6,
      reviews: 500,
    );

    final ranked = SpatialPoiPipelineService.rankCandidates(
      [lowSample, established],
      anchor,
      PoiCategory.restaurant,
      hourOfDay: 13,
    );
    expect(ranked.first.id, 'high');
  });

  test('Route-detour scoring, open/closed penalty, and time-of-day boost work accurately', () {
    const anchor = LatLng(28.6100, 77.2250);
    final route = [
      const LatLng(28.6100, 77.2200),
      const LatLng(28.6100, 77.2500),
    ];

    final onRoute = _poi(
      id: 'on_route',
      title: 'On Route EV Charger',
      loc: const LatLng(28.6102, 77.2400),
      category: PoiCategory.chargingStation,
      isOpen: true,
    );
    final offRoute = _poi(
      id: 'off_route',
      title: 'Off Route EV Charger',
      loc: const LatLng(28.6280, 77.2250),
      category: PoiCategory.chargingStation,
      isOpen: true,
    );
    final closedOnRoute = _poi(
      id: 'closed_on_route',
      title: 'Closed EV Charger',
      loc: const LatLng(28.6101, 77.2260),
      category: PoiCategory.chargingStation,
      isOpen: false,
    );

    final ranked = SpatialPoiPipelineService.rankCandidates(
      [offRoute, onRoute],
      anchor,
      PoiCategory.chargingStation,
      routePolyline: route,
      hourOfDay: 10,
    );
    expect(ranked.first.id, 'on_route');
    expect(ranked.last.id, 'off_route');

    final openClosedRanked = SpatialPoiPipelineService.rankCandidates(
      [closedOnRoute, onRoute],
      anchor,
      PoiCategory.chargingStation,
      routePolyline: route,
      hourOfDay: 10,
    );
    expect(openClosedRanked.first.id, 'on_route');
    expect(openClosedRanked.last.id, 'closed_on_route');

    final hospNight = SpatialPoiPipelineService.timeOfDayCategoryBoost(
      PoiCategory.hospital,
      2,
    );
    final attrNight = SpatialPoiPipelineService.timeOfDayCategoryBoost(
      PoiCategory.attraction,
      2,
    );
    expect(hospNight, greaterThan(attrNight));
  });

  test('Geohash 5-minute TTL cache serves repeated queries in the same grid cell', () async {
    const londonCenter = LatLng(51.5074, -0.1278);
    final first = await SpatialPoiPipelineService.fetchAndRankPois(
      anchor: londonCenter,
      category: PoiCategory.gasStation,
    );
    expect(first, isNotEmpty);
    final countAfterFirst = _GeoJsonMockHttpClient.requestCount;
    expect(countAfterFirst, greaterThan(0));

    // Slightly panned within same precision-6 geohash cell
    final second = await SpatialPoiPipelineService.fetchAndRankPois(
      anchor: const LatLng(51.5075, -0.1277),
      category: PoiCategory.gasStation,
    );
    expect(second, isNotEmpty);
    expect(identical(first, second), isTrue);
    expect(_GeoJsonMockHttpClient.requestCount, countAfterFirst);
  });

  test('Never fabricates fake pins when real GeoJSON/OSM APIs return empty', () async {
    const oceanNullIsland = LatLng(0.0, 0.0);
    final results = await SpatialPoiPipelineService.fetchAndRankPois(
      anchor: oceanNullIsland,
      category: PoiCategory.gasStation,
    );
    expect(results, isEmpty);
  });

  test('Category chips extract GeoJSON Polygons at map center & cancel rapid consecutive taps', () async {
    final provider = NavigationProvider();

    // Pan to Tokyo and tap Fuel -> extracts real Nominatim GeoJSON Polygon footprint
    const tokyo = LatLng(35.6762, 139.6503);
    provider.focusOnLocation(tokyo, zoom: 14.5);
    await provider.selectPoiCategory(PoiCategory.gasStation);

    expect(provider.selectedPoiCategory, PoiCategory.gasStation);
    expect(provider.visiblePois, isNotEmpty);
    expect(provider.visiblePois.first.title, contains('ENEOS'));
    expect(provider.visiblePois.first.polygonPoints.length, greaterThanOrEqualTo(3));

    final geojson = provider.activeGeoJsonFeatureCollection;
    final features = geojson['features'] as List<dynamic>;
    expect(
      features.any((f) => (f['geometry'] as Map)['type'] == 'Polygon'),
      isTrue,
    );

    // Rapid consecutive taps: Parking -> Restaurants -> Hospitals; only Hospitals wins
    final f1 = provider.selectPoiCategory(PoiCategory.parking);
    final f2 = provider.selectPoiCategory(PoiCategory.restaurant);
    final f3 = provider.selectPoiCategory(PoiCategory.hospital);
    await Future.wait([f1, f2, f3]);

    expect(provider.selectedPoiCategory, PoiCategory.hospital);
    expect(provider.visiblePois, isNotEmpty);
    expect(
      provider.visiblePois.every((p) => p.category == PoiCategory.hospital),
      isTrue,
    );

    // Zoom change > 20% threshold also shows "Search this area" button
    expect(provider.showSearchThisAreaButton, isFalse);
    provider.onMapCameraChanged(tokyo, 13.0);
    expect(provider.showSearchThisAreaButton, isTrue);

    provider.dispose();
  });

  test('Fuel chip fetches CNG, Petrol & EV within 0-15km and Search This Area filters strict screen bounds', () async {
    final provider = NavigationProvider();
    const anchor = LatLng(28.6240, 77.4280);
    provider.focusOnLocation(anchor, zoom: 14.5);

    expect(
      SpatialPoiPipelineService.getCategorySearchRadius(PoiCategory.gasStation),
      15000.0,
    );

    // 1. Selecting Fuel returns CNG, Petrol, and EV stations across 0-15 km
    await provider.selectPoiCategory(PoiCategory.gasStation);
    final titles = provider.visiblePois.map((p) => p.title).toList();
    expect(titles, contains('IGL CNG Station Girdharpur'));
    expect(titles, contains('Bharat Petroleum Pump'));
    expect(titles, contains('Tata Power EV Hub'));
    expect(titles, contains('12km Highway Petrol & CNG'));

    // 2. Panning + tapping "Search this area" fetches strictly inside the screen bounds
    const screenCenter = LatLng(28.6255, 77.4300);
    provider.onMapCameraChanged(
      screenCenter,
      15.5,
      bounds: (
        swLat: 28.6200,
        swLng: 77.4250,
        neLat: 28.6300,
        neLng: 77.4350,
      ),
    );
    await provider.searchCurrentArea();

    final areaTitles = provider.visiblePois.map((p) => p.title).toList();
    expect(areaTitles, contains('IGL CNG Station Girdharpur'));
    expect(areaTitles, contains('Bharat Petroleum Pump'));
    expect(areaTitles, contains('Tata Power EV Hub'));
    // 12km outside screen bounds must NOT appear in strict "Search this area"
    expect(areaTitles, isNot(contains('12km Highway Petrol & CNG')));

    provider.dispose();
  });

  test('Hospital chip fetches Hospitals & Clinics within 0-15km and Search This Area includes Nursing Homes in screen bounds', () async {
    final provider = NavigationProvider();
    const anchor = LatLng(28.6240, 77.4280);
    provider.focusOnLocation(anchor, zoom: 14.5);

    expect(
      SpatialPoiPipelineService.getCategorySearchRadius(PoiCategory.hospital),
      15000.0,
    );

    // 1. Selecting Hospitals returns Hospitals, Clinics & Nursing Homes within 0-15 km
    await provider.selectPoiCategory(PoiCategory.hospital);
    final titles = provider.visiblePois.map((p) => p.title).toList();
    expect(titles, contains('Anand Multi-Specialty Hospital'));
    expect(titles, contains('City Care Polyclinic & Clinic'));
    expect(titles, contains('Shanti Nursing Home'));
    expect(titles, contains('12km Regional Medical Center'));

    // 2. "Search this area" filters strictly to visible screen bounds
    const screenCenter = LatLng(28.6255, 77.4300);
    provider.onMapCameraChanged(
      screenCenter,
      15.5,
      bounds: (
        swLat: 28.6200,
        swLng: 77.4250,
        neLat: 28.6300,
        neLng: 77.4350,
      ),
    );
    await provider.searchCurrentArea();

    final areaTitles = provider.visiblePois.map((p) => p.title).toList();
    expect(areaTitles, contains('Anand Multi-Specialty Hospital'));
    expect(areaTitles, contains('City Care Polyclinic & Clinic'));
    expect(areaTitles, contains('Shanti Nursing Home'));
    expect(areaTitles, isNot(contains('12km Regional Medical Center')));

    provider.dispose();
  });

  test('PlaceEnrichmentService fetches live OSM 0.6 contacts, full address & Wikidata/Satellite images', () async {
    const rawPoi = PoiMarker(
      id: 'CAT_OSM_7035164731',
      title: 'Shree Tilak Hospital and Trauma Hospital',
      address: 'DME Service Road, Ghaziabad',
      location: LatLng(28.64292, 77.41641),
      category: PoiCategory.hospital,
      icon: Icons.local_hospital_rounded,
      color: Color(0xFFFF2D55),
      osmType: 'node',
      osmId: '7035164731',
    );

    final enriched = await PlaceEnrichmentService.enrichPoi(rawPoi);
    expect(enriched.phone, '+91-120-2841000');
    expect(enriched.website, 'https://shreetilakhospital.example');
    expect(enriched.email, 'care@shreetilakhospital.example');
    expect(enriched.operatorName, 'Tilak Healthcare');
    expect(enriched.address, contains('183, Sarvodaya Nagar'));
    expect(enriched.imageUrls, isNotEmpty);
    expect(enriched.imageUrls.first, contains('Tilak_Hospital_Exterior.jpg'));

    final satUrl = PlaceEnrichmentService.buildSatelliteTileUrl(rawPoi.location, zoom: 18);
    expect(satUrl, startsWith('https://mt1.google.com/vt/lyrs=y'));
    expect(satUrl, contains('z=18'));
  });
}
