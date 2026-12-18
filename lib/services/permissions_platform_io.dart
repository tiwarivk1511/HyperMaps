import 'dart:convert';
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

File? _resolvePermissionsStateFile() {
  if (isRunningInTest) return null;
  try {
    final sep = Platform.pathSeparator;
    if (Platform.isWindows) {
      final base = Platform.environment['LOCALAPPDATA'] ??
          Platform.environment['APPDATA'] ??
          Directory.systemTemp.path;
      return File('$base${sep}HyperMapsPro${sep}permissions_state.json');
    }
    if (Platform.isAndroid || Platform.isIOS) {
      final parent = Directory.systemTemp.parent.path;
      final base = parent.isNotEmpty ? parent : Directory.systemTemp.path;
      return File('$base${sep}hyper_maps_permissions.json');
    }
    final base = Platform.environment['XDG_CONFIG_HOME'] ??
        Platform.environment['HOME'] ??
        Directory.systemTemp.path;
    return File('$base$sep.hyper_maps_pro${sep}permissions_state.json');
  } catch (_) {
    return null;
  }
}

Future<Map<String, dynamic>?> loadPersistedPermissionsState() async {
  final file = _resolvePermissionsStateFile();
  if (file == null) return null;
  try {
    if (!await file.exists()) return null;
    final raw = await file.readAsString();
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
  final file = _resolvePermissionsStateFile();
  if (file == null) return;
  try {
    if (!await file.parent.exists()) {
      await file.parent.create(recursive: true);
    }
    await file.writeAsString(jsonEncode(state), flush: true);
  } catch (_) {
    // Ignore read-only / sandbox filesystem errors gracefully
  }
}

bool get isRunningInTest => Platform.environment.containsKey('FLUTTER_TEST');

bool get isWindowsDesktop => Platform.isWindows;

bool get isWebBrowser => false;
