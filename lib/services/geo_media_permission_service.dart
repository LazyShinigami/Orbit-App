import 'package:flutter/services.dart';

/// Runtime media permission bridge for the Geo-Scrapbook.
///
/// Android 13+ splits photo and video library access into separate
/// permissions, so both are requested together before an import. Android's
/// system photo picker can still show files when broad access is declined;
/// the caller offers Settings and a "choose anyway" path instead of blocking.
class GeoMediaPermissionService {
  const GeoMediaPermissionService();

  static const MethodChannel _channel = MethodChannel(
    'com.orbitvault.app/native-camera',
  );

  /// Asks the platform for photo/video access.
  ///
  /// Returns `true` when at least image, video or user-selected media access is
  /// granted. Non-Android platforms use the system picker's own prompt, so a
  /// missing native bridge is treated as available.
  Future<bool> ensureMediaAccess() async {
    try {
      final granted = await _channel.invokeMethod<bool>(
        'ensureGeoMediaPermission',
      );
      return granted ?? false;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      // `request_in_progress` or an unsupported runtime: let the picker run
      // and surface its own state.
      return true;
    }
  }

  /// Opens this app's system settings page so a blocked permission can be
  /// re-enabled. Safe to call on platforms without the native bridge.
  Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<bool>('openAppSettings');
    } on MissingPluginException {
      // No settings bridge on this platform.
    } on PlatformException {
      // The dialog copy still tells the user where to go.
    }
  }
}
