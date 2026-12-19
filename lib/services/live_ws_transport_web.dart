import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'live_ws_transport.dart';

class _WebLiveWsChannel implements LiveWsChannel {
  final web.WebSocket _socket;
  final StreamController<String> _messages = StreamController<String>.broadcast();
  final Completer<void> _done = Completer<void>();
  late final StreamSubscription<web.MessageEvent> _msgSub;
  late final StreamSubscription<web.CloseEvent> _closeSub;
  late final StreamSubscription<web.Event> _errSub;

  _WebLiveWsChannel(this._socket) {
    _msgSub = _socket.onMessage.listen((event) {
      final raw = event.data;
      if (!_messages.isClosed && raw.isA<JSString>()) {
        _messages.add((raw as JSString).toDart);
      }
    });
    _closeSub = _socket.onClose.listen((_) => _completeDone());
    _errSub = _socket.onError.listen((_) => _completeDone());
  }

  void _completeDone() {
    if (!_done.isCompleted) _done.complete();
    unawaited(_msgSub.cancel());
    unawaited(_closeSub.cancel());
    unawaited(_errSub.cancel());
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
    if (_socket.readyState == web.WebSocket.OPEN) {
      _socket.send(payload.toJS);
    }
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    try {
      _socket.close(code ?? 1000, reason ?? 'client_closed');
    } catch (_) {
    } finally {
      _completeDone();
    }
  }
}

Future<LiveWsChannel> connectLiveWsPlatform(Uri uri) async {
  final socket = web.WebSocket(uri.toString());
  final openCompleter = Completer<void>();
  late StreamSubscription<web.Event> openSub;
  late StreamSubscription<web.Event> errSub;
  openSub = socket.onOpen.listen((_) {
    if (!openCompleter.isCompleted) openCompleter.complete();
    unawaited(openSub.cancel());
    unawaited(errSub.cancel());
  });
  errSub = socket.onError.listen((_) {
    if (!openCompleter.isCompleted) {
      openCompleter.completeError(StateError('WebSocket connection error'));
    }
    unawaited(openSub.cancel());
    unawaited(errSub.cancel());
  });
  await openCompleter.future.timeout(const Duration(seconds: 4));
  return _WebLiveWsChannel(socket);
}
