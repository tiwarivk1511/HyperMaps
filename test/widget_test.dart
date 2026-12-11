import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_maps/main.dart';
import 'package:hyper_maps/models/navigation_route.dart';
import 'package:hyper_maps/models/road_incident.dart';
import 'package:hyper_maps/models/traffic_signal.dart';
import 'package:hyper_maps/providers/navigation_provider.dart';
import 'package:hyper_maps/services/ai_copilot_service.dart';
import 'package:hyper_maps/services/permissions_service.dart';
import 'package:hyper_maps/services/routing_and_places_service.dart';
import 'package:hyper_maps/services/traffic_signal_service.dart';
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
  _FakeHttpClientResponse(this.url);

  bool get _isTileRequest =>
      url.path.endsWith('.png') ||
      url.host.contains('tile') ||
      url.host.contains('google.com') ||
      url.host.contains('openstreetmap');

  @override
  int get statusCode => _isTileRequest ? 200 : 503;

  @override
  int get contentLength => _isTileRequest ? _transparentPng.length : 0;

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  bool get isRedirect => false;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => _isTileRequest ? 'OK' : 'Service Unavailable';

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
    final stream =
        _isTileRequest ? Stream<List<int>>.value(_transparentPng) : const Stream<List<int>>.empty();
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

      expect(find.text('HYPERMAPS PRO'), findsOneWidget);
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
}
