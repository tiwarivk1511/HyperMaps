import 'package:http/http.dart' as http;

http.BaseClient createTileHttpClient() => _FallbackClient(http.Client());

class _FallbackClient extends http.BaseClient {
  final http.Client _inner;
  _FallbackClient(this._inner);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => _inner.send(request);

  @override
  void close() => _inner.close();
}
