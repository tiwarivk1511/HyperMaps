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
import 'package:hyper_maps/ui/screens/splash_screen.dart';
import 'package:hyper_maps/ui/theme/app_theme.dart';
import 'package:hyper_maps/ui/widgets/hyper_maps_logo.dart';
import 'package:hyper_maps/ui/widgets/all_signals_drawer.dart';
import 'package:hyper_maps/ui/widgets/drive_simulation_bar.dart';
import 'package:hyper_maps/ui/widgets/sculta_3d_preview_sheet.dart';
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
import 'package:hyper_maps/services/live_websocket_service.dart';
import 'package:hyper_maps/services/live_ws_transport.dart';
import 'package:hyper_maps/services/osm_overpass_service.dart';
import 'package:hyper_maps/services/permissions_service.dart';
import 'package:hyper_maps/services/resilient_tile_provider.dart';
import 'package:hyper_maps/services/sculta_scene_exporter.dart';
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
        final isSecondPatch = ql.contains('29.25') ||
            ql.contains('29.26') ||
            ql.contains('77.95') ||
            ql.contains('77.96');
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
                  if (isSecondPatch) ...{
                    'building:colour': '#2B5288',
                    'roof:colour': '#3A67A4',
                    'roof:shape': 'pyramidal',
                    'building:material': 'glass',
                  },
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
              if (isSecondPatch)
                {
                  'type': 'relation',
                  'id': 66003,
                  'tags': {
                    'building': 'apartments',
                    'building:levels': '14',
                    'name': 'Oxford Courtyard Complex',
                  },
                  'members': [
                    {
                      'type': 'way',
                      'role': 'outer',
                      'geometry': [
                        {'lat': 29.2420, 'lon': 77.9420},
                        {'lat': 29.2420, 'lon': 77.9430},
                        {'lat': 29.2430, 'lon': 77.9430},
                        {'lat': 29.2430, 'lon': 77.9420},
                        {'lat': 29.2420, 'lon': 77.9420},
                      ],
                    },
                  ],
                },
              if (isSecondPatch) ...[
                {
                  'type': 'way',
                  'id': 66004,
                  'tags': {
                    'building': 'apartments',
                    'shop': 'mall',
                    'name': 'Gaur City Mall Plaza',
                  },
                  'geometry': [
                    {'lat': 29.2410, 'lon': 77.9410},
                    {'lat': 29.2410, 'lon': 77.9416},
                    {'lat': 29.2416, 'lon': 77.9416},
                    {'lat': 29.2416, 'lon': 77.9410},
                    {'lat': 29.2410, 'lon': 77.9410},
                  ],
                },
                {
                  'type': 'way',
                  'id': 66005,
                  'tags': {
                    'building': 'industrial',
                    'name': 'Noida Steel Factory',
                  },
                  'geometry': [
                    {'lat': 29.2418, 'lon': 77.9410},
                    {'lat': 29.2418, 'lon': 77.9415},
                    {'lat': 29.2422, 'lon': 77.9415},
                    {'lat': 29.2422, 'lon': 77.9410},
                    {'lat': 29.2418, 'lon': 77.9410},
                  ],
                },
                {
                  'type': 'way',
                  'id': 66006,
                  'tags': {
                    'building': 'house',
                  },
                  'geometry': [
                    {'lat': 29.2401, 'lon': 77.9410},
                    {'lat': 29.2401, 'lon': 77.9412},
                    {'lat': 29.2403, 'lon': 77.9412},
                    {'lat': 29.2403, 'lon': 77.9410},
                    {'lat': 29.2401, 'lon': 77.9410},
                  ],
                },
                {
                  'type': 'way',
                  'id': 66007,
                  'tags': {
                    'railway': 'station',
                    'name': 'Ghaziabad Junction Railway Station',
                  },
                  'geometry': [
                    {'lat': 29.2432, 'lon': 77.9410},
                    {'lat': 29.2432, 'lon': 77.9418},
                    {'lat': 29.2435, 'lon': 77.9418},
                    {'lat': 29.2435, 'lon': 77.9410},
                    {'lat': 29.2432, 'lon': 77.9410},
                  ],
                },
                {
                  'type': 'node',
                  'id': 66008,
                  'lat': 29.2445,
                  'lon': 77.9445,
                  'tags': {
                    'railway': 'station',
                    'station': 'subway',
                    'name': 'Electronic City Metro Station',
                  },
                },
                {
                  'type': 'way',
                  'id': 66009,
                  'tags': {
                    'historic': 'fort',
                    'name': 'Lal Qila Historic Fort',
                  },
                  'geometry': [
                    {'lat': 29.2450, 'lon': 77.9410},
                    {'lat': 29.2450, 'lon': 77.9416},
                    {'lat': 29.2456, 'lon': 77.9416},
                    {'lat': 29.2456, 'lon': 77.9410},
                    {'lat': 29.2450, 'lon': 77.9410},
                  ],
                },
                {
                  'type': 'node',
                  'id': 66010,
                  'lat': 29.2462,
                  'lon': 77.9412,
                  'tags': {
                    'amenity': 'place_of_worship',
                    'name': 'ISKCON Temple Noida',
                  },
                },
                {
                  'type': 'way',
                  'id': 66011,
                  'tags': {
                    'tourism': 'museum',
                    'name': 'National Heritage Museum',
                  },
                  'geometry': [
                    {'lat': 29.2470, 'lon': 77.9430},
                    {'lat': 29.2470, 'lon': 77.9435},
                    {'lat': 29.2475, 'lon': 77.9435},
                    {'lat': 29.2475, 'lon': 77.9430},
                    {'lat': 29.2470, 'lon': 77.9430},
                  ],
                },
                {
                  'type': 'node',
                  'id': 66012,
                  'lat': 29.2485,
                  'lon': 77.9448,
                  'tags': {
                    'railway': 'station',
                    'operator': 'NCRTC',
                    'name': 'Ghaziabad RRTS Namo Bharat Station',
                  },
                },
                {
                  'type': 'node',
                  'id': 66013,
                  'lat': 29.2495,
                  'lon': 77.9410,
                  'tags': {
                    'historic': 'monument',
                    'name': 'India Gate',
                  },
                },
                {
                  'type': 'node',
                  'id': 66014,
                  'lat': 29.2508,
                  'lon': 77.9415,
                  'tags': {
                    'historic': 'tower',
                    'man_made': 'tower',
                    'name': 'Qutub Minar',
                  },
                },
                {
                  'type': 'node',
                  'id': 66015,
                  'lat': 29.2520,
                  'lon': 77.9420,
                  'tags': {
                    'historic': 'tomb',
                    'name': 'Taj Mahal',
                  },
                },
                {
                  'type': 'way',
                  'id': 66016,
                  'tags': {
                    'amenity': 'place_of_worship',
                    'religion': 'muslim',
                    'name': 'Jama Masjid',
                  },
                  'geometry': [
                    {'lat': 29.2530, 'lon': 77.9425},
                    {'lat': 29.2530, 'lon': 77.9432},
                    {'lat': 29.2536, 'lon': 77.9432},
                    {'lat': 29.2536, 'lon': 77.9425},
                    {'lat': 29.2530, 'lon': 77.9425},
                  ],
                },
                {
                  'type': 'way',
                  'id': 66017,
                  'tags': {
                    'building': 'office',
                    'name': 'TCS Corporate IT Park',
                  },
                  'geometry': [
                    {'lat': 29.2540, 'lon': 77.9430},
                    {'lat': 29.2540, 'lon': 77.9436},
                    {'lat': 29.2546, 'lon': 77.9436},
                    {'lat': 29.2546, 'lon': 77.9430},
                    {'lat': 29.2540, 'lon': 77.9430},
                  ],
                },
                {
                  'type': 'way',
                  'id': 66018,
                  'tags': {
                    'waterway': 'river',
                    'name': 'Yamuna River',
                  },
                  'geometry': [
                    {'lat': 29.2400, 'lon': 77.9460},
                    {'lat': 29.2450, 'lon': 77.9465},
                    {'lat': 29.2500, 'lon': 77.9470},
                  ],
                },
                {
                  'type': 'way',
                  'id': 66019,
                  'tags': {
                    'highway': 'primary',
                    'bridge': 'yes',
                    'name': 'Signature River Bridge',
                  },
                  'geometry': [
                    {'lat': 29.2450, 'lon': 77.9455},
                    {'lat': 29.2450, 'lon': 77.9475},
                  ],
                },
                {
                  'type': 'way',
                  'id': 66020,
                  'tags': {
                    'leisure': 'park',
                    'name': 'Central City Green Park',
                  },
                  'geometry': [
                    {'lat': 29.2420, 'lon': 77.9480},
                    {'lat': 29.2420, 'lon': 77.9488},
                    {'lat': 29.2428, 'lon': 77.9488},
                    {'lat': 29.2428, 'lon': 77.9480},
                    {'lat': 29.2420, 'lon': 77.9480},
                  ],
                },
                {
                  'type': 'way',
                  'id': 66021,
                  'tags': {
                    'railway': 'subway',
                    'bridge': 'viaduct',
                    'name': 'Blue Line Metro Viaduct',
                  },
                  'geometry': [
                    {'lat': 29.2465, 'lon': 77.9455},
                    {'lat': 29.2465, 'lon': 77.9475},
                  ],
                },
                {
                  'type': 'way',
                  'id': 66022,
                  'tags': {
                    'railway': 'rail',
                    'bridge': 'yes',
                    'name': 'Yamuna Rail Bridge',
                  },
                  'geometry': [
                    {'lat': 29.2475, 'lon': 77.9455},
                    {'lat': 29.2475, 'lon': 77.9475},
                  ],
                },
                {
                  'type': 'way',
                  'id': 66023,
                  'tags': {
                    'railway': 'rail',
                    'name': 'Northern Railway Main Line',
                  },
                  'geometry': [
                    {'lat': 29.2485, 'lon': 77.9455},
                    {'lat': 29.2485, 'lon': 77.9475},
                  ],
                },
                {
                  'type': 'way',
                  'id': 66024,
                  'tags': {
                    'building': 'school',
                    'amenity': 'school',
                    'name': 'Delhi Public School',
                  },
                  'geometry': [
                    {'lat': 29.2495, 'lon': 77.9480},
                    {'lat': 29.2495, 'lon': 77.9486},
                    {'lat': 29.2500, 'lon': 77.9486},
                    {'lat': 29.2500, 'lon': 77.9480},
                    {'lat': 29.2495, 'lon': 77.9480},
                  ],
                },
                {
                  'type': 'way',
                  'id': 66025,
                  'tags': {
                    'building': 'yes',
                  },
                  'geometry': [
                    {'lat': 29.2555, 'lon': 77.9490},
                    {'lat': 29.2555, 'lon': 77.9496},
                    {'lat': 29.2560, 'lon': 77.9496},
                    {'lat': 29.2560, 'lon': 77.9490},
                    {'lat': 29.2555, 'lon': 77.9490},
                  ],
                },
                {
                  'type': 'node',
                  'id': 66026,
                  'lat': 29.2556,
                  'lon': 77.9491,
                  'tags': {
                    'historic': 'fort',
                    'name': 'Purana Qila',
                  },
                },
              ],
            ],
          }),
        );
        return;
      }
      if (ql.contains('railway') && ql.contains('28.81')) {
        _statusCode = 200;
        _bodyBytes = utf8.encode(
          jsonEncode({
            'elements': [
              {
                'type': 'relation',
                'id': 56000,
                'tags': {
                  'route': 'subway',
                  'name': 'Magenta Line',
                  'ref': 'ML',
                  'colour': 'magenta',
                },
                'members': [
                  {
                    'type': 'way',
                    'ref': 56001,
                    'role': '',
                    'geometry': [
                      {'lat': 28.7100, 'lon': 77.3100},
                      {'lat': 28.7180, 'lon': 77.3180},
                    ],
                  },
                  {
                    'type': 'way',
                    'ref': 56002,
                    'role': '',
                    'geometry': [
                      {'lat': 28.7180, 'lon': 77.3180},
                      {'lat': 28.7260, 'lon': 77.3260},
                      {'lat': 28.7340, 'lon': 77.3340},
                    ],
                  },
                  {
                    'type': 'node',
                    'ref': 56010,
                    'role': 'stop',
                    'lat': 28.7180,
                    'lon': 77.3180,
                  },
                ],
              },
              {
                'type': 'way',
                'id': 56001,
                'tags': {'railway': 'subway'},
                'geometry': [
                  {'lat': 28.7100, 'lon': 77.3100},
                  {'lat': 28.7180, 'lon': 77.3180},
                ],
              },
              {
                'type': 'node',
                'id': 56010,
                'lat': 28.7180,
                'lon': 77.3180,
                'tags': {
                  'railway': 'station',
                  'station': 'subway',
                  'name': 'Botanical Magenta Interchange',
                },
              },
              {
                'type': 'node',
                'id': 56011,
                'lat': 28.7340,
                'lon': 77.3340,
                'tags': {
                  'railway': 'station',
                  'station': 'subway',
                  'name': 'Okhla Bird Sanctuary Metro',
                },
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
      if (!ql.contains('way["building"]') &&
          (ql.contains('railway') || ql.contains('bus_station'))) {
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
              {
                'type': 'node',
                'id': 92099,
                'lat': 28.6062,
                'lon': 77.4291,
                'tags': {
                  'amenity': 'hospital',
                  'name': 'City Care Unrelated Clinic',
                  'addr:city': 'Greater Noida',
                },
              },
            ],
          }),
        );
        return;
      }
    }

    if (url.host.contains('geocode.arcgis.com')) {
      final q = (url.queryParameters['SingleLine'] ?? '').toLowerCase();
      final candidates = <Map<String, dynamic>>[];
      if (q.contains('gaur city mall')) {
        candidates.addAll([
          {
            'address': 'Greater Noida, Gautam Buddha Nagar, Uttar Pradesh',
            'location': {'x': 77.53601, 'y': 28.49615},
            'score': 86.67,
            'attributes': {
              'Type': 'City',
              'PlaceName': 'Greater Noida',
              'Place_addr': 'Greater Noida, Gautam Buddha Nagar, Uttar Pradesh',
            },
          },
          {
            'address': 'Gaur City Mall',
            'location': {'x': 77.429656, 'y': 28.605887},
            'score': 78.7,
            'attributes': {
              'Type': 'Building',
              'PlaceName': 'Gaur City Mall',
              'Place_addr': 'Noida Greater Noida Link Rd, Gaur City, Uttar Pradesh 201009',
            },
          },
        ]);
      }
      _statusCode = 200;
      _bodyBytes = utf8.encode(jsonEncode({'candidates': candidates}));
      return;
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

    // Lightning Wayfinding OSRM GeoJSON & FOSSGIS Polyline6 mock for dedicated route tests
    if ((url.host == 'router.project-osrm.org' || url.host == 'routing.openstreetmap.de') &&
        url.path.contains('77.12')) {
      final segments = url.path.split('/').last.split(';');
      final isViaAlternate = segments.length >= 3;
      final isPolyline6 = url.queryParameters['geometries'] == 'polyline6';
      final pts = isViaAlternate
          ? const [
              LatLng(28.5500, 77.1200),
              LatLng(28.5620, 77.1750),
              LatLng(28.5780, 77.2200),
              LatLng(28.5900, 77.2600),
            ]
          : const [
              LatLng(28.5500, 77.1200),
              LatLng(28.5580, 77.1550),
              LatLng(28.5720, 77.2050),
              LatLng(28.5900, 77.2600),
            ];
      final geomValue = isPolyline6
          ? RoutingAndPlacesService.encodePolyline(pts, precision: 6)
          : {
              'type': 'LineString',
              'coordinates': pts.map((p) => [p.longitude, p.latitude]).toList(),
            };
      _statusCode = 200;
      _bodyBytes = utf8.encode(
        jsonEncode({
          'code': 'Ok',
          'routes': [
            {
              'distance': isViaAlternate ? 14200.0 : 15800.0,
              'duration': isViaAlternate ? 1320.0 : 1080.0,
              'geometry': geomValue,
              'legs': [
                {
                  'annotation': {
                    'speed': [15.0, 14.0, 16.0],
                    'duration': [360.0, 360.0, 360.0],
                  },
                  'steps': [
                    {
                      'name': isViaAlternate ? 'Ring Road Shortcut' : 'NH-48 Expressway',
                      'distance': isViaAlternate ? 14200.0 : 15800.0,
                      'maneuver': {
                        'type': 'depart',
                        'modifier': 'straight',
                        'location': [pts.first.longitude, pts.first.latitude],
                      },
                    },
                    {
                      'name': 'Destination',
                      'distance': 0.0,
                      'maneuver': {
                        'type': 'arrive',
                        'modifier': '',
                        'location': [pts.last.longitude, pts.last.latitude],
                      },
                    },
                  ],
                },
              ],
            },
          ],
        }),
      );
      return;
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

    // Exact POI beats broad City container & rejects unrelated single-word noise
    final mallHits = await RoutingAndPlacesService.searchPlaces(
      'Gaur City Mall Greater Noida',
      proximityCenter: const LatLng(28.6060, 77.4295),
    );
    expect(mallHits, isNotEmpty);
    expect(mallHits.first.title, 'Gaur City Mall');
    expect(mallHits.any((p) => p.title.contains('City Care Unrelated')), isFalse);

    // Typo tolerance & "near me" cleanup
    final typoHits = await RoutingAndPlacesService.searchPlaces(
      'Conaught Place',
      proximityCenter: const LatLng(28.6129, 77.2295),
    );
    expect(typoHits, isNotEmpty);
    expect(typoHits.first.title, contains('Connaught Place'));

    final nearMeHits = await RoutingAndPlacesService.searchPlaces(
      'cafe near me',
      proximityCenter: const LatLng(28.6305, 77.2201),
    );
    expect(nearMeHits, isNotEmpty);
    expect(nearMeHits.any((p) => p.title.toLowerCase().contains('blue tokai')), isTrue);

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

    final tileLayer = tester.widget<TileLayer>(find.byType(TileLayer).first);
    expect(tileLayer.maxNativeZoom, 17);
    expect(tileLayer.maxZoom, double.infinity);
    expect(find.byType(TileLayer), findsNWidgets(2)); // Terrain base + 3D Satellite relief blend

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

  test('Traffic signals filter strictly to visible screen bounds and update dynamically on map scroll',
      () async {
    OsmOverpassService.resetCachesForTesting();
    final provider = NavigationProvider();
    addTearDown(provider.dispose);

    // Fetch initial visible area signals (28.632, 77.484 -> NH-9 signal)
    provider.onMapCameraChanged(
      const LatLng(28.6320, 77.4840),
      15.5,
      bounds: (swLat: 28.610, swLng: 77.460, neLat: 28.655, neLng: 77.510),
    );
    await provider.refreshViewportForTesting(
      const LatLng(28.6320, 77.4840),
      15.5,
      forceRefresh: true,
    );
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88010'), isTrue);
    expect(provider.visibleSignals.every((s) => s.id == 'OSM_VP_88010'), isTrue);

    // Scroll to another area (29.120, 77.820 -> GT Road Hapur Tiraha): list updates to ONLY new viewport signals
    provider.onMapCameraChanged(
      const LatLng(29.1200, 77.8200),
      14.5,
      bounds: (swLat: 29.06, swLng: 77.74, neLat: 29.18, neLng: 77.90),
    );
    await Future<void>.delayed(const Duration(milliseconds: 550));

    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88099'), isTrue);
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88010'), isFalse);

    // Scrolling back immediately updates signal list back to the original screen area
    provider.onMapCameraChanged(
      const LatLng(28.6320, 77.4840),
      15.5,
      bounds: (swLat: 28.610, swLng: 77.460, neLat: 28.655, neLng: 77.510),
    );
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88010'), isTrue);
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88099'), isFalse);

    // Zoom in tightly around NH-9 signal (28.6380, 77.4900) -> only that zoomed-in signal remains
    provider.onMapCameraChanged(
      const LatLng(28.6380, 77.4900),
      17.0,
      bounds: (swLat: 28.634, swLng: 77.486, neLat: 28.642, neLng: 77.494),
    );
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88010'), isTrue);
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88099'), isFalse);

    // Zoom in tightly away from NH-9 signal -> signal immediately drops out of visible bounds
    provider.onMapCameraChanged(
      const LatLng(28.6300, 77.4820),
      17.2,
      bounds: (swLat: 28.626, swLng: 77.478, neLat: 28.634, neLng: 77.486),
    );
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88010'), isFalse);

    // Zoom out cleanly across wide bounds spanning both -> both signals update into the list immediately
    provider.onMapCameraChanged(
      const LatLng(28.8800, 77.6500),
      11.0,
      bounds: (swLat: 28.600, swLng: 77.450, neLat: 29.180, neLng: 77.900),
    );
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88010'), isTrue);
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88099'), isTrue);

    // Zoom back in -> narrows traffic signals list back to zoomed-in screen bounds
    provider.onMapCameraChanged(
      const LatLng(28.6320, 77.4840),
      16.8,
      bounds: (swLat: 28.615, swLng: 77.465, neLat: 28.650, neLng: 77.505),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88010'), isTrue);
    expect(provider.activeSignals.any((s) => s.id == 'OSM_VP_88099'), isFalse);

    // Memoized polydata returns identical instance cleanly when unchanged, and envelope cache hits in 0ms
    final poly1 = provider.signalGeoJsonPolydata;
    final poly2 = provider.signalGeoJsonPolydata;
    expect(identical(poly1, poly2), isTrue);

    final cachedEnvelopeSnap = await OsmOverpassService.fetchViewportSignalsWithRoads(
      const LatLng(28.6325, 77.4845),
      zoom: 16.8,
      bounds: (swLat: 28.615, swLng: 77.465, neLat: 28.650, neLng: 77.505),
    );
    expect(cachedEnvelopeSnap.fetchSucceeded, isTrue);
    expect(cachedEnvelopeSnap.signals.any((s) => s.id == 'OSM_VP_88010'), isTrue);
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
    expect(tower.roofShape, 'pyramidal');
    expect(tower.material, 'glass');
    expect(tower.wallColor, const Color(0xFF2B5288));
    expect(tower.roofColor, const Color(0xFF3A67A4));
    expect(provider.buildings3D.any((b) => b.id == 'B_66003'), isTrue);

    // Wide full-screen bounds with 0m center move populates remaining sectors via spatial grid tiling
    provider.onMapCameraChanged(
      const LatLng(29.2002, 77.9002),
      15.2,
      bounds: (swLat: 29.185, swLng: 77.880, neLat: 29.255, neLng: 77.955),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(provider.buildings3D.any((b) => b.id == 'B_66001'), isTrue);
    expect(provider.buildings3D.any((b) => b.id == 'B_66003'), isTrue);

    // Distinct architectural categories: Mall, Industrial Factory, House, Metro & Railway Station
    final mall = provider.buildings3D.firstWhere((b) => b.id == 'B_66004');
    expect(mall.kind, 'mall');

    final factory = provider.buildings3D.firstWhere((b) => b.id == 'B_66005');
    expect(factory.kind, 'industrial');
    expect(factory.roofShape, 'sawtooth');
    expect(factory.heightMeters, lessThan(16.0));

    final house = provider.buildings3D.firstWhere((b) => b.id == 'B_66006');
    expect(house.kind, 'house');
    expect(house.roofShape, 'hipped');
    expect(house.heightMeters, lessThanOrEqualTo(8.5));

    final trainStn = provider.buildings3D.firstWhere((b) => b.id == 'B_66007');
    expect(trainStn.kind, 'train_station');
    expect(trainStn.roofShape, 'vaulted');

    final metroStn = provider.buildings3D.firstWhere((b) => b.id == 'B_STN_66008');
    expect(metroStn.kind, 'metro_station');
    expect(metroStn.roofShape, 'vaulted');
    expect(metroStn.minHeightMeters, greaterThan(0.0));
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

    // MapLayersSheet also exposes Transit Mode and 3D Satellite toggle chips
    await tester.tap(find.byIcon(Icons.layers_rounded).first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Transit Mode'), findsOneWidget);
    expect(find.text('3D Satellite'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Calling openTransitPlanner immediately activates Transit Mode, Directions & computes transit timetables
    provider.openTransitPlanner();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 350)));
    await tester.pump(const Duration(milliseconds: 350));
    expect(provider.travelMode, TravelMode.transit);
    expect(provider.isDirectionsMode, isTrue);
    expect(provider.showTransitOverlay, isTrue);
    expect(provider.transitRoutes, isNotEmpty);
    expect(provider.availableRoutes, isNotEmpty);

    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('HyperMapsLogoPin uses uploaded pin image asset cleanly across light & dark wrappers',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          backgroundColor: Color(0xFF040814),
          body: Center(
            child: HyperMapsFullLogo(logoSize: 72),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 150));

    final imgFinder = find.byType(Image);
    expect(imgFinder, findsOneWidget);
    final imgWidget = tester.widget<Image>(imgFinder);
    expect(imgWidget.image, isA<AssetImage>());
    expect((imgWidget.image as AssetImage).assetName, kHyperMapsPinAsset);
    expect(find.text('HyperMaps'), findsOneWidget);
    expect(find.text('BY HYPERLOGICS INFOTECH'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Modern SplashScreen renders animated branding cleanly across desktop, tablet & mobile and transitions on Explore tap',
      (WidgetTester tester) async {
    for (final size in [
      const Size(1366, 860),
      const Size(920, 720),
      const Size(412, 820),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        HyperMapsApp(key: ValueKey(size), enableSplash: true),
      );
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.byType(HyperMapsLogoPin), findsOneWidget);
      expect(find.text('HyperMaps'), findsOneWidget);
      expect(find.text('BY HYPERLOGICS INFOTECH'), findsOneWidget);
      expect(find.text('3D City Grid'), findsOneWidget);
      expect(find.text('Live Signals'), findsOneWidget);
      expect(find.text('Transit & AI'), findsOneWidget);
      expect(find.text('Explore App'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    // Verify tapping Explore App transitions cleanly into MainNavigationScreen
    await tester.tap(find.byType(OutlinedButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 650));
    expect(find.byType(MainNavigationScreen), findsOneWidget);
    expect(find.text('Explore Map'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('HyperMaps starts in Light Mode street map with logo-themed MapLayersSheet UI',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 820));
    await tester.pumpWidget(const HyperMapsApp());
    await tester.pump(const Duration(milliseconds: 250));

    final BuildContext ctx = tester.element(find.byType(MainNavigationScreen));
    final nav = Provider.of<NavigationProvider>(ctx, listen: false);
    expect(nav.mapTileStyle, MapTileStyle.voyagerStreet);
    expect(nav.isLightMapStyle, isTrue);
    expect(Theme.of(ctx).brightness, Brightness.light);

    // Speed limit pill ("50") in DriveSimulationBar must use dark ink on Light theme
    final limitText = tester.widget<Text>(
      find.descendant(
        of: find.byType(DriveSimulationBar),
        matching: find.text('${nav.currentRoadSpeedLimitKmH}'),
      ),
    );
    expect(limitText.style?.color, AppTheme.lightInkPrimary);

    // Selecting a searched place renders searchedPlacePin without RenderFlex overflow
    await tester.tap(find.byType(TextField).first);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(find.text('Connaught Place, New Delhi'));
    await tester.pump(const Duration(milliseconds: 220));
    expect(tester.takeException(), isNull);

    // Open MapLayersSheet and verify modernized sections + style switching
    await tester.tap(find.byIcon(Icons.layers_rounded).first);
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.text('Map Layers'), findsOneWidget);
    expect(find.text('MAP STYLE'), findsOneWidget);
    expect(find.text('3D VIEW & MAP DETAILS'), findsOneWidget);
    expect(find.text('LIVE TRAFFIC, TRANSIT & SAFETY'), findsOneWidget);
    expect(find.text('Street / Clean'), findsOneWidget);

    await tester.tap(find.text('Cyber Dark'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(nav.mapTileStyle, MapTileStyle.cyberDark);
    expect(nav.isLightMapStyle, isFalse);
    expect(Theme.of(tester.element(find.byType(MainNavigationScreen))).brightness, Brightness.dark);
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(null);
  });

  test('LiveWebSocketService & NavigationProvider sync hazards/signals and ResilientTileProvider silences socket drops',
      () async {
    final tileProvider = ResilientTileProvider();
    expect(tileProvider.silenceExceptions, isTrue);
    await tileProvider.closeShared();

    final serverInbound = <Map<String, dynamic>>[];
    final serverMessages = StreamController<String>.broadcast();
    final channelDone = Completer<void>();

    final wsService = LiveWebSocketService(
      endpointUrl: 'ws://mock.local/ws/live',
      connector: (_) async => _TestLiveWsChannel(
        inboundLog: serverInbound,
        serverStream: serverMessages,
        doneCompleter: channelDone,
      ),
    );

    final provider = NavigationProvider(webSocketService: wsService);
    addTearDown(provider.dispose);

    await wsService.connect();
    await Future<void>.delayed(Duration.zero);
    expect(provider.wsConnectionState, LiveWsConnectionState.connected);
    expect(serverInbound.any((m) => m['type'] == 'ping'), isTrue);
    expect(serverInbound.any((m) => m['type'] == 'subscribe_viewport'), isTrue);

    // Server replies with pong -> latency recorded cleanly
    final sentTs = serverInbound.firstWhere((m) => m['type'] == 'ping')['ts'];
    serverMessages.add(jsonEncode({
      'type': 'pong',
      'ts': sentTs,
      'server_epoch': 1766060000,
    }));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(provider.wsLatencyMs, isNotNull);

    // Outbound crowd hazard report sent over WebSocket
    provider.reportIncident(IncidentType.roadwork);
    expect(
      serverInbound.any(
        (m) => m['type'] == 'hazard_report' && m['kind'] == 'roadwork',
      ),
      isTrue,
    );

    // Incoming remote hazard broadcast appears immediately on visibleIncidents
    serverMessages.add(jsonEncode({
      'type': 'hazard_broadcast',
      'server_epoch': 1766060005,
      'hazard': {
        'id': 'REMOTE_WS_HAZ_9',
        'kind': 'accident',
        'lat': 28.6140,
        'lng': 77.2310,
        'title': 'Live Collision',
        'description': 'Reported by peer via WebSocket',
      },
    }));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(provider.visibleIncidents.any((e) => e.id == 'REMOTE_WS_HAZ_9'), isTrue);

    await serverMessages.close();
  });

  test('Lightning Wayfinding races GeoJSON & Polyline6, synthesizes alternates & snaps Transit legs',
      () async {
    const start = LatLng(28.5500, 77.1200);
    const end = LatLng(28.5900, 77.2600);

    // 1. Encoded Polyline5 & Polyline6 round-trip fidelity
    final poly6 = RoutingAndPlacesService.encodePolyline([start, end], precision: 6);
    final decoded6 = RoutingAndPlacesService.decodeEncodedPolyline(poly6, precision: 6);
    expect(decoded6.length, 2);
    expect(decoded6.first.latitude, closeTo(start.latitude, 0.00001));
    expect(decoded6.last.longitude, closeTo(end.longitude, 0.00001));

    // 2. Lightning Wayfinding returns Fastest + Shortest alternate road corridors + GeoJSON FeatureCollection
    final routes = await RoutingAndPlacesService.calculateRoutes(
      waypoints: const [start, end],
      originName: 'Vasant Vihar',
      destinationName: 'Noida Gateway',
      travelMode: TravelMode.drive,
      forceRefresh: true,
    );
    expect(routes.length, greaterThanOrEqualTo(2));
    expect(routes.any((r) => r.routeBadge.contains('Fastest')), isTrue);
    expect(routes.any((r) => r.routeBadge.contains('Shortest')), isTrue);

    final fc = RoutingAndPlacesService.buildRoutesGeoJsonFeatureCollection(
      routes,
      activeRouteId: routes.first.id,
    );
    expect(fc['type'], 'FeatureCollection');
    final fcFeatures = fc['features'] as List<dynamic>;
    expect(fcFeatures.length, routes.length);
    final firstProps = (fcFeatures.first as Map<String, dynamic>)['properties'] as Map<String, dynamic>;
    expect((firstProps['encoded_polyline6'] as String).isNotEmpty, isTrue);

    // 3. Transit legs snap to multi-point street/rail polylines instead of 2-point straight beams
    final transitOptions = await TransitAndRideService.planTransitRoutes(
      origin: start,
      destination: end,
      originName: 'Vasant Vihar',
      destinationName: 'Noida Gateway',
      provider: MapProviderEngine.googleMaps,
    );
    expect(transitOptions, isNotEmpty);
    for (final leg in transitOptions.first.legs) {
      expect(leg.polyline.length, greaterThan(2));
    }
  });

  testWidgets('Route preview & Transit planner keep Drive HUD hidden until Start Drive',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1366, 860));
    await tester.pumpWidget(const HyperMapsApp());
    await tester.pump(const Duration(milliseconds: 250));

    // Open Directions -> Transit mode -> Plan routes without starting Drive Mode
    await tester.tap(find.text('Transit').first);
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('PUBLIC TRANSPORT'), findsOneWidget);
    // Driving Lane Guidance & Drive Safety HUD must NOT overlap Transit/Preview screen
    expect(find.text('Lane Guidance'), findsNothing);
    expect(find.text('DRIVE SAFETY RADAR'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(null);
  });

  test('OSM Metro route relations stitch contiguous tracks, color-link stations & snap Transit legs',
      () async {
    OsmOverpassService.resetCachesForTesting();
    final snap = await OsmOverpassService.fetchViewportTransitNetwork(
      const LatLng(28.7220, 77.3220),
      forceRefresh: true,
    );

    // Fragmented member ways (56001 + 56002) stitch into 1 continuous relation line and deduplicate standalone way 56001
    expect(snap.lines.length, 1);
    expect(snap.lines.first.name, 'Magenta Line');
    expect(snap.lines.first.color, const Color(0xFFC026D3));
    expect(snap.lines.first.polyline.length, greaterThanOrEqualTo(4));

    // Station at stop node inherits the Magenta Line color & line code badge
    final interchange = snap.stations.firstWhere(
      (s) => s.title.contains('Botanical Magenta'),
    );
    expect(interchange.color, const Color(0xFFC026D3));
    expect(interchange.badgeText, contains('ML'));

    // Transit planner snaps its Metro leg directly onto the stitched Magenta Line track
    final transitOptions = await TransitAndRideService.planTransitRoutes(
      origin: const LatLng(28.7175, 77.3175),
      destination: const LatLng(28.7345, 77.3345),
      originName: 'Sector 38',
      destinationName: 'Okhla Phase II',
      provider: MapProviderEngine.googleMaps,
    );
    expect(transitOptions, isNotEmpty);
    final railLeg = transitOptions.first.legs.firstWhere((l) => l.type == TransitLineType.metro);
    expect(railLeg.lineName, 'Magenta Line');
    expect(railLeg.lineColor, const Color(0xFFC026D3));
    expect(railLeg.polyline.length, greaterThanOrEqualTo(4));
  });

  test('3D landmark & RRTS/Fort/Temple/Museum archetypes classify with distinct roofs and heights',
      () async {
    OsmOverpassService.resetCachesForTesting();
    final snap = await OsmOverpassService.fetch3DBuildingsSnapshot(
      const LatLng(29.2450, 77.9450),
      zoom: 15.2,
      bounds: (swLat: 29.235, swLng: 77.935, neLat: 29.255, neLng: 77.955),
      forceRefresh: true,
    );

    final fort = snap.buildings.firstWhere((b) => b.id == 'B_66009');
    expect(fort.kind, 'historic_fort');
    expect(fort.roofShape, 'battlement');
    expect(fort.heightMeters, greaterThanOrEqualTo(21.0));

    final temple = snap.buildings.firstWhere((b) => b.id == 'B_LMK_66010');
    expect(temple.kind, 'temple_heritage');
    expect(temple.roofShape, 'temple_shikhara');

    final museum = snap.buildings.firstWhere((b) => b.id == 'B_66011');
    expect(museum.kind, 'monument_attraction');
    expect(museum.roofShape, 'pyramidal');

    final rrts = snap.buildings.firstWhere((b) => b.id == 'B_STN_66012');
    expect(rrts.kind, 'rrts_station');
    expect(rrts.roofShape, 'vaulted');
    expect(rrts.minHeightMeters, greaterThan(0.0));

    // Iconic Monuments, Corporate Towers, Bridges, Rivers & Parks
    final indiaGate = snap.buildings.firstWhere((b) => b.id == 'B_LMK_66013');
    expect(indiaGate.kind, 'arch_monument');
    expect(indiaGate.roofShape, 'arch');
    expect(indiaGate.minLat, isNotNull);

    final qutub = snap.buildings.firstWhere((b) => b.id == 'B_LMK_66014');
    expect(qutub.kind, 'tower_minaret');
    expect(qutub.roofShape, 'minar');

    final taj = snap.buildings.firstWhere((b) => b.id == 'B_LMK_66015');
    expect(taj.kind, 'taj_mausoleum');
    expect(taj.roofShape, 'taj_dome');

    final masjid = snap.buildings.firstWhere((b) => b.id == 'B_66016');
    expect(masjid.kind, 'mosque_dome');
    expect(masjid.roofShape, 'mosque_dome');

    final corp = snap.buildings.firstWhere((b) => b.id == 'B_66017');
    expect(corp.kind, 'corporate_tower');
    expect(corp.heightMeters, greaterThanOrEqualTo(28.0));

    final river = snap.buildings.firstWhere((b) => b.id == 'B_WTR_66018');
    expect(river.kind, 'water_river');
    expect(river.polygon.length, greaterThanOrEqualTo(4));

    final bridge = snap.buildings.firstWhere((b) => b.id == 'B_BRG_66019');
    expect(bridge.kind, 'bridge_3d');
    expect(bridge.minHeightMeters, greaterThan(4.0));

    final park = snap.buildings.firstWhere((b) => b.id == 'B_PRK_66020');
    expect(park.kind, 'park_terrain');

    final metroBridge = snap.buildings.firstWhere((b) => b.id == 'B_BRG_66021');
    expect(metroBridge.kind, 'metro_bridge_3d');
    expect(metroBridge.minHeightMeters, greaterThan(5.0));

    final railBridge = snap.buildings.firstWhere((b) => b.id == 'B_BRG_66022');
    expect(railBridge.kind, 'rail_bridge_3d');
    expect(railBridge.minHeightMeters, greaterThan(4.0));

    final railTrack = snap.buildings.firstWhere((b) => b.id == 'B_TRK_66023');
    expect(railTrack.kind, 'railway_track_3d');
    expect(railTrack.minHeightMeters, 0.0);

    final school = snap.buildings.firstWhere((b) => b.id == 'B_66024');
    expect(school.kind, 'school_campus');
    expect(school.roofShape, 'gabled');

    // Anonymous OSM building polygon enclosing Purana Qila node promotes directly to historic_fort
    final promotedFort = snap.buildings.firstWhere((b) => b.id == 'B_66025');
    expect(promotedFort.kind, 'historic_fort');
    expect(promotedFort.roofShape, 'battlement');
    expect(promotedFort.name, 'Purana Qila');
  });

  testWidgets('Sculta3DPreviewSheet displays watertight layout and switches views',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final path in const [
      'assets/3d/hypermaps_city_layout.sculta',
      'assets/3d/hypermaps_city_layout.glb',
      'assets/3d/hypermaps_city_layout_iso.png',
      'assets/3d/hypermaps_city_layout_quad.png',
      'assets/3d/hypermaps_city_layout_top.png',
      'assets/3d/hypermaps_city_layout_blueprint.svg',
    ]) {
      final f = File(path);
      expect(f.existsSync(), isTrue, reason: 'Missing Sculta asset: $path');
      expect(f.lengthSync(), greaterThan(100), reason: 'Empty Sculta asset: $path');
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(body: Sculta3DPreviewSheet()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sculta 3D City Layout'), findsOneWidget);
    expect(find.text('Isometric'), findsOneWidget);
    expect(find.text('4-View Quad'), findsOneWidget);
    expect(find.text('Top-Down'), findsOneWidget);

    await tester.tap(find.text('4-View Quad'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);

    await tester.tap(find.text('Top-Down'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);

    for (final name in const [
      'india_gate',
      'taj_mahal',
      'red_fort',
      'qutub_minar',
      'temple_heritage',
      'mosque_dome',
      'rrts_station',
      'metro_station',
      'train_station',
      'corporate_tower',
      'school_campus',
      'mall',
    ]) {
      for (final ext in const ['sculta', 'glb', 'png']) {
        final f = File('assets/3d/models/$name.$ext');
        expect(f.existsSync(), isTrue, reason: 'Missing Sculta model: ${f.path}');
        expect(f.lengthSync(), greaterThan(500), reason: 'Empty Sculta model: ${f.path}');
      }
    }

    // Live viewport exporter converts real OSM footprints into valid Sculta-Pipe
    final script = ScultaSceneExporter.exportViewportToSculta(
      center: const LatLng(28.6129, 77.2295),
      footprints: const [
        Building3DFootprint(
          id: 'B_IG_1',
          polygon: [
            LatLng(28.6128, 77.2294),
            LatLng(28.6128, 77.2296),
            LatLng(28.6130, 77.2296),
            LatLng(28.6130, 77.2294),
          ],
          heightMeters: 42.0,
          name: 'India Gate',
          kind: 'arch_monument',
        ),
      ],
    );
    expect(script, contains('units("m")'));
    expect(script, contains('extrude2d(['));
    expect(script, contains('z1=42.00'));
    expect(script, contains('warm_sandstone'));
  });
}

class _TestLiveWsChannel implements LiveWsChannel {
  final List<Map<String, dynamic>> inboundLog;
  final StreamController<String> serverStream;
  final Completer<void> doneCompleter;

  _TestLiveWsChannel({
    required this.inboundLog,
    required this.serverStream,
    required this.doneCompleter,
  });

  @override
  Stream<String> get messages => serverStream.stream;

  @override
  Future<void> get done => doneCompleter.future;

  @override
  void sendText(String payload) {
    inboundLog.add(jsonDecode(payload) as Map<String, dynamic>);
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    if (!doneCompleter.isCompleted) doneCompleter.complete();
  }
}
