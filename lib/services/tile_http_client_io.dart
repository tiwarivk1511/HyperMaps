import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Bounds concurrent connections per tile host and shortens idle keep-alive
/// timeouts on Windows/Android/Desktop IO so tile CDNs do not abruptly close
/// pooled sockets mid-header.
http.BaseClient createTileHttpClient() {
  final ioClient = HttpClient()
    ..maxConnectionsPerHost = 4
    ..connectionTimeout = const Duration(seconds: 6)
    ..idleTimeout = const Duration(seconds: 3);
  return IOClient(ioClient);
}
