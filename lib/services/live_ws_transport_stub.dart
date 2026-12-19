import 'live_ws_transport.dart';

Future<LiveWsChannel> connectLiveWsPlatform(Uri _) {
  return Future.error(UnsupportedError('WebSocket unsupported on this platform'));
}
