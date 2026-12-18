Future<String> checkWebNotificationPermission() async => 'not_applicable';

Future<String> requestWebNotificationPermission() async => 'not_applicable';

Future<String> checkWebMicrophonePermission() async => 'not_applicable';

Future<String> requestWebMicrophonePermission() async => 'not_applicable';

Future<bool> openWindowsPrivacySettings(String uri) async => false;

Future<Map<String, dynamic>?> loadPersistedPermissionsState() async => null;

Future<void> savePersistedPermissionsState(Map<String, dynamic> state) async {}

bool get isRunningInTest => false;

bool get isWindowsDesktop => false;

bool get isWebBrowser => false;
