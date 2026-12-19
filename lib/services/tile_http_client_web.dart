import 'package:http/http.dart' as http;

http.BaseClient createTileHttpClient() {
  final client = http.Client();
  return client is http.BaseClient ? client : _DelegatingClient(client);
}

class _DelegatingClient extends http.BaseClient {
  final http.Client _inner;
  _DelegatingClient(this._inner);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => _inner.send(request);

  @override
  void close() => _inner.close();
}
