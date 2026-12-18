import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

const String _webPermissionsStorageKey = 'hyper_maps_permissions_v1';

Future<String> checkWebNotificationPermission() async {
  try {
    return web.Notification.permission;
  } catch (_) {
    return 'unsupported';
  }
}

Future<String> requestWebNotificationPermission() async {
  try {
    final res = await web.Notification.requestPermission().toDart;
    return res.toDart;
  } catch (_) {
    return 'denied';
  }
}

Future<String> checkWebMicrophonePermission() async {
  try {
    final descriptor = {'name': 'microphone'}.jsify() as JSObject;
    final status = await web.window.navigator.permissions.query(descriptor).toDart;
    return status.state;
  } catch (_) {
    return 'prompt';
  }
}

Future<String> requestWebMicrophonePermission() async {
  try {
    final stream = await web.window.navigator.mediaDevices
        .getUserMedia(web.MediaStreamConstraints(audio: true.toJS))
        .toDart;
    for (final track in stream.getTracks().toDart) {
      track.stop();
    }
    return 'granted';
  } catch (_) {
    return 'denied';
  }
}

Future<bool> openWindowsPrivacySettings(String uri) async => false;

Future<Map<String, dynamic>?> loadPersistedPermissionsState() async {
  try {
    final raw = web.window.localStorage.getItem(_webPermissionsStorageKey);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    return null;
  } catch (_) {
    return null;
  }
}

Future<void> savePersistedPermissionsState(Map<String, dynamic> state) async {
  try {
    web.window.localStorage.setItem(_webPermissionsStorageKey, jsonEncode(state));
  } catch (_) {}
}

bool get isRunningInTest => false;

bool get isWindowsDesktop => false;

bool get isWebBrowser => true;
