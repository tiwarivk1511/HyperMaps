import 'dart:async';
import 'dart:io';

import 'live_ws_transport.dart';

class _IoLiveWsChannel implements LiveWsChannel {
  final WebSocket _socket;
  final StreamController<String> _messages = StreamController<String>.broadcast();
  final Completer<void> _done = Completer<void>();

  _IoLiveWsChannel(this._socket) {
    _socket.listen(
      (data) {
        if (!_messages.isClosed && data is String) {
          _messages.add(data);
        }
      },
      onError: (_) {
        _completeDone();
      },
      onDone: _completeDone,
      cancelOnError: true,
    );
  }

  void _completeDone() {
    if (!_done.isCompleted) _done.complete();
    if (!_messages.isClosed) {
      unawaited(_messages.close());
    }
  }

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Future<void> get done => _done.future;

  @override
  void sendText(String payload) {
    if (_socket.readyState == WebSocket.open) {
      _socket.add(payload);
    }
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    try {
      await _socket.close(code, reason);
    } catch (_) {
    } finally {
      _completeDone();
    }
  }
}

Future<LiveWsChannel> connectLiveWsPlatform(Uri uri) async {
  final socket = await WebSocket.connect(uri.toString()).timeout(
    const Duration(seconds: 4),
  );
  return _IoLiveWsChannel(socket);
}
