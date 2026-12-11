import 'dart:js_interop';
import 'package:web/web.dart' as web;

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

bool get isRunningInTest => false;

bool get isWindowsDesktop => false;

bool get isWebBrowser => true;
