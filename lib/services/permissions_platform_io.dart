import 'dart:io';

Future<String> checkWebNotificationPermission() async => 'not_applicable';

Future<String> requestWebNotificationPermission() async => 'not_applicable';

Future<String> checkWebMicrophonePermission() async => 'not_applicable';

Future<String> requestWebMicrophonePermission() async => 'not_applicable';

Future<bool> openWindowsPrivacySettings(String uri) async {
  if (!Platform.isWindows) return false;
  try {
    final result = await Process.run('cmd', ['/c', 'start', '', uri]);
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}

bool get isRunningInTest => Platform.environment.containsKey('FLUTTER_TEST');

bool get isWindowsDesktop => Platform.isWindows;

bool get isWebBrowser => false;
