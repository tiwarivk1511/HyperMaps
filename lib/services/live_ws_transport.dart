import 'dart:async';

/// Platform-agnostic bidirectional text WebSocket channel.
abstract class LiveWsChannel {
  Stream<String> get messages;
  Future<void> get done;
  void sendText(String payload);
  Future<void> close([int? code, String? reason]);
}

typedef LiveWsConnector = Future<LiveWsChannel> Function(Uri uri);
