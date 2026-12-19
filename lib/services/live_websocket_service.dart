import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'live_ws_transport.dart';
import 'spatial_poi_pipeline_service.dart';
import 'live_ws_transport_stub.dart'
    if (dart.library.io) 'live_ws_transport_io.dart'
    if (dart.library.js_interop) 'live_ws_transport_web.dart';

enum LiveWsConnectionState {
  disconnected,
  connecting,
  connected,
  standby,
}

enum LiveWsEventType {
  connectionChanged,
  pong,
  viewportSubscribed,
  signalSync,
  hazardBroadcast,
  trafficDelta,
  transitUpdate,
}

class LiveWsEvent {
  final LiveWsEventType type;
  final Map<String, dynamic> payload;
  final int serverEpochSec;
  final int? latencyMs;

  const LiveWsEvent({
    required this.type,
    required this.payload,
    required this.serverEpochSec,
    this.latencyMs,
  });
}

/// Cross-platform bidirectional WebSocket client for real-time HyperMaps telemetry,
/// signal epoch synchronization, live traffic deltas, and crowd-sourced hazards.
class LiveWebSocketService {
  static const String defaultEndpointUrl = String.fromEnvironment(
    'HYPERMAPS_WS_URL',
    defaultValue: 'ws://127.0.0.1:8000/ws/live',
  );

  final String endpointUrl;
  final LiveWsConnector _connector;
  final int maxOfflineRetries;

  final StreamController<LiveWsEvent> _eventsController =
      StreamController<LiveWsEvent>.broadcast();

  LiveWsChannel? _channel;
  StreamSubscription<String>? _messageSub;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;

  LiveWsConnectionState _state = LiveWsConnectionState.disconnected;
  LiveWsConnectionState get state => _state;

  int? _latencyMs;
  int? get latencyMs => _latencyMs;

  int _messageCount = 0;
  int get messageCount => _messageCount;

  int _reconnectAttempt = 0;
  bool _hasConnectedOnce = false;
  bool _disposed = false;
  int? _lastPingSentMs;
  Map<String, dynamic>? _lastViewportPayload;

  Stream<LiveWsEvent> get events => _eventsController.stream;

  LiveWebSocketService({
    this.endpointUrl = defaultEndpointUrl,
    LiveWsConnector? connector,
    this.maxOfflineRetries = 1,
  }) : _connector = connector ?? connectLiveWsPlatform;

  Future<void> connect() async {
    if (_disposed ||
        _state == LiveWsConnectionState.connecting ||
        _state == LiveWsConnectionState.connected) {
      return;
    }

    _reconnectTimer?.cancel();
    _setState(LiveWsConnectionState.connecting);

    try {
      final uri = Uri.parse(endpointUrl);
      final channel = await _connector(uri);
      if (_disposed) {
        await channel.close();
        return;
      }

      _channel = channel;
      _hasConnectedOnce = true;
      _reconnectAttempt = 0;
      _setState(LiveWsConnectionState.connected);

      _messageSub = channel.messages.listen(
        _handleRawMessage,
        onError: (_) => _handleDisconnect(),
        onDone: _handleDisconnect,
        cancelOnError: true,
      );

      unawaited(
        channel.done.then((_) => _handleDisconnect()).catchError((_) => _handleDisconnect()),
      );

      _startHeartbeat();
      if (_lastViewportPayload != null) {
        _sendJson(_lastViewportPayload!);
      }
      sendPing();
    } catch (_) {
      if (_disposed) return;
      _scheduleReconnect();
    }
  }

  Future<void> reconnectNow() async {
    if (_disposed) return;
    _reconnectAttempt = 0;
    await _closeChannelOnly();
    await connect();
  }

  void sendPing() {
    if (_disposed || _state != LiveWsConnectionState.connected) return;
    _lastPingSentMs = DateTime.now().millisecondsSinceEpoch;
    _sendJson({
      'type': 'ping',
      'ts': _lastPingSentMs,
    });
  }

  void subscribeViewport({
    required double lat,
    required double lng,
    required double zoom,
    SpatialBounds? bounds,
    List<String> signalIds = const [],
  }) {
    final payload = <String, dynamic>{
      'type': 'subscribe_viewport',
      'lat': double.parse(lat.toStringAsFixed(5)),
      'lng': double.parse(lng.toStringAsFixed(5)),
      'zoom': double.parse(zoom.toStringAsFixed(2)),
      if (bounds != null)
        'bounds': {
          'sw_lat': bounds.swLat,
          'sw_lng': bounds.swLng,
          'ne_lat': bounds.neLat,
          'ne_lng': bounds.neLng,
        },
      if (signalIds.isNotEmpty) 'signal_ids': signalIds.take(60).toList(),
    };
    _lastViewportPayload = payload;
    _sendJson(payload);
  }

  void sendTelemetry({
    required double lat,
    required double lng,
    required double speedKmH,
    required double heading,
    String? routeId,
  }) {
    final payload = <String, dynamic>{
      'type': 'telemetry',
      'lat': double.parse(lat.toStringAsFixed(5)),
      'lng': double.parse(lng.toStringAsFixed(5)),
      'speed_kmh': double.parse(speedKmH.toStringAsFixed(1)),
      'heading': double.parse(heading.toStringAsFixed(1)),
    };
    if (routeId != null) {
      payload['route_id'] = routeId;
    }
    _sendJson(payload);
  }

  void requestSignalSync(List<String> signalIds) {
    if (signalIds.isEmpty) return;
    _sendJson({
      'type': 'signal_sync',
      'signal_ids': signalIds.take(80).toList(),
    });
  }

  void sendHazardReport({
    required String id,
    required String kind,
    required double lat,
    required double lng,
    required String title,
    required String description,
  }) {
    _sendJson({
      'type': 'hazard_report',
      'id': id,
      'kind': kind,
      'lat': lat,
      'lng': lng,
      'title': title,
      'description': description,
    });
  }

  void _sendJson(Map<String, dynamic> data) {
    if (_disposed || _state != LiveWsConnectionState.connected || _channel == null) {
      return;
    }
    try {
      _channel!.sendText(jsonEncode(data));
    } catch (_) {}
  }

  void _handleRawMessage(String raw) {
    if (_disposed) return;
    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (decoded is! Map<String, dynamic>) return;

    _messageCount++;
    final typeStr = (decoded['type'] ?? '').toString().toLowerCase();
    final serverEpoch = (decoded['server_epoch'] as num?)?.toInt() ??
        (DateTime.now().millisecondsSinceEpoch ~/ 1000);

    LiveWsEventType eventType;
    switch (typeStr) {
      case 'pong':
        final ts = (decoded['ts'] as num?)?.toInt() ?? _lastPingSentMs;
        if (ts != null) {
          _latencyMs = max(1, DateTime.now().millisecondsSinceEpoch - ts);
        }
        eventType = LiveWsEventType.pong;
        break;
      case 'viewport_subscribed':
        eventType = LiveWsEventType.viewportSubscribed;
        break;
      case 'signal_sync':
        eventType = LiveWsEventType.signalSync;
        break;
      case 'hazard_broadcast':
        eventType = LiveWsEventType.hazardBroadcast;
        break;
      case 'traffic_delta':
        eventType = LiveWsEventType.trafficDelta;
        break;
      case 'transit_update':
        eventType = LiveWsEventType.transitUpdate;
        break;
      default:
        eventType = LiveWsEventType.connectionChanged;
        break;
    }

    if (!_eventsController.isClosed) {
      _eventsController.add(
        LiveWsEvent(
          type: eventType,
          payload: decoded,
          serverEpochSec: serverEpoch,
          latencyMs: _latencyMs,
        ),
      );
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      sendPing();
    });
  }

  void _handleDisconnect() {
    if (_disposed) return;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    if (_channel != null) {
      _channel = null;
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _heartbeatTimer?.cancel();
    if (!_hasConnectedOnce && _reconnectAttempt >= maxOfflineRetries) {
      _setState(LiveWsConnectionState.standby);
      return;
    }
    _reconnectAttempt++;
    final backoffSec = min(30, 2 * pow(2, min(4, _reconnectAttempt - 1)).toInt());
    _setState(LiveWsConnectionState.standby);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: backoffSec), () {
      if (!_disposed) {
        unawaited(connect());
      }
    });
  }

  void _setState(LiveWsConnectionState next) {
    if (_state == next) return;
    _state = next;
    if (!_eventsController.isClosed) {
      _eventsController.add(
        LiveWsEvent(
          type: LiveWsEventType.connectionChanged,
          payload: {'state': next.name},
          serverEpochSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
          latencyMs: _latencyMs,
        ),
      );
    }
  }

  Future<void> _closeChannelOnly() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    await _messageSub?.cancel();
    _messageSub = null;
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      await ch.close(1000, 'reconnect');
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _closeChannelOnly();
    _state = LiveWsConnectionState.disconnected;
    if (!_eventsController.isClosed) {
      await _eventsController.close();
    }
  }
}
