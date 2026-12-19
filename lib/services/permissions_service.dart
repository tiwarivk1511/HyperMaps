import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'permissions_platform_stub.dart'
    if (dart.library.js_interop) 'permissions_platform_web.dart'
    if (dart.library.io) 'permissions_platform_io.dart' as platform;

enum AppPermissionType {
  location,
  notifications,
  microphone,
  storageExport,
}

enum AppPermissionStatus {
  unknown,
  granted,
  denied,
  permanentlyDenied,
  serviceDisabled,
}

extension AppPermissionTypeMeta on AppPermissionType {
  String get title {
    switch (this) {
      case AppPermissionType.location:
        return 'Precise Location (GPS)';
      case AppPermissionType.notifications:
        return 'Signal & Speed Alerts';
      case AppPermissionType.microphone:
        return 'Microphone (AI Voice)';
      case AppPermissionType.storageExport:
        return 'GeoJSON & Offline Cache';
    }
  }

  String get description {
    switch (this) {
      case AppPermissionType.location:
        return 'Centers map on your live GPS coordinates & loads nearby traffic signals.';
      case AppPermissionType.notifications:
        return 'Delivers real-time green wave, red-light countdown & speed camera alerts.';
      case AppPermissionType.microphone:
        return 'Enables hands-free voice commands & AI Co-Pilot navigation queries.';
      case AppPermissionType.storageExport:
        return 'Saves route GeoJSON exports, custom places & local map telemetry.';
    }
  }

  IconData get icon {
    switch (this) {
      case AppPermissionType.location:
        return Icons.my_location_rounded;
      case AppPermissionType.notifications:
        return Icons.notifications_active_rounded;
      case AppPermissionType.microphone:
        return Icons.mic_rounded;
      case AppPermissionType.storageExport:
        return Icons.folder_copy_rounded;
    }
  }

  bool get isRequired => this == AppPermissionType.location;
}

extension AppPermissionStatusMeta on AppPermissionStatus {
  bool get isGranted => this == AppPermissionStatus.granted;

  String get label {
    switch (this) {
      case AppPermissionStatus.unknown:
        return 'Not Requested';
      case AppPermissionStatus.granted:
        return 'Allowed';
      case AppPermissionStatus.denied:
        return 'Denied';
      case AppPermissionStatus.permanentlyDenied:
        return 'Blocked in Settings';
      case AppPermissionStatus.serviceDisabled:
        return 'GPS Turned Off';
    }
  }
}

class PermissionsService {
  final Future<Map<String, dynamic>?> Function()? _loadStore;
  final Future<void> Function(Map<String, dynamic>)? _saveStore;

  PermissionsService({
    Future<Map<String, dynamic>?> Function()? loadStore,
    Future<void> Function(Map<String, dynamic>)? saveStore,
  })  : _loadStore = loadStore,
        _saveStore = saveStore;

  final Map<AppPermissionType, AppPermissionStatus> _statuses = {
    AppPermissionType.location: AppPermissionStatus.unknown,
    AppPermissionType.notifications: AppPermissionStatus.unknown,
    AppPermissionType.microphone: AppPermissionStatus.unknown,
    AppPermissionType.storageExport: AppPermissionStatus.unknown,
  };

  bool _hasPromptedOnce = false;
  bool _restoredFromStore = false;

  bool get hasPromptedOnce => _hasPromptedOnce;

  Map<AppPermissionType, AppPermissionStatus> get statuses =>
      Map.unmodifiable(_statuses);

  bool get isTestEnvironment => platform.isRunningInTest;
  bool get isWindows => platform.isWindowsDesktop;
  bool get isWeb => platform.isWebBrowser;

  bool get allPermissionsGranted =>
      _statuses.values.every((status) => status == AppPermissionStatus.granted);

  bool get hasLocationPermission =>
      _statuses[AppPermissionType.location] == AppPermissionStatus.granted;

  Future<void> _restorePersistedState() async {
    if (_restoredFromStore) return;
    _restoredFromStore = true;
    try {
      final data = await (_loadStore?.call() ?? platform.loadPersistedPermissionsState());
      if (data == null) return;
      _hasPromptedOnce = data['hasPromptedOnce'] == true;
      final rawStatuses = data['statuses'];
      if (rawStatuses is Map) {
        for (final type in AppPermissionType.values) {
          final rawVal = rawStatuses[type.name]?.toString();
          if (rawVal == null) continue;
          final parsed = AppPermissionStatus.values.where((s) => s.name == rawVal).firstOrNull;
          if (parsed != null && parsed != AppPermissionStatus.unknown) {
            _statuses[type] = parsed;
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _persistState() async {
    try {
      final payload = <String, dynamic>{
        'hasPromptedOnce': _hasPromptedOnce,
        'statuses': {
          for (final entry in _statuses.entries) entry.key.name: entry.value.name,
        },
      };
      if (_saveStore != null) {
        await _saveStore(payload);
      } else {
        await platform.savePersistedPermissionsState(payload);
      }
    } catch (_) {}
  }

  Future<void> markPromptedOnce() async {
    _hasPromptedOnce = true;
    await _restorePersistedState();
    _hasPromptedOnce = true;
    await _persistState();
  }

  Future<Map<AppPermissionType, AppPermissionStatus>> checkAllPermissions() async {
    await _restorePersistedState();
    _statuses[AppPermissionType.location] = await _checkLocationStatus();

    if (platform.isWebBrowser) {
      final notifState = await platform.checkWebNotificationPermission();
      final mappedNotif = _mapWebState(notifState);
      if (mappedNotif != AppPermissionStatus.unknown) {
        _statuses[AppPermissionType.notifications] = mappedNotif;
      }

      final micState = await platform.checkWebMicrophonePermission();
      final mappedMic = _mapWebState(micState);
      if (mappedMic != AppPermissionStatus.unknown) {
        _statuses[AppPermissionType.microphone] = mappedMic;
      }
    }

    return statuses;
  }

  Future<AppPermissionStatus> requestPermission(AppPermissionType type) async {
    await _restorePersistedState();
    late final AppPermissionStatus status;
    switch (type) {
      case AppPermissionType.location:
        status = await _requestLocationStatus();
        break;

      case AppPermissionType.notifications:
        if (platform.isWebBrowser) {
          final res = await platform.requestWebNotificationPermission();
          status = _mapWebState(res);
        } else {
          status = AppPermissionStatus.granted;
        }
        break;

      case AppPermissionType.microphone:
        if (platform.isWebBrowser) {
          final res = await platform.requestWebMicrophonePermission();
          status = _mapWebState(res);
        } else {
          status = AppPermissionStatus.granted;
        }
        break;

      case AppPermissionType.storageExport:
        status = AppPermissionStatus.granted;
        break;
    }
    _statuses[type] = status;
    _hasPromptedOnce = true;
    await _persistState();
    return status;
  }

  Future<Map<AppPermissionType, AppPermissionStatus>> requestAllPermissions() async {
    for (final type in AppPermissionType.values) {
      await requestPermission(type);
    }
    _hasPromptedOnce = true;
    await _persistState();
    return statuses;
  }

  void setPermissionStatusForTesting(
    AppPermissionType type,
    AppPermissionStatus status,
  ) {
    _statuses[type] = status;
  }

  Future<LatLng?> fetchCurrentGpsPosition() async {
    if (isTestEnvironment) return null;
    try {
      final status = await _checkLocationStatus();
      _statuses[AppPermissionType.location] = status;
      if (!status.isGranted) return null;

      try {
        final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            timeLimit: Duration(seconds: 8),
          ),
        );
        return LatLng(position.latitude, position.longitude);
      } catch (_) {
        if (!isWeb) {
          final lastKnown = await Geolocator.getLastKnownPosition();
          if (lastKnown != null) {
            return LatLng(lastKnown.latitude, lastKnown.longitude);
          }
        }
        return null;
      }
    } catch (_) {
      return null;
    }
  }

  Stream<Position> watchPositionStream() {
    if (platform.isWindowsDesktop) {
      // Avoid geolocator_windows' PositionChanged WinRT event channel, which emits
      // on a non-platform thread and logs shell.cc(1197) errors in Flutter desktop.
      // Polling getCurrentPosition() uses WinRT co_await on the apartment UI thread.
      late StreamController<Position> controller;
      Timer? timer;
      bool inFlight = false;
      bool cancelled = false;

      Future<void> pollOnce() async {
        if (cancelled || inFlight || isTestEnvironment) return;
        inFlight = true;
        try {
          final position = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              timeLimit: Duration(seconds: 6),
            ),
          );
          if (!cancelled && !controller.isClosed) {
            controller.add(position);
          }
        } catch (_) {
          // Transient timeout/offline location fix; next poll retries quietly.
        } finally {
          inFlight = false;
        }
      }

      controller = StreamController<Position>(
        onListen: () {
          pollOnce();
          timer = Timer.periodic(
            const Duration(milliseconds: 1500),
            (_) => pollOnce(),
          );
        },
        onCancel: () {
          cancelled = true;
          timer?.cancel();
          timer = null;
        },
      );
      return controller.stream;
    }

    try {
      return Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 0,
        ),
      );
    } catch (_) {
      return const Stream<Position>.empty();
    }
  }

  Future<bool> openSystemSettingsFor(AppPermissionType type) async {
    if (platform.isWindowsDesktop) {
      final uri = switch (type) {
        AppPermissionType.location => 'ms-settings:privacy-location',
        AppPermissionType.microphone => 'ms-settings:privacy-microphone',
        AppPermissionType.notifications => 'ms-settings:notifications',
        AppPermissionType.storageExport => 'ms-settings:privacy-broadfilesystemaccess',
      };
      return platform.openWindowsPrivacySettings(uri);
    }

    try {
      if (type == AppPermissionType.location) {
        return await Geolocator.openLocationSettings();
      }
      return await Geolocator.openAppSettings();
    } catch (_) {
      return false;
    }
  }

  Future<AppPermissionStatus> _checkLocationStatus() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return AppPermissionStatus.serviceDisabled;
      }
      final perm = await Geolocator.checkPermission();
      return _mapGeolocatorPermission(perm);
    } catch (_) {
      return _statuses[AppPermissionType.location] ?? AppPermissionStatus.unknown;
    }
  }

  Future<AppPermissionStatus> _requestLocationStatus() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return AppPermissionStatus.serviceDisabled;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      return _mapGeolocatorPermission(perm);
    } catch (_) {
      return AppPermissionStatus.denied;
    }
  }

  AppPermissionStatus _mapGeolocatorPermission(LocationPermission perm) {
    switch (perm) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        return AppPermissionStatus.granted;
      case LocationPermission.deniedForever:
        return AppPermissionStatus.permanentlyDenied;
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        return AppPermissionStatus.denied;
    }
  }

  AppPermissionStatus _mapWebState(String webState) {
    switch (webState.toLowerCase()) {
      case 'granted':
        return AppPermissionStatus.granted;
      case 'denied':
        return AppPermissionStatus.permanentlyDenied;
      case 'default':
      case 'prompt':
      default:
        return AppPermissionStatus.unknown;
    }
  }
}
