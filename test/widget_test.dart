import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:hyper_maps/models/building_3d.dart';
import 'package:hyper_maps/models/traffic_road_flow.dart';
import 'package:hyper_maps/ui/widgets/map_canvas.dart';
import 'package:hyper_maps/ui/widgets/search_and_route_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_maps/main.dart';
import 'package:hyper_maps/ui/screens/main_navigation_screen.dart';
import 'package:hyper_maps/ui/widgets/all_signals_drawer.dart';
import 'package:hyper_maps/ui/widgets/drive_simulation_bar.dart';
import 'package:hyper_maps/ui/widgets/signal_countdown_card.dart';
import 'package:provider/provider.dart';
import 'package:hyper_maps/models/navigation_route.dart' hide RideHailingOption;
import 'package:hyper_maps/models/poi_marker.dart';
import 'package:hyper_maps/models/road_incident.dart';
import 'package:hyper_maps/models/speed_camera.dart';
import 'package:hyper_maps/models/speed_limit_zone.dart';
import 'package:hyper_maps/models/toll_plaza.dart';
import 'package:hyper_maps/models/traffic_signal.dart';
import 'package:hyper_maps/models/transit_and_ride.dart';
import 'package:hyper_maps/providers/navigation_provider.dart';
import 'package:hyper_maps/services/ai_copilot_service.dart';
import 'package:hyper_maps/services/audio_guidance_service.dart';
import 'package:hyper_maps/services/osm_overpass_service.dart';
import 'package:hyper_maps/services/permissions_service.dart';
import 'package:hyper_maps/services/routing_and_places_service.dart';
import 'package:hyper_maps/services/traffic_signal_service.dart';
import 'package:hyper_maps/services/transit_and_ride_service.dart';
import 'package:latlong2/latlong.dart';

// Valid 1x1 transparent PNG bytes for flutter_map tile requests in tests
final List<int> _transparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _TestHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

class _FakeHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _FakeHttpClientRequest(url);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _FakeHttpClientRequest(url);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClientRequest implements HttpClientRequest {
  final Uri url;
  _FakeHttpClientRequest(this.url);

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  int contentLength = -1;

  @override
  bool persistentConnection = true;

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await stream.drain<void>();
  }

  @override
  Future<HttpClientResponse> close() async => _FakeHttpClientResponse(url);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void forEach(void Function(String name, List<String> values) action) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClientResponse extends Stream<List<int>> implements HttpClientResponse {
  final Uri url;
  late final int _statusCode;
  late final List<int> _bodyBytes;

  _FakeHttpClientResponse(this.url) {
    final isTile = url.path.endsWith('.png') ||
        url.host == 'tile.openstreetmap.org' ||
        url.host.endsWith('.google.com') ||
        url.host.contains('autonavi.com') ||
        url.host.contains('bdimg.com') ||
        url.host.contains('arcgisonline.com') ||
        url.host.contains('openstreetmap.fr') ||
        url.host.contains('basemaps.cartocdn.com');

    if (isTile) {
      _statusCode = 200;
      _bodyBytes = _transparentPng;
      return;
    }

    if (url.path.contains('/api/interpreter')) {
      final ql = url.queryParameters['data'] ?? '';
      if (ql.contains('traffic_signals')) {
        if (ql.contains('29.') && ql.contains('77.')) {
          _statusCode = 200;
          _bodyBytes = utf8.encode(
            jsonEncode({
              'elements': [
                {
                  'type': 'node',
                  'id': 88099,
                  'lat': 29.1200,
                  'lon': 77.8200,
                  'tags': {'highway': 'traffic_signals'},
                },
                {
                  'type': 'way',
                  'id': 77099,
                  'nodes': [88099, 88100],
                  'tags': {'highway': 'trunk', 'name': 'GT Road Hapur Tiraha'},
                  'geometry': [
                    {'lat': 29.1195, 'lon': 77.8195},
                    {'lat': 29.1200, 'lon': 77.8200},
                    {'lat': 29.1205, 'lon': 77.8205},
                  ],
                },
              ],
            }),
          );
          return;
        }
        if (ql.contains('77.439')) {
          _statusCode = 200;
          _bodyBytes = utf8.encode(
            jsonEncode({
              'elements': [
                // Bogus residential colony signal inside Gali No. 1 (must be rejected)
                {
                  'type': 'node',
                  'id': 88001,
                  'lat': 28.6320,
                  'lon': 77.4840,
                  'tags': {'highway': 'traffic_signals'},
                },
                {
                  'type': 'way',
                  'id': 77001,
                  'nodes': [88001, 88002],
                  'tags': {'highway': 'residential', 'name': 'Gali No. 1'},
                  'geometry': [
                    {'lat': 28.6320, 'lon': 77.4840},
                    {'lat': 28.6325, 'lon': 77.4843},
                  ],
                },
                // Valid primary arterial signal (must be kept)
                {
                  'type': 'node',
                  'id': 88010,
                  'lat': 28.6380,
                  'lon': 77.4900,
                  'tags': {'highway': 'traffic_signals'},
                },
                {
                  'type': 'way',
                  'id': 77010,
                  'nodes': [88010, 88011],
                  'tags': {'highway': 'primary', 'name': 'NH-9 Service Rd'},
                  'geometry': [
                    {'lat': 28.6375, 'lon': 77.4895},
                    {'lat': 28.6380, 'lon': 77.4900},
                    {'lat': 28.6386, 'lon': 77.4905},
                  ],
                },
              ],
            }),
          );
          return;
        }
      }
      if (ql.contains('way["building"]') && ql.contains('29.')) {
        _statusCode = 200;
        final isSecondPatch = ql.contains('29.25') || ql.contains('77.95');
        _bodyBytes = utf8.encode(
          jsonEncode({
            'elements': [
              {
                'type': 'way',
                'id': isSecondPatch ? 66002 : 66001,
                'tags': {
                  'building': isSecondPatch ? 'commercial' : 'apartments',
                  'building:levels': isSecondPatch ? '12' : '5',
                  'name': isSecondPatch ? 'Cyber Tower East' : 'Lotus Residency',
                },
                'geometry': isSecondPatch
                    ? [
                        {'lat': 29.2400, 'lon': 77.9400},
                        {'lat': 29.2400, 'lon': 77.9405},
                        {'lat': 29.2405, 'lon': 77.9405},
                        {'lat': 29.2405, 'lon': 77.9400},
                        {'lat': 29.2400, 'lon': 77.9400},
                      ]
                    : [
                        {'lat': 29.2000, 'lon': 77.9000},
                        {'lat': 29.2000, 'lon': 77.9004},
                        {'lat': 29.2004, 'lon': 77.9004},
                        {'lat': 29.2004, 'lon': 77.9000},
                        {'lat': 29.2000, 'lon': 77.9000},
                      ],
              },
            ],
          }),
        );
        return;
      }
      if (ql.contains('railway') && ql.contains('29.')) {
        _statusCode = 200;
        _bodyBytes = utf8.encode(
          jsonEncode({
            'elements': [
              {
                'type': 'way',
                'id': 55001,
                'tags': {
                  'railway': 'subway',
                  'name': 'Blue Metro Corridor',
                  'ref': 'M1',
                  'colour': 'blue',
                },
                'geometry': [
                  {'lat': 29.198, 'lon': 77.898},
                  {'lat': 29.205, 'lon': 77.905},
                ],
              },
              {
                'type': 'node',
                'id': 55002,
                'lat': 29.202,
                'lon': 77.902,
                'tags': {
                  'railway': 'station',
                  'station': 'subway',
                  'name': 'Central Metro Hub',
                },
              },
            ],
          }),
        );
        return;
      }
      if (ql.contains('charging_station')) {
        _statusCode = 200;
        _bodyBytes = utf8.encode(
          jsonEncode({
            'elements': [
              {
                'type': 'node',
                'id': 91001,
                'lat': 28.6152,
                'lon': 77.2275,
                'tags': {
                  'amenity': 'charging_station',
                  'name': 'Tata Power EV Fast Charger',
                  'addr:street': 'Janpath Road',
                  'addr:city': 'New Delhi',
                  'opening_hours': '24/7',
                },
              },
              {
                'type': 'node',
                'id': 91002,
                'lat': 28.6210,
                'lon': 77.2195,
                'tags': {
                  'amenity': 'charging_station',
                  'name': 'Statiq Supercharger Hub',
                  'addr:street': 'Barakhamba Road',
                  'addr:city': 'New Delhi',
                },
              },
            ],
          }),
        );
        return;
      }
      if (ql.contains('hospital')) {
        _statusCode = 200;
        _bodyBytes = utf8.encode(
          jsonEncode({
            'elements': [
              {
                'type': 'way',
                'id': 91101,
                'center': {'lat': 28.5672, 'lon': 77.2100},
                'geometry': [
                  {'lat': 28.5665, 'lon': 77.2092},
                  {'lat': 28.5665, 'lon': 77.2108},
                  {'lat': 28.5679, 'lon': 77.2108},
                  {'lat': 28.5679, 'lon': 77.2092},
                ],
                'tags': {
                  'amenity': 'hospital',
                  'name': 'AIIMS Multi-Specialty Hospital',
                  'phone': '+91-11-2658-8500',
                  'opening_hours': '24/7',
                  'emergency': 'yes',
                },
              },
              {
                'type': 'node',
                'id': 91102,
                'lat': 28.6150,
                'lon': 77.2280,
                'tags': {
                  'amenity': 'hospital',
                  'name': 'Hospital Road',
                },
              },
            ],
          }),
        );
        return;
      }
      if (ql.contains('tourism') || ql.contains('museum')) {
        _statusCode = 200;
        _bodyBytes = utf8.encode(
          jsonEncode({
            'elements': [
              {
                'type': 'node',
                'id': 91201,
                'lat': 28.6129,
                'lon': 77.2295,
                'tags': {
                  'tourism': 'monument',
                  'name': 'India Gate Heritage Monument',
                  'opening_hours': '24/7',
                },
              },
            ],
          }),
        );
        return;
      }
      if (ql.contains('railway') || ql.contains('bus_station')) {
        _statusCode = 200;
        _bodyBytes = utf8.encode(
          jsonEncode({
            'elements': [
              {
                'type': 'node',
                'id': 91301,
                'lat': 28.6328,
                'lon': 77.2197,
                'tags': {
                  'railway': 'station',
                  'station': 'subway',
                  'name': 'Rajiv Chowk Metro Station',
                },
              },
            ],
          }),
        );
        return;
      }
      if (ql.contains('["amenity"="fuel"]')) {
        _statusCode = 200;
        _bodyBytes = utf8.encode(
          jsonEncode({
            'elements': [
              {
                'type': 'node',
                'id': 91401,
                'lat': 28.6145,
                'lon': 77.2288,
                'tags': {
                  'amenity': 'fuel',
                  'name': 'IndianOil Connaught Fuel',
                  'opening_hours': '24/7',
                },
              },
            ],
          }),
        );
        return;
      }
      if (ql.contains('office') || ql.contains('addr:street')) {
        _statusCode = 200;
        _bodyBytes = utf8.encode(
          jsonEncode({
            'elements': [
              {
                'type': 'node',
                'id': 92001,
                'lat': 28.6285,
                'lon': 77.3672,
                'tags': {
                  'office': 'company',
                  'name': 'TCS Noida Campus',
                  'addr:street': 'Sector 62',
                  'addr:city': 'Noida',
                },
              },
              {
                'type': 'node',
                'id': 92002,
                'lat': 28.6305,
                'lon': 77.2201,
                'tags': {
                  'amenity': 'cafe',
                  'name': 'Blue Tokai Coffee Roasters',
                  'addr:street': 'Connaught Circus',
                  'addr:city': 'New Delhi',
                },
              },
              {
                'type': 'node',
                'id': 92003,
                'lat': 28.6240,
                'lon': 77.4280,
                'tags': {
                  'addr:housenumber': 'Plot 14',
                  'addr:street': 'Gali No 3, Girdharpur',
                  'addr:city': 'Ghaziabad',
                },
              },
            ],
          }),
        );
        return;
      }
    }

    if (url.host.contains('photon.komoot.io')) {
      final q = (url.queryParameters['q'] ?? '').toLowerCase();
      final features = <Map<String, dynamic>>[];
      if (q.contains('cafe') || q.contains('coffee') || q.contains('blue tokai')) {
        features.add({
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [77.2201, 28.6305],
          },
          'properties': {
            'osm_id': 7701,
            'osm_key': 'amenity',
            'osm_value': 'cafe',
            'name': 'Blue Tokai Coffee Cafe',
            'street': 'Outer Circle',
            'city': 'New Delhi',
            'state': 'Delhi',
          },
        });
      }
      if (q.contains('tcs') || q.contains('company') || q.contains('office')) {
        features.add({
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [77.3672, 28.6285],
          },
          'properties': {
            'osm_id': 7702,
            'osm_key': 'office',
            'osm_value': 'it',
            'name': 'TCS Digital Zone',
            'district': 'Sector 62',
            'city': 'Noida',
            'state': 'Uttar Pradesh',
          },
        });
      }
      if (q.contains('gali') || q.contains('girdharpur') || q.contains('sector')) {
        features.add({
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [77.4280, 28.6240],
          },
          'properties': {
            'osm_id': 7703,
            'osm_key': 'place',
            'osm_value': 'house',
            'housenumber': '14',
            'street': 'Gali No 3',
            'district': 'Girdharpur',
            'city': 'Ghaziabad',
          },
        });
      }
      if (features.isNotEmpty) {
        _statusCode = 200;
        _bodyBytes = utf8.encode(jsonEncode({'type': 'FeatureCollection', 'features': features}));
        return;
      }
    }

    _statusCode = 503;
    _bodyBytes = const <int>[];
  }

  @override
  int get statusCode => _statusCode;

  @override
  int get contentLength => _bodyBytes.length;

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  bool get isRedirect => false;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => _statusCode == 200 ? 'OK' : 'Service Unavailable';

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final stream = _bodyBytes.isNotEmpty
        ? Stream<List<int>>.value(_bodyBytes)
        : const Stream<List<int>>.empty();
    return stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUpAll(() {
    HttpOverrides.global = _TestHttpOverrides();
  });

  testWidgets('HyperMapsApp launches in Explore Mode cleanly across desktop, tablet & mobile',
      (WidgetTester tester) async {
    for (final size in [
      const Size(1366, 860),
      const Size(920, 720),
      const Size(412, 820),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(const HyperMapsApp());
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('HyperMaps'), findsOneWidget);
      expect(find.text('Explore Map'), findsOneWidget);
      // Drive-only HUD must NOT be active on startup
      expect(find.text('HUD Mode'), findsNothing);
    }

    // Verify search suggestions dropdown + Directions + Map Layers (3D Buildings) on compact mobile
    await tester.binding.setSurfaceSize(const Size(412, 820));
    await tester.pumpWidget(const HyperMapsApp());
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.byType(TextField).first);
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Connaught Place, New Delhi'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.directions_rounded).first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byIcon(Icons.swap_vert_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.layers_rounded).first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('3D Buildings'), findsOneWidget);

    await tester.binding.setSurfaceSize(null);
  });

  test('GeoJSON, Encoded Polyline decoding & GeoJSON export work accurately', () {
    final coords = RoutingAndPlacesService.parseGeoJsonCoordinates([
      [77.2295, 28.6129],
      [77.2167, 28.6315],
    ]);
    expect(coords.length, 2);
    expect(coords.first.latitude, closeTo(28.6129, 0.0001));
    expect(coords.first.longitude, closeTo(77.2295, 0.0001));

    // Google's canonical encoded polyline sample
    final poly = RoutingAndPlacesService.decodeEncodedPolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
    expect(poly.length, 3);
    expect(poly[0].latitude, closeTo(38.5, 0.01));
    expect(poly[0].longitude, closeTo(-120.2, 0.01));

    final route = NavigationRoute(
      id: 'R1',
      city: 'Delhi',
      name: 'India Gate -> CP',
      originName: 'India Gate',
      destinationName: 'CP',
      routeBadge: 'Shortest',
      tagline: 'Test',
      totalDistanceKm: 2.5,
      totalDurationMins: 7,
      segments: [
        RouteSegment(
          points: coords,
          congestion: CongestionLevel.freeFlow,
          lengthKm: 2.5,
        ),
      ],
      trafficSignals: const [],
      speedCameras: const [],
      steps: const [],
    );

    final geoJsonStr = RoutingAndPlacesService.exportRouteToGeoJson(route);
    final decoded = jsonDecode(geoJsonStr) as Map<String, dynamic>;
    expect(decoded['type'], 'FeatureCollection');
    expect((decoded['features'] as List).isNotEmpty, isTrue);
  });

  test('AiCopilotService parses natural-language routing, POI & layer intents', () {
    final routeCmd = AiCopilotService.parseUserPrompt('shortest route without tolls to IGI Airport');
    expect(routeCmd.intent, AiIntentType.planRoute);
    expect(routeCmd.preferShortest, isTrue);
    expect(routeCmd.avoidTolls, isTrue);
    expect(routeCmd.targetQuery, 'IGI Airport');

    final evCmd = AiCopilotService.parseUserPrompt('find ev charging nearby');
    expect(evCmd.intent, AiIntentType.nearbyCategory);

    final satCmd = AiCopilotService.parseUserPrompt('switch to satellite');
    expect(satCmd.intent, AiIntentType.switchSatellite);
  });

  test('TrafficSignalService computes Green Wave advisory and wait cycles accurately', () {
    final service = TrafficSignalService();
    final signal = TrafficSignalNode(
      id: 'T1',
      junctionName: 'Test Junction',
      location: const LatLng(28.6155, 77.2190),
      currentState: SignalLightState.green,
      remainingSeconds: 20,
      totalCycleSeconds: 60,
      laneSignals: const [],
    );

    final passable = service.calculateGreenWaveAdvisory(signal, 200, 45);
    expect(passable.recommendedSpeedKmH, inInclusiveRange(25, 65));
    expect(passable.waitCycles, 0);

    final nextCycle = service.calculateGreenWaveAdvisory(signal, 350, 45);
    expect(nextCycle.waitCycles, 1);
    service.dispose();
  });

  test('NavigationProvider starts in Explore Mode, routes cleanly & supports AI Co-Pilot', () async {
    final provider = NavigationProvider();
    expect(provider.hasActiveRoute, isFalse);
    expect(provider.isInDriveMode, isFalse);
    expect(provider.mapMode, MapDisplayMode.browsing2D);

    // Search + Pin place in Explore Mode
    provider.selectSearchedPlace(RoutingAndPlacesService.builtInGlobalPlaces[1]);
    expect(provider.searchedPlacePin?.title, contains('Connaught Place'));
    expect(provider.selectedPoi, isNotNull);

    // AI Co-Pilot Satellite command
    await provider.askAiCopilot('switch to satellite');
    expect(provider.mapTileStyle, MapTileStyle.satelliteHybrid);

    // Plan route + start/clear drive
    await provider.planCustomRoute();
    expect(provider.hasActiveRoute, isTrue);
    expect(provider.aiInsight, isNotNull);

    provider.reportIncident(IncidentType.roadwork);
    expect(provider.activeRoute?.incidents.length, 1);
    final addedIncident = provider.activeRoute!.incidents.last;
    provider.confirmIncident(addedIncident.id);
    expect(provider.activeRoute!.incidents.last.confirmations, 2);

    provider.toggleSavePoi('TEST_POI_1');
    expect(provider.isPoiSaved('TEST_POI_1'), isTrue);

    final summary = provider.buildShareEtaSummary();
    expect(summary, contains('HyperMaps Live Trip'));
    expect(summary, contains('ETA:'));

    provider.clearRouteToExplore();
    expect(provider.hasActiveRoute, isFalse);
    expect(provider.mapMode, MapDisplayMode.browsing2D);

    provider.dispose();
  });

  test('PermissionsService tracks required permissions & supports granting/testing cleanly',
      () async {
    final perms = PermissionsService();
    expect(perms.isTestEnvironment, isTrue);
    expect(perms.allPermissionsGranted, isFalse);

    await perms.requestPermission(AppPermissionType.notifications);
    await perms.requestPermission(AppPermissionType.microphone);
    await perms.requestPermission(AppPermissionType.storageExport);
    perms.setPermissionStatusForTesting(
      AppPermissionType.location,
      AppPermissionStatus.granted,
    );

    expect(perms.hasLocationPermission, isTrue);
    expect(perms.allPermissionsGranted, isTrue);
  });

  testWidgets('Full-Screen Non-Tilted 3D Drive Mode shows Traffic, Lanes, Signal, Safety & Toll on Mobile & Desktop',
      (WidgetTester tester) async {
    for (final size in [
      const Size(390, 820),
      const Size(1366, 860),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(HyperMapsApp(key: ValueKey(size)));
      await tester.pump(const Duration(milliseconds: 200));

      // Trigger Directions & Find Routes via UI
      await tester.tap(find.byIcon(Icons.directions_rounded).first);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('Find Shortest & Fastest Roads'));
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Start Drive'), findsOneWidget);

      // Start Live Drive Mode (Full-screen non-tilted 3D map)
      await tester.ensureVisible(find.text('Start Drive'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Start Drive'));
      await tester.pump(const Duration(milliseconds: 300));

      // Traffic status, DriveSafetyPanel, toll info & LIVE GPS pill all visible with zero overflow
      expect(find.textContaining('Traffic:'), findsOneWidget);
      expect(find.text('LIVE GPS'), findsAtLeastNWidgets(1));
      expect(find.textContaining('Tolls Ahead'), findsOneWidget);
      expect(find.text('DRIVE SAFETY RADAR'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('PermissionsDialog opens from SearchAndRoutePanel shield & requests permissions',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 820));
    await tester.pumpWidget(const HyperMapsApp());
    await tester.pump(const Duration(milliseconds: 250));

    // Shield icon opens the Required App Permissions modal
    await tester.tap(find.byIcon(Icons.gpp_maybe_rounded).first);
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('App Permissions Required'), findsOneWidget);
    expect(find.text('Precise Location (GPS)'), findsOneWidget);
    expect(find.text('Signal & Speed Alerts'), findsOneWidget);
    expect(find.text('Microphone (AI Voice)'), findsOneWidget);
    expect(find.text('GeoJSON & Offline Cache'), findsOneWidget);

    // Grant non-location desktop permissions & dismiss cleanly
    await tester.tap(find.text('Allow All Permissions'));
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('App Permissions Required'), findsNothing);

    await tester.binding.setSurfaceSize(null);
  });

  test('TollPlaza and traffic-aware LaneGuidance update dynamically with congestion & incidents',
      () async {
    final provider = NavigationProvider();
    await provider.planCustomRoute();
    expect(provider.hasActiveRoute, isTrue);
    expect(provider.activeLaneGuidance, isNotNull);

    // Reporting an accident ahead updates traffic status & lane guidance dynamically
    provider.reportIncident(IncidentType.accident);
    provider.skipToNextSignal();
    expect(provider.aheadTrafficLevel.index >= CongestionLevel.moderate.index, isTrue);

    final toll = TollPlaza(
      id: 'TP_TEST',
      name: 'DND Flyway Toll Plaza',
      location: provider.vehiclePosition,
      routeProgress: 0.5,
      fastagSupported: true,
    );
    final routeWithToll = provider.activeRoute!.copyWith(tollPlazas: [toll]);
    provider.selectRoute(routeWithToll);
    expect(provider.nextTollPlaza?.plaza.name, 'DND Flyway Toll Plaza');

    provider.dispose();
  });

  test('Start Drive anchors mover to real-time GPS without auto-moving & calculates user speed',
      () async {
    final provider = NavigationProvider();
    await provider.planCustomRoute();
    expect(provider.hasActiveRoute, isTrue);

    final startPoint = provider.routePoints.first;
    final t0 = DateTime(2026, 12, 15, 10, 0, 0);
    provider.applyLiveGpsPosition(
      latitude: startPoint.latitude,
      longitude: startPoint.longitude,
      speedMetersPerSecond: 0.0,
      timestamp: t0,
    );

    final initialPos = provider.vehiclePosition;
    await provider.enterLiveDriveMode();

    // Clicking Start Drive must NOT auto-move or start simulation
    expect(provider.isSimulating, isFalse);
    expect(provider.isLiveGpsTracking, isTrue);
    expect(provider.vehiclePosition, initialPos);

    // Wait briefly and verify mover stays put without new GPS fixes
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(provider.vehiclePosition, initialPos);

    // Real-time GPS fix moves mover and updates user's speed (12.5 m/s == 45 km/h)
    final midPoint = provider.routePoints[provider.routePoints.length ~/ 2];
    provider.applyLiveGpsPosition(
      latitude: midPoint.latitude,
      longitude: midPoint.longitude,
      speedMetersPerSecond: 12.5,
      headingDegrees: 90.0,
      timestamp: t0.add(const Duration(seconds: 5)),
    );

    expect(provider.vehiclePosition.latitude, closeTo(midPoint.latitude, 0.00001));
    expect(provider.vehiclePosition.longitude, closeTo(midPoint.longitude, 0.00001));
    expect(provider.vehicleSpeedKmH, 45);
    expect(provider.routeProgress, greaterThan(0.2));

    // When sensor speed is unavailable, displacement speed is computed accurately
    final furtherPoint = provider.routePoints[(provider.routePoints.length * 0.7).round()];
    provider.applyLiveGpsPosition(
      latitude: furtherPoint.latitude,
      longitude: furtherPoint.longitude,
      speedMetersPerSecond: 0.0,
      timestamp: t0.add(const Duration(seconds: 12)),
    );
    expect(provider.vehicleSpeedKmH, greaterThan(0));

    provider.dispose();
  });

  test('AudioGuidanceService formats professional TTS speech prompts naturally', () {
    expect(
      AudioGuidanceService.formatForSpeech('In 300 m · Turn right | Limit 60 km/h | ETA 12 min'),
      'In 300 meters , Turn right , Limit 60 kilometers per hour , estimated arrival 12 min',
    );
    expect(
      AudioGuidanceService.formatForSpeech('1.5 km ahead · 3 s'),
      '1.5 kilometers ahead , 3 seconds',
    );
  });

  test('OsmOverpassService parses maxspeed tags accurately across units & regions', () {
    expect(OsmOverpassService.parseOsmMaxSpeedKmH('60'), 60);
    expect(OsmOverpassService.parseOsmMaxSpeedKmH('80 km/h'), 80);
    expect(OsmOverpassService.parseOsmMaxSpeedKmH('30 mph'), 48);
    expect(OsmOverpassService.parseOsmMaxSpeedKmH('IN:urban'), 50);
    expect(OsmOverpassService.parseOsmMaxSpeedKmH('IN:motorway'), 100);
    expect(OsmOverpassService.parseOsmMaxSpeedKmH('signals'), isNull);
    expect(OsmOverpassService.parseOsmMaxSpeedKmH(null), isNull);
  });

  test('Road polyline snapping anchors signals & diversions on roads and rejects random off-road points',
      () {
    const roadA = [
      LatLng(28.6120, 77.2280),
      LatLng(28.6120, 77.2320),
    ];

    // 5 meters north of road -> snaps strictly onto roadA latitude (28.6120)
    final nearSnap = OsmOverpassService.snapPointToRoadPolylines(
      const [roadA],
      const LatLng(28.612045, 77.2300),
      maxDistanceMeters: 18.0,
    );
    expect(nearSnap, isNotNull);
    expect(nearSnap!.snappedPoint.latitude, closeTo(28.6120, 0.00001));
    expect(nearSnap.snappedPoint.longitude, closeTo(77.2300, 0.00001));

    // 110 meters off-road inside a building block -> strictly rejected
    final offRoadSnap = OsmOverpassService.snapPointToRoadPolylines(
      const [roadA],
      const LatLng(28.6130, 77.2300),
      maxDistanceMeters: 18.0,
    );
    expect(offRoadSnap, isNull);

    // GeoJSON serialization of snapped signal & corridor diversion
    const sig = TrafficSignalNode(
      id: 'SIG_SNAP',
      junctionName: 'Janpath Rd Crossing',
      location: LatLng(28.6120, 77.2300),
      currentState: SignalLightState.green,
      remainingSeconds: 18,
      totalCycleSeconds: 60,
      laneSignals: [],
    );
    expect(sig.toGeoJsonFeature()['geometry']['type'], 'Point');

    final div = RoadIncident(
      id: 'DIV_POLY',
      type: IncidentType.diversion,
      location: const LatLng(28.6120, 77.2300),
      description: 'Construction detour',
      reportedAt: DateTime(2026, 12, 16),
      affectedPolyline: roadA,
    );
    final divGeo = div.toGeoJsonFeature();
    expect(divGeo['geometry']['type'], 'LineString');
    expect((divGeo['geometry']['coordinates'] as List).length, 2);
  });

  test('Search resolves coordinates, companies, cafes, addresses & category POIs cleanly',
      () async {
    final coordHits = await RoutingAndPlacesService.searchPlaces('28.6139, 77.2090');
    expect(coordHits, isNotEmpty);
    expect(coordHits.first.location.latitude, closeTo(28.6139, 0.0001));
    expect(coordHits.first.location.longitude, closeTo(77.2090, 0.0001));

    // Multi-token landmark
    final placeHits = await RoutingAndPlacesService.searchPlaces(
      'Connaught Place Delhi',
      proximityCenter: const LatLng(28.6129, 77.2295),
    );
    expect(placeHits, isNotEmpty);
    expect(placeHits.first.title, contains('Connaught Place'));
    expect(placeHits.first.distanceKm, isNotNull);

    // Company search (TCS)
    final companyHits = await RoutingAndPlacesService.searchPlaces(
      'TCS Sector 62',
      proximityCenter: const LatLng(28.6285, 77.3672),
    );
    expect(companyHits, isNotEmpty);
    expect(companyHits.any((p) => p.title.contains('TCS')), isTrue);

    // Cafe / Spot search
    final cafeHits = await RoutingAndPlacesService.searchPlaces(
      'Blue Tokai Cafe',
      proximityCenter: const LatLng(28.6305, 77.2201),
    );
    expect(cafeHits, isNotEmpty);
    expect(cafeHits.any((p) => p.title.contains('Blue Tokai')), isTrue);

    // Street address search
    final addrHits = await RoutingAndPlacesService.searchPlaces(
      'Gali No 3 Girdharpur',
      proximityCenter: const LatLng(28.6240, 77.4280),
    );
    expect(addrHits, isNotEmpty);
    expect(
      addrHits.any((p) => '${p.title} ${p.subtitle} ${p.fullAddress}'.contains('Gali No 3')),
      isTrue,
    );

    final provider = NavigationProvider();
    final instant = await provider.submitInstantSearch('Connaught Place');
    expect(instant?.title, contains('Connaught Place'));

    await provider.selectPoiCategory(PoiCategory.chargingStation);
    expect(provider.selectedPoiCategory, PoiCategory.chargingStation);
    expect(provider.visiblePois.length, greaterThanOrEqualTo(2));
    expect(provider.visiblePois.first.title, contains('Tata Power'));
    expect(provider.activeGeoJsonFeatureCollection['type'], 'FeatureCollection');

    provider.dispose();
  });

  testWidgets('Clicking Category Chip shows interactive nearby results list & opens PlaceDetailsCard',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1366, 860));
    await tester.pumpWidget(const HyperMapsApp());
    await tester.pump(const Duration(milliseconds: 250));

    // Click EV Charging chip
    await tester.tap(find.text('EV Charging'));
    await tester.pump(const Duration(milliseconds: 500));

    // Interactive category results card should appear with nearby EV chargers
    expect(find.textContaining('EV Charging (2)'), findsOneWidget);
    final evInPanel = find.descendant(
      of: find.byType(SearchAndRoutePanel),
      matching: find.text('Tata Power EV Fast Charger'),
    );
    expect(evInPanel, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MapCanvas),
        matching: find.text('Tata Power EV Fast Charger'),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.directions_rounded), findsAtLeastNWidgets(2));

    // Tap first result card row inside the category list -> opens PlaceDetailsCard
    await tester.tap(evInPanel);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Navigate Here'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(null);
  });

  test('Speed cameras, speed limits, diversion alerts & detour rerouting work along routes',
      () async {
    final provider = NavigationProvider();
    await provider.planCustomRoute();
    expect(provider.hasActiveRoute, isTrue);

    final startPos = provider.routePoints.first;
    final cam = SpeedCamera(
      id: 'CAM_TEST_1',
      type: CameraType.speedTrap,
      speedLimitKmH: 50,
      location: startPos,
      title: 'Ring Road Speed Trap',
      subtext: 'Fixed Radar',
      routeProgress: 0.05,
      roadName: 'Ring Road',
    );
    final zone1 = SpeedLimitZone(
      id: 'SL_1',
      roadName: 'Ring Road',
      speedLimitKmH: 50,
      location: startPos,
      routeProgress: 0.0,
      source: 'OSM maxspeed',
      updatedAt: DateTime.now(),
    );
    final zone2 = SpeedLimitZone(
      id: 'SL_2',
      roadName: 'School Zone Ave',
      speedLimitKmH: 30,
      location: provider.routePoints[(provider.routePoints.length * 0.05).round()],
      routeProgress: 0.05,
      source: 'OSM maxspeed',
      updatedAt: DateTime.now(),
      isSchoolOrHospitalZone: true,
    );
    final div = RoadIncident(
      id: 'DIV_1',
      type: IncidentType.diversion,
      location: startPos,
      description: 'Flyover repair diversion ahead',
      reportedAt: DateTime.now(),
      routeProgress: 0.04,
      roadName: 'Ring Road',
      detourInstruction: 'Take service lane diversion',
      isOfficialOsm: true,
    );

    final enriched = provider.activeRoute!.copyWith(
      speedCameras: [cam],
      speedLimitZones: [zone1, zone2],
      incidents: [div],
    );
    provider.selectRoute(enriched);

    expect(provider.upcomingSpeedCameras.length, 1);
    expect(provider.upcomingDiversions.length, 1);
    expect(provider.activeDiversionAlert?.incident.id, 'DIV_1');
    expect(provider.currentRoadSpeedLimitKmH, 50);

    provider.applyLiveGpsPosition(
      latitude: startPos.latitude,
      longitude: startPos.longitude,
      speedMetersPerSecond: 20.0, // 72 km/h -> over 50 km/h limit
    );
    expect(provider.isOverSpeedLimit, isTrue);

    provider.openHazardsBoard(tabIndex: 2);
    expect(provider.showHazardsBoard, isTrue);
    expect(provider.hazardsTabIndex, 2);

    await provider.rerouteAroundDiversion(div);
    expect(provider.hasActiveRoute, isTrue);

    provider.dispose();
  });

  testWidgets('RouteHazardsDrawer opens from bottom bar and switches Cams/Limits/Diversions tabs',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1366, 860));
    await tester.pumpWidget(const HyperMapsApp());
    await tester.pump(const Duration(milliseconds: 250));

    // Open Radars, Speed Limits & Diversions drawer
    await tester.tap(find.byIcon(Icons.radar_rounded).first);
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Radars, Speed Limits & Diversions'), findsOneWidget);
    expect(find.textContaining('Cams ('), findsOneWidget);
    expect(find.textContaining('Limits ('), findsOneWidget);
    expect(find.textContaining('Diversions ('), findsOneWidget);
    expect(find.text('Auto-Sync ON'), findsOneWidget);

    await tester.tap(find.textContaining('Limits ('));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.textContaining('Diversions ('));
    await tester.pump(const Duration(milliseconds: 150));

    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('Every map tile style supports deep zoom beyond 19 with bounded native tile zoom',
      (WidgetTester tester) async {
    expect(MapCanvas.maxZoomLevel, greaterThanOrEqualTo(28.0));
    expect(MapCanvas.maxNativeZoomForStyle(MapTileStyle.terrainTopo), 17);
    expect(MapCanvas.maxNativeZoomForStyle(MapTileStyle.cyberDark), 19);
    expect(MapCanvas.maxNativeZoomForStyle(MapTileStyle.voyagerStreet), 19);
    expect(MapCanvas.maxNativeZoomForStyle(MapTileStyle.satelliteHybrid), 19);

    await tester.binding.setSurfaceSize(const Size(1280, 820));
    await tester.pumpWidget(const HyperMapsApp());
    await tester.pump(const Duration(milliseconds: 250));

    final mapWidget = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(mapWidget.options.maxZoom, MapCanvas.maxZoomLevel);

    // Switch to Terrain style and verify native zoom cap stays 17 while display zoom goes past 19
    await tester.tap(find.byIcon(Icons.layers_rounded).first);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.text('Terrain'));
    await tester.pump(const Duration(milliseconds: 200));

    final tileLayer = tester.widget<TileLayer>(find.byType(TileLayer));
    expect(tileLayer.maxNativeZoom, 17);
    expect(tileLayer.maxZoom, double.infinity);

    // Tap zoom-in (+) repeatedly from initial 15.2 to exceed zoom 19 without clamping
    for (int i = 0; i < 8; i++) {
      await tester.tap(find.byIcon(Icons.add_rounded).first);
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(mapWidget.mapController?.camera.zoom ?? 0.0, greaterThan(19.0));
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(null);
  });

  test('Permissions dialog prompts only once across app launches', () async {
    Map<String, dynamic>? fakeStore;

    // Launch 1: first open opens the dialog once and persists prompted flag
    final perms1 = PermissionsService(
      loadStore: () async => fakeStore,
      saveStore: (data) async => fakeStore = Map<String, dynamic>.from(data),
    );
    final nav1 = NavigationProvider(permissionsService: perms1);
    await nav1.bootstrapPermissionsForTesting();
    expect(perms1.hasPromptedOnce, isTrue);
    expect(nav1.showPermissionsDialog, isTrue);

    nav1.dismissPermissionsDialog();
    expect(nav1.showPermissionsDialog, isFalse);
    await perms1.requestPermission(AppPermissionType.notifications);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    nav1.dispose();

    // Launch 2: second open must NOT auto-show the permissions dialog again
    final perms2 = PermissionsService(
      loadStore: () async => fakeStore,
      saveStore: (data) async => fakeStore = Map<String, dynamic>.from(data),
    );
    final nav2 = NavigationProvider(permissionsService: perms2);
    await nav2.bootstrapPermissionsForTesting();
    expect(perms2.hasPromptedOnce, isTrue);
    expect(nav2.showPermissionsDialog, isFalse);
    expect(
      perms2.statuses[AppPermissionType.notifications],
      AppPermissionStatus.granted,
    );

    // Manual shield button still opens the dialog on demand
    nav2.openPermissionsDialog();
    expect(nav2.showPermissionsDialog, isTrue);
    nav2.dispose();
  });

  test('Viewport features stay visible when Overpass fails or camera only zooms', () async {
    OsmOverpassService.resetCachesForTesting();
    final provider = NavigationProvider();
    const center = LatLng(28.6129, 77.2295);

    provider.seedViewportFeaturesForTesting(
      buildings3D: const [
        Building3DFootprint(
          id: 'B1',
          polygon: [
            LatLng(28.6129, 77.2295),
            LatLng(28.6130, 77.2295),
            LatLng(28.6130, 77.2296),
          ],
          heightMeters: 24.0,
          name: 'Test Tower',
        ),
      ],
      signalRoads: const [
        [LatLng(28.6128, 77.2290), LatLng(28.6132, 77.2298)],
      ],
      signals: const [
        TrafficSignalNode(
          id: 'SIG_STAY',
          junctionName: 'Rajpath Crossing',
          location: LatLng(28.6129, 77.2295),
          currentState: SignalLightState.green,
          remainingSeconds: 18,
          totalCycleSeconds: 60,
          laneSignals: [],
        ),
      ],
      trafficFlows: [
        TrafficRoadFlow(
          id: 'FLOW_1',
          roadName: 'Kartavya Path',
          points: const [LatLng(28.6128, 77.2290), LatLng(28.6132, 77.2298)],
          congestion: CongestionLevel.moderate,
          currentSpeedKmH: 34,
          freeFlowSpeedKmH: 50,
          updatedAt: DateTime(2026, 12, 16),
        ),
      ],
      cameras: const [
        SpeedCamera(
          id: 'CAM_STAY',
          type: CameraType.speedTrap,
          speedLimitKmH: 50,
          location: LatLng(28.6129, 77.2295),
          title: 'Radar 1',
          subtext: 'Fixed',
          routeProgress: 0.0,
        ),
      ],
      speedLimits: [
        SpeedLimitZone(
          id: 'LIM_STAY',
          roadName: 'Kartavya Path',
          speedLimitKmH: 50,
          location: center,
          routeProgress: 0.0,
          source: 'OSM maxspeed',
          updatedAt: DateTime(2026, 12, 16),
        ),
      ],
      diversions: [
        RoadIncident(
          id: 'DIV_STAY',
          type: IncidentType.diversion,
          location: center,
          description: 'Roadwork diversion',
          reportedAt: DateTime(2026, 12, 16),
          isOfficialOsm: true,
        ),
      ],
    );

    // Overpass 503 failure must NOT wipe already-loaded viewport layers
    await provider.refreshViewportForTesting(center, 16.0, forceRefresh: true);
    expect(provider.buildings3D.length, 1);
    expect(provider.activeSignals.length, 1);
    expect(provider.viewportSignalRoads.length, 1);
    expect(provider.viewportTrafficFlows.length, 1);
    expect(provider.visibleSpeedCameras.length, 1);
    expect(provider.visibleSpeedLimitZones.length, 1);
    expect(provider.visibleIncidents.length, 1);

    // Pure zoom-in at the same center must also preserve all loaded features
    provider.onMapCameraChanged(center, 22.0);
    await Future<void>.delayed(const Duration(milliseconds: 750));
    expect(provider.buildings3D.length, 1);
    expect(provider.activeSignals.length, 1);
    expect(provider.viewportTrafficFlows.length, 1);
    expect(provider.visibleSpeedCameras.length, 1);
    expect(provider.visibleSpeedLimitZones.length, 1);
    expect(provider.visibleIncidents.length, 1);

    provider.dispose();
  });

  test('MapProviderEngine, TransitAndRideService, and real POI category filtering work cleanly',
      () async {
    OsmOverpassService.resetCachesForTesting();
    final provider = NavigationProvider();

    // 1. Hospitals must return real facilities with contact & reviews, NOT road names like "Hospital Road"
    await provider.selectPoiCategory(PoiCategory.hospital);
    expect(provider.visiblePois, isNotEmpty);
    expect(
      provider.visiblePois.any((p) => p.title.toLowerCase() == 'hospital road'),
      isFalse,
    );
    expect(
      provider.visiblePois.every((p) => p.phone.isNotEmpty && p.reviews.isNotEmpty),
      isTrue,
    );

    // 2. Attractions & Metro/Train hubs categories return enriched spots & live departures
    await provider.selectPoiCategory(PoiCategory.attraction);
    expect(provider.visiblePois, isNotEmpty);
    expect(provider.visiblePois.first.reviews, isNotEmpty);

    await provider.selectPoiCategory(PoiCategory.transitHub);
    expect(provider.visiblePois, isNotEmpty);
    expect(provider.visiblePois.first.transitDepartures, isNotEmpty);

    // Test 2-Stage Spatial Search & "Search this area" trigger on camera pan > 20% threshold
    await provider.selectPoiCategory(PoiCategory.gasStation);
    expect(provider.visiblePois, isNotEmpty);
    expect(provider.showSearchThisAreaButton, isFalse);

    provider.onMapCameraChanged(const LatLng(28.6600, 77.2600), 14.0);
    expect(provider.showSearchThisAreaButton, isTrue);

    await provider.searchCurrentArea();
    expect(provider.showSearchThisAreaButton, isFalse);
    expect(provider.visiblePois, isNotEmpty);

    // 3. Unified ride-hailing & Metro/Train transit routes work natively inside HyperMaps
    final rides = TransitAndRideService.buildRideHailingOptions(
      origin: const LatLng(28.6129, 77.2295),
      destination: const LatLng(28.6315, 77.2167),
      provider: MapProviderEngine.googleMaps,
    );
    expect(rides.any((r) => r.providerName.contains('Uber')), isTrue);
    expect(rides.any((r) => r.providerName.contains('DiDi')), isTrue);
    expect(rides.any((r) => r.providerName.contains('Ola')), isTrue);

    final transitOptions = await TransitAndRideService.planTransitRoutes(
      origin: const LatLng(28.6129, 77.2295),
      destination: const LatLng(28.6315, 77.2167),
      originName: 'India Gate',
      destinationName: 'Connaught Place',
      provider: MapProviderEngine.googleMaps,
    );
    expect(transitOptions, isNotEmpty);
    expect(transitOptions.first.legs, isNotEmpty);

    // 4. Searched Metro/Hospital places infer category & attach transit departures / contact info
    provider.selectSearchedPlace(
      const PlaceSuggestion(
        id: 'SEARCH_METRO_1',
        title: 'Rajiv Chowk Metro Station',
        subtitle: 'Connaught Place, New Delhi',
        location: LatLng(28.6328, 77.2197),
        categoryLabel: 'Metro Station',
        phone: '+91-155370',
      ),
    );
    expect(provider.selectedPoi?.category, PoiCategory.transitHub);
    expect(provider.selectedPoi?.transitDepartures, isNotEmpty);

    provider.dispose();
  });

  testWidgets('Unified Traffic/Transit/Attractions quick bar & PlaceDetailsCard tabs work cleanly',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1366, 860));
    await tester.pumpWidget(const HyperMapsApp());
    await tester.pump(const Duration(milliseconds: 250));

    // Toggle Live Traffic & Metro & Trains from top-right quick bar on MapCanvas
    final mapQuickTraffic = find.descendant(
      of: find.byType(MapCanvas),
      matching: find.text('Live Traffic'),
    );
    expect(mapQuickTraffic, findsOneWidget);
    await tester.tap(mapQuickTraffic);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(mapQuickTraffic);
    await tester.pump(const Duration(milliseconds: 120));

    // Select Hospitals chip -> verify real hospital name, phone & reviews in card
    await tester.tap(find.text('Hospitals'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining('Hospitals & Clinics ('), findsOneWidget);
    expect(find.text('Hospital Road'), findsNothing);

    // Highlighted pin label on map & real hospital in panel list
    final aiimsInPanel = find.descendant(
      of: find.byType(SearchAndRoutePanel),
      matching: find.textContaining('AIIMS'),
    );
    expect(aiimsInPanel, findsAtLeastNWidgets(1));

    // Tap first hospital in list -> opens PlaceDetailsCard with Contact Details, User Reviews & Ride & Transit
    await tester.tap(aiimsInPanel.first);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Contact Details'), findsOneWidget);
    expect(find.textContaining('User Reviews'), findsOneWidget);
    expect(find.text('Ride & Transit'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MapCanvas),
        matching: find.textContaining('AIIMS'),
      ),
      findsAtLeastNWidgets(1),
    );

    await tester.tap(find.textContaining('User Reviews'));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.text('Ride & Transit'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Book Ride'), findsAtLeastNWidgets(1));
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(null);
  });

  test('TrafficSignalNode GeoJSON & Polydata round-trip, epoch resync, and Explore realtime ticking work',
      () async {
    const roadCorridor = [
      LatLng(28.6122, 77.2285),
      LatLng(28.6129, 77.2295),
      LatLng(28.6138, 77.2305),
    ];
    const sig1 = TrafficSignalNode(
      id: 'GJ_SIG_1',
      junctionName: 'India Gate Radial × Kartavya Path',
      location: LatLng(28.6129, 77.2295),
      currentState: SignalLightState.green,
      remainingSeconds: 2,
      totalCycleSeconds: 60,
      greenDuration: 28,
      yellowDuration: 3,
      redDuration: 29,
      roadPolyline: roadCorridor,
      intersectionPolylines: [roadCorridor],
      roadClass: 'primary',
      laneSignals: [
        LaneSignalState(laneName: 'Left', state: SignalLightState.red, remainingSeconds: 11),
        LaneSignalState(laneName: 'Straight', state: SignalLightState.green, remainingSeconds: 2),
        LaneSignalState(laneName: 'Right', state: SignalLightState.green, remainingSeconds: 15),
      ],
    );

    final features = sig1.toGeoJsonPolydataFeatures();
    expect(features.length, 3);
    expect(features[0]['geometry']['type'], 'LineString');
    expect(features[1]['geometry']['type'], 'Polygon');
    expect(features[2]['geometry']['type'], 'Point');
    expect(features[2]['properties']['road_polydata'], isNotNull);

    final geoJson = {
      'type': 'FeatureCollection',
      'features': features,
    };
    final parsed = TrafficSignalNode.parseFromGeoJsonFeatureCollection(geoJson);
    expect(parsed.signals.length, 1);
    expect(parsed.roadPolylines.length, 1);
    expect(parsed.junctionPolygons.length, 1);
    expect(parsed.signals.first.roadPolyline.length, 3);
    expect(parsed.signals.first.roadClass, 'primary');
    expect(parsed.signals.first.laneSignals.length, 3);

    // Epoch resync produces deterministic phase changes over time
    final t0 = OsmOverpassService.resyncSignalToEpoch(sig1, 1700000000);
    final t1 = OsmOverpassService.resyncSignalToEpoch(sig1, 1700000005);
    expect(t0.remainingSeconds == t1.remainingSeconds && t0.currentState == t1.currentState, isFalse);

    // NavigationProvider Explore Mode loads GeoJSON & Polydata and ticks live in real time
    final provider = NavigationProvider();
    provider.loadSignalsFromGeoJson(geoJson);
    expect(provider.activeSignals.length, 1);
    expect(provider.viewportSignalRoads.length, 1);
    expect(provider.nextTrafficSignal?.id, 'GJ_SIG_1');
    expect(provider.nextTrafficSignal?.currentState, SignalLightState.green);
    expect(provider.nextTrafficSignal?.remainingSeconds, 2);

    // Wait > 2.2s so the 1s realtime countdown ticks green(2 -> 1) -> yellow(3)
    await Future<void>.delayed(const Duration(milliseconds: 2300));
    expect(provider.nextTrafficSignal?.currentState, SignalLightState.yellow);
    expect(provider.nextTrafficSignal?.remainingSeconds, inInclusiveRange(2, 3));

    provider.dispose();
  });

  testWidgets(
      'MapCanvas renders GeoJSON Polydata signals & realtime countdown timers on Desktop and Mobile',
      (WidgetTester tester) async {
    const roadA = [
      LatLng(28.6122, 77.2286),
      LatLng(28.6129, 77.2295),
      LatLng(28.6137, 77.2304),
    ];
    const roadB = [
      LatLng(28.6145, 77.2310),
      LatLng(28.6152, 77.2318),
    ];
    const sigA = TrafficSignalNode(
      id: 'UI_SIG_1',
      junctionName: 'Janpath × Rajpath Crossing',
      location: LatLng(28.6129, 77.2295),
      currentState: SignalLightState.red,
      remainingSeconds: 18,
      totalCycleSeconds: 60,
      greenDuration: 28,
      yellowDuration: 3,
      redDuration: 29,
      roadPolyline: roadA,
      roadClass: 'primary',
      laneSignals: [
        LaneSignalState(laneName: 'Left', state: SignalLightState.green, remainingSeconds: 12),
        LaneSignalState(laneName: 'Straight', state: SignalLightState.red, remainingSeconds: 18),
        LaneSignalState(laneName: 'Right', state: SignalLightState.green, remainingSeconds: 22),
      ],
    );
    const sigB = TrafficSignalNode(
      id: 'UI_SIG_2',
      junctionName: 'Windsor Place Roundabout',
      location: LatLng(28.6152, 77.2318),
      currentState: SignalLightState.green,
      remainingSeconds: 24,
      totalCycleSeconds: 56,
      greenDuration: 26,
      yellowDuration: 3,
      redDuration: 27,
      roadPolyline: roadB,
      roadClass: 'secondary',
      laneSignals: [
        LaneSignalState(laneName: 'Left', state: SignalLightState.red, remainingSeconds: 10),
        LaneSignalState(laneName: 'Straight', state: SignalLightState.green, remainingSeconds: 24),
        LaneSignalState(laneName: 'Right', state: SignalLightState.green, remainingSeconds: 16),
      ],
    );
    final geoJson = OsmOverpassService.buildSignalsGeoJsonFeatureCollection(
      signals: const [sigA, sigB],
      roadPolylines: const [roadA, roadB],
    );

    for (final size in [const Size(1366, 860), const Size(412, 820)]) {
      await tester.binding.setSurfaceSize(size);
      final provider = NavigationProvider();
      addTearDown(provider.dispose);
      provider.loadSignalsFromGeoJson(geoJson);

      await tester.pumpWidget(
        ChangeNotifierProvider<NavigationProvider>.value(
          value: provider,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: MainNavigationScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // GeoJSON Polydata layers & live signal markers are rendered on MapCanvas
      expect(find.descendant(of: find.byType(MapCanvas), matching: find.byType(PolylineLayer)),
          findsOneWidget);
      expect(find.descendant(of: find.byType(MapCanvas), matching: find.byType(PolygonLayer)),
          findsOneWidget);
      expect(find.descendant(of: find.byType(MapCanvas), matching: find.text('18s')),
          findsAtLeastNWidgets(1));
      expect(find.descendant(of: find.byType(MapCanvas), matching: find.text('24s')),
          findsAtLeastNWidgets(1));

      // Real-time SignalCountdownCard is visible on both Desktop and Mobile
      expect(find.byType(SignalCountdownCard), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.textContaining('Janpath'), findsAtLeastNWidgets(1));
      expect(find.text('Next: GREEN (28s)'), findsOneWidget);
      expect(find.text('ALLOWED DIRECTIONS'), findsOneWidget);
      expect(find.text('GO: Left · Right'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(MapCanvas), matching: find.byIcon(Icons.turn_left_rounded)),
        findsAtLeastNWidgets(1),
      );
      expect(
        find.descendant(of: find.byType(MapCanvas), matching: find.byIcon(Icons.navigation_rounded)),
        findsAtLeastNWidgets(1),
      );

      // Advance fake clock by 1s + AnimatedSwitcher duration and verify SignalCountdownCard + MapCanvas decrement 18s -> 17s
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.descendant(of: find.byType(SignalCountdownCard), matching: find.text('17s')),
          findsAtLeastNWidgets(1));
      expect(find.descendant(of: find.byType(MapCanvas), matching: find.text('17s')),
          findsAtLeastNWidgets(1));

      // Bottom Explore bar shows live countdown + signal count, and tapping opens AllSignalsDrawer
      final barSignalPill = find.descendant(
        of: find.byType(DriveSimulationBar),
        matching: find.textContaining('17s · 2 Signals'),
      );
      expect(barSignalPill, findsOneWidget);
      await tester.tap(barSignalPill);
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(AllSignalsDrawer), findsOneWidget);
      expect(find.text('All Signals (2)'), findsOneWidget);
      expect(find.textContaining('Windsor Place'), findsAtLeastNWidgets(1));
      expect(find.descendant(of: find.byType(AllSignalsDrawer), matching: find.text('17s')),
          findsAtLeastNWidgets(1));
      expect(tester.takeException(), isNull);
    }

    await tester.binding.setSurfaceSize(null);
  });

  test('Both city-wide signals and route signals remain visible together during active routing',
      () async {
    final provider = NavigationProvider();
    addTearDown(provider.dispose);

    // Seed city-wide GeoJSON signals (one far off-route city signal + one near route)
    final cityGeoJson = OsmOverpassService.buildSignalsGeoJsonFeatureCollection(
      signals: const [
        TrafficSignalNode(
          id: 'CITY_FAR_1',
          junctionName: 'ITO Ring Road Crossing',
          location: LatLng(28.6289, 77.2410),
          currentState: SignalLightState.red,
          remainingSeconds: 19,
          totalCycleSeconds: 60,
          roadPolyline: [LatLng(28.6282, 77.2405), LatLng(28.6295, 77.2415)],
          laneSignals: [],
        ),
        TrafficSignalNode(
          id: 'CITY_FAR_2',
          junctionName: 'Mandi House Circle',
          location: LatLng(28.6256, 77.2342),
          currentState: SignalLightState.green,
          remainingSeconds: 14,
          totalCycleSeconds: 56,
          roadPolyline: [LatLng(28.6250, 77.2335), LatLng(28.6262, 77.2348)],
          laneSignals: [],
        ),
      ],
    );
    provider.loadSignalsFromGeoJson(cityGeoJson);
    expect(provider.activeSignals.length, 2);

    // Plan a route and attach a route signal onto it
    await provider.planCustomRoute();
    expect(provider.hasActiveRoute, isTrue);

    final routeSigLoc = provider.routePoints[provider.routePoints.length ~/ 2];
    final routeWithSignals = provider.activeRoute!.copyWith(
      trafficSignals: [
        TrafficSignalNode(
          id: 'ROUTE_SIG_1',
          junctionName: 'Janpath Central Crossing',
          location: routeSigLoc,
          currentState: SignalLightState.green,
          remainingSeconds: 21,
          totalCycleSeconds: 60,
          routeProgress: 0.5,
          roadPolyline: provider.routePoints.take(3).toList(),
          laneSignals: const [],
        ),
      ],
    );
    provider.selectRoute(routeWithSignals);

    // ALL signals (both city + route) must remain active & visible on the map
    expect(provider.activeSignals.length, 3);
    expect(provider.activeSignals.any((s) => s.id == 'CITY_FAR_1'), isTrue);
    expect(provider.activeSignals.any((s) => s.id == 'CITY_FAR_2'), isTrue);
    expect(provider.activeSignals.any((s) => s.id == 'ROUTE_SIG_1'), isTrue);

    // Route-specific telemetry tracks strictly the route signal
    expect(provider.routeSignals.length, 1);
    expect(provider.routeSignals.first.id, 'ROUTE_SIG_1');
    expect(provider.nextTrafficSignal?.id, 'ROUTE_SIG_1');
    expect(provider.isRouteSignal('ROUTE_SIG_1'), isTrue);
    expect(provider.isRouteSignal('CITY_FAR_1'), isFalse);
  });

  test('Residential colony lanes are excluded from traffic signals while major road signals remain',
      () async {
    OsmOverpassService.resetCachesForTesting();
    final snap = await OsmOverpassService.fetchViewportSignalsWithRoads(
      const LatLng(28.6320, 77.4840),
      zoom: 15.5,
      forceRefresh: true,
    );
    expect(snap.fetchSucceeded, isTrue);
    expect(snap.signals.length, 1);
    expect(snap.signals.first.id, 'OSM_VP_88010');
    expect(snap.signals.first.roadClass, 'primary');
    expect(snap.signals.first.junctionName, contains('NH-9'));
  });

  test('District & nearby city signals accumulate cleanly across swipe/scroll camera updates',
      () async {
    OsmOverpassService.resetCachesForTesting();
    final provider = NavigationProvider();
    addTearDown(provider.dispose);

    // Fetch initial area signals (28.632, 77.484 -> NH-9 signal)
    await provider.refreshViewportForTesting(
      const LatLng(28.6320, 77.4840),
      15.5,
      forceRefresh: true,
    );
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88010'), isTrue);

    // Swipe/scroll to nearby city/district area (29.120, 77.820 -> GT Road Hapur Tiraha)
    provider.onMapCameraChanged(
      const LatLng(29.1200, 77.8200),
      12.5,
      bounds: (swLat: 29.06, swLng: 77.74, neLat: 29.18, neLng: 77.90),
    );
    await Future<void>.delayed(const Duration(milliseconds: 550));

    // Cumulative store keeps BOTH the initial signal AND the swiped/district nearby-city signal
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88010'), isTrue);
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88099'), isTrue);

    // Direct district fetch also succeeds
    final districtSnap = await OsmOverpassService.fetchDistrictAndNearbySignals(
      const LatLng(29.1200, 77.8200),
      forceRefresh: true,
    );
    expect(districtSnap.fetchSucceeded, isTrue);
    expect(districtSnap.signals.any((s) => s.id == 'OSM_VP_88099'), isTrue);
  });

  test('Full-map 3D buildings accumulate across swipes without losing earlier patches',
      () async {
    OsmOverpassService.resetCachesForTesting();
    final provider = NavigationProvider();
    addTearDown(provider.dispose);

    await provider.refreshViewportForTesting(
      const LatLng(29.2002, 77.9002),
      15.2,
      forceRefresh: true,
    );
    expect(provider.buildings3D.any((b) => b.id == 'B_66001'), isTrue);

    // Swipe to an adjacent area -> second patch is added while first patch remains
    await provider.refreshViewportForTesting(
      const LatLng(29.2402, 77.9402),
      15.2,
      forceRefresh: true,
    );
    expect(provider.buildings3D.any((b) => b.id == 'B_66001'), isTrue);
    expect(provider.buildings3D.any((b) => b.id == 'B_66002'), isTrue);
    final tower = provider.buildings3D.firstWhere((b) => b.id == 'B_66002');
    expect(tower.kind, 'commercial');
    expect(tower.polygon.length, 4); // Closed ring vertex deduped cleanly
  });

  testWidgets('Transit Mode loads city metro lines/stations and renders Transit Mode UI cleanly',
      (WidgetTester tester) async {
    OsmOverpassService.resetCachesForTesting();
    await tester.binding.setSurfaceSize(const Size(1366, 860));

    final provider = NavigationProvider();
    addTearDown(provider.dispose);
    provider.focusOnLocation(const LatLng(29.202, 77.902), zoom: 15.0);
    provider.toggleTransitOverlay();

    await tester.pumpWidget(
      ChangeNotifierProvider<NavigationProvider>.value(
        value: provider,
        child: const MaterialApp(
          debugShowCheckedModeBanner: false,
          home: MainNavigationScreen(),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 250));

    expect(provider.showTransitOverlay, isTrue);
    expect(provider.viewportTransitLines, isNotEmpty);
    expect(provider.viewportTransitStations, isNotEmpty);
    expect(
      find.textContaining('Transit Mode · 1 Lines · 1 Stations'),
      findsOneWidget,
    );
    expect(find.text('Central Metro Hub'), findsAtLeastNWidgets(1));

    // MapLayersSheet also exposes Transit Mode toggle chip
    await tester.tap(find.byIcon(Icons.layers_rounded).first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Transit Mode'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(null);
  });
}
