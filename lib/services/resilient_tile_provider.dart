import 'package:flutter_map/flutter_map.dart';
import 'package:http/retry.dart';

import 'tile_http_client_stub.dart'
    if (dart.library.io) 'tile_http_client_io.dart'
    if (dart.library.js_interop) 'tile_http_client_web.dart';

/// Creates a bounded, connection-throttled HTTP client for map tiles and
/// wraps [NetworkTileProvider] with [silenceExceptions] enabled so dropped
/// sockets or keep-alive resets never trigger uncaught image codec exceptions.
class ResilientTileProvider extends NetworkTileProvider {
  ResilientTileProvider()
      : super(
          silenceExceptions: true,
          headers: {
            'User-Agent': 'HyperMaps/3.0',
            'Accept': 'image/png,image/webp,image/*;q=0.8',
          },
          httpClient: RetryClient(
            createTileHttpClient(),
            retries: 1,
            when: (response) => response.statusCode >= 500 || response.statusCode == 429,
            whenError: (_, _) => true,
            delay: (_) => const Duration(milliseconds: 120),
          ),
        );

  @override
  Future<void> dispose() async {
    // Lifecycle managed explicitly via [closeShared] on MapCanvas.dispose.
  }

  Future<void> closeShared() => super.dispose();
}
