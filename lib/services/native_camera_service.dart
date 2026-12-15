import 'package:flutter/services.dart';

/// Result of asking Android to open its full still-image camera app.
class NativeCameraResult {
  const NativeCameraResult.success({this.packageName})
    : launched = true,
      reason = null,
      message = null;

  const NativeCameraResult.failure({required this.reason, this.message})
    : launched = false,
      packageName = null;

  final bool launched;

  /// Package that Android resolved for the camera intent, when successful.
  final String? packageName;

  /// Machine-readable failure reason from the native side.
  final String? reason;

  /// Optional human-readable failure detail.
  final String? message;
}

enum NativeCameraPhotoStatus { ok, none, empty, permissionRequired, error }

/// The photo the native camera most recently wrote to the gallery.
class NativeCameraPhoto {
  const NativeCameraPhoto({required this.status, this.bytes, this.message});

  final NativeCameraPhotoStatus status;
  final Uint8List? bytes;
  final String? message;

  bool get hasBytes => bytes != null && bytes!.isNotEmpty;
}

/// Opens the phone's camera application through the Android
/// `MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA` intent, then finds the newest
/// photo it saved so the editor can open it automatically.
class NativeCameraService {
  const NativeCameraService();

  static const MethodChannel _channel = MethodChannel(
    'com.orbitvault.app/native-camera',
  );

  Future<NativeCameraResult> openStillImageCamera() async {
    try {
      final response = await _channel.invokeMapMethod<String, dynamic>(
        'openCamera',
      );
      if (response == null) {
        return const NativeCameraResult.failure(
          reason: 'empty_response',
          message: 'The camera app did not return a launch result.',
        );
      }

      if (response['launched'] == true) {
        final packageName = response['packageName'];
        return NativeCameraResult.success(
          packageName: packageName is String ? packageName : null,
        );
      }

      final reason = response['reason'];
      final message = response['message'];
      return NativeCameraResult.failure(
        reason: reason is String ? reason : 'launch_failed',
        message: message is String ? message : null,
      );
    } on MissingPluginException {
      return const NativeCameraResult.failure(
        reason: 'bridge_unavailable',
        message:
            'The native camera bridge is missing from this installed build. '
            'Fully rebuild and reinstall the app to enable it.',
      );
    } on PlatformException catch (error) {
      return NativeCameraResult.failure(
        reason: error.code,
        message: error.message,
      );
    }
  }

  /// Asks Android whether it can read media so the newest camera photo can be
  /// found automatically. Returns true when access is granted.
  Future<bool> ensureMediaPermission() async {
    try {
      final granted = await _channel.invokeMethod<bool>(
        'ensureMediaPermission',
      );
      return granted ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Returns the newest image added to the gallery since [since].
  ///
  /// [since] should be the moment the camera app was opened. The native side
  /// reads the image bytes so the editor can open without another picker step.
  Future<NativeCameraPhoto> latestCameraPhoto({required DateTime since}) async {
    try {
      final response = await _channel.invokeMapMethod<String, dynamic>(
        'latestPhoto',
        {'since': since.millisecondsSinceEpoch},
      );
      if (response == null) {
        return const NativeCameraPhoto(
          status: NativeCameraPhotoStatus.error,
          message: 'The new photo could not be found.',
        );
      }

      final data = response['data'];
      final bytes = data is Uint8List
          ? data
          : (data is List<int> ? Uint8List.fromList(data) : null);
      final message = response['message'];

      return switch (response['status']) {
        'ok' => NativeCameraPhoto(
          status: NativeCameraPhotoStatus.ok,
          bytes: bytes,
        ),
        'permission_required' => const NativeCameraPhoto(
          status: NativeCameraPhotoStatus.permissionRequired,
        ),
        'empty' => const NativeCameraPhoto(
          status: NativeCameraPhotoStatus.empty,
        ),
        'error' => NativeCameraPhoto(
          status: NativeCameraPhotoStatus.error,
          message: message is String ? message : null,
        ),
        _ => const NativeCameraPhoto(status: NativeCameraPhotoStatus.none),
      };
    } on MissingPluginException {
      return const NativeCameraPhoto(
        status: NativeCameraPhotoStatus.error,
        message:
            'The native camera bridge is missing from this installed build.',
      );
    } on PlatformException catch (error) {
      return NativeCameraPhoto(
        status: NativeCameraPhotoStatus.error,
        message: error.message,
      );
    }
  }
}
