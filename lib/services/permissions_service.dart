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
  final Map<AppPermissionType, AppPermissionStatus> _statuses = {
    AppPermissionType.location: AppPermissionStatus.unknown,
    AppPermissionType.notifications: AppPermissionStatus.unknown,
    AppPermissionType.microphone: AppPermissionStatus.unknown,
    AppPermissionType.storageExport: AppPermissionStatus.unknown,
  };

  Map<AppPermissionType, AppPermissionStatus> get statuses =>
      Map.unmodifiable(_statuses);

  bool get isTestEnvironment => platform.isRunningInTest;
  bool get isWindows => platform.isWindowsDesktop;
  bool get isWeb => platform.isWebBrowser;

  bool get allPermissionsGranted =>
      _statuses.values.every((status) => status == AppPermissionStatus.granted);

  bool get hasLocationPermission =>
      _statuses[AppPermissionType.location] == AppPermissionStatus.granted;

  Future<Map<AppPermissionType, AppPermissionStatus>> checkAllPermissions() async {
    _statuses[AppPermissionType.location] = await _checkLocationStatus();

    if (platform.isWebBrowser) {
      final notifState = await platform.checkWebNotificationPermission();
      _statuses[AppPermissionType.notifications] = _mapWebState(notifState);

      final micState = await platform.checkWebMicrophonePermission();
      _statuses[AppPermissionType.microphone] = _mapWebState(micState);
    }

    return statuses;
  }

  Future<AppPermissionStatus> requestPermission(AppPermissionType type) async {
    switch (type) {
      case AppPermissionType.location:
        final status = await _requestLocationStatus();
        _statuses[type] = status;
        return status;

      case AppPermissionType.notifications:
        if (platform.isWebBrowser) {
          final res = await platform.requestWebNotificationPermission();
          final status = _mapWebState(res);
          _statuses[type] = status;
          return status;
        }
        _statuses[type] = AppPermissionStatus.granted;
        return AppPermissionStatus.granted;

      case AppPermissionType.microphone:
        if (platform.isWebBrowser) {
          final res = await platform.requestWebMicrophonePermission();
          final status = _mapWebState(res);
          _statuses[type] = status;
          return status;
        }
        _statuses[type] = AppPermissionStatus.granted;
        return AppPermissionStatus.granted;

      case AppPermissionType.storageExport:
        _statuses[type] = AppPermissionStatus.granted;
        return AppPermissionStatus.granted;
    }
  }

  Future<Map<AppPermissionType, AppPermissionStatus>> requestAllPermissions() async {
    for (final type in AppPermissionType.values) {
      await requestPermission(type);
    }
    return statuses;
  }

  void setPermissionStatusForTesting(
    AppPermissionType type,
    AppPermissionStatus status,
  ) {
    _statuses[type] = status;
  }

  Future<LatLng?> fetchCurrentGpsPosition() async {
    try {
      final status = await _checkLocationStatus();
      _statuses[AppPermissionType.location] = status;
      if (!status.isGranted) return null;

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      return LatLng(position.latitude, position.longitude);
    } catch (_) {
      return null;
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
