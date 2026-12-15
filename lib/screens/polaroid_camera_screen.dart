import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/native_camera_service.dart';
import '../services/polaroid_camera_service.dart';
import '../theme/app_theme.dart';
import 'polaroid_editor_screen.dart';

enum _CameraPermissionState { granted, denied, permanentlyDenied, unavailable }

/// Opens the phone's full camera app on Android, then automatically loads the
/// newest captured photo into the Polaroid editor.
class PolaroidCameraScreen extends StatefulWidget {
  const PolaroidCameraScreen({super.key});

  @override
  State<PolaroidCameraScreen> createState() => _PolaroidCameraScreenState();
}

class _PolaroidCameraScreenState extends State<PolaroidCameraScreen>
    with WidgetsBindingObserver {
  static const _cameraPermissionChannel = MethodChannel(
    'com.orbitvault.app/camera-permission',
  );

  /// Remembers that the external camera is open so the newest shot can still be
  /// imported if Android kills and recreates the app while the camera is in the
  /// foreground.
  static const _pendingCaptureKey = 'orbit_snaps_pending_capture_at_v1';
  static const _pendingCaptureMaxAge = Duration(minutes: 30);

  final PolaroidCameraService _polaroid = const PolaroidCameraService();
  final NativeCameraService _nativeCamera = const NativeCameraService();
  final ImagePicker _picker = ImagePicker();

  bool _busy = false;
  bool _permissionPermanentlyDenied = false;
  bool _waitingForSettings = false;
  bool _cameraExpectingReturn = false;
  bool _cameraReturned = false;
  bool _loadingCapture = false;
  DateTime? _cameraLaunchTime;
  String _busyLabel = 'Opening your camera…';
  Uint8List? _lastPolaroid;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_restorePendingCapture());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;

    if (_waitingForSettings) {
      setState(() {
        _waitingForSettings = false;
        _permissionPermanentlyDenied = false;
        _error = null;
      });
    }

    if (_cameraExpectingReturn) {
      setState(() {
        _cameraExpectingReturn = false;
        _cameraReturned = true;
      });
      unawaited(_loadRecentCapture());
    }
  }

  /// When the app is recreated after being killed behind the camera, resume the
  /// pending capture instead of silently losing the shot the user just took.
  Future<void> _restorePendingCapture() async {
    await _recoverLostPhoto();
    if (!mounted) return;

    final millis = await _readPendingCapture();
    if (!mounted || millis == null) return;
    final launchedAt = DateTime.fromMillisecondsSinceEpoch(millis);
    if (DateTime.now().difference(launchedAt) > _pendingCaptureMaxAge) {
      await _clearPendingCapture();
      return;
    }

    setState(() {
      _cameraLaunchTime = launchedAt;
      _cameraReturned = true;
      _cameraExpectingReturn = false;
    });
    await _loadRecentCapture();
  }

  Future<int?> _readPendingCapture() async {
    try {
      return await SharedPreferencesAsync().getInt(_pendingCaptureKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> _savePendingCapture(DateTime launchedAt) async {
    try {
      await SharedPreferencesAsync().setInt(
        _pendingCaptureKey,
        launchedAt.millisecondsSinceEpoch,
      );
    } catch (_) {
      // The in-memory timestamp still covers the normal return path.
    }
  }

  Future<void> _clearPendingCapture() async {
    try {
      await SharedPreferencesAsync().remove(_pendingCaptureKey);
    } catch (_) {
      // Nothing else to do; stale entries expire after thirty minutes.
    }
  }

  Future<_CameraPermissionState> _ensureCameraPermission() async {
    // Used only by the non-Android image_picker camera path. Android launches
    // the full camera app, which manages its own permission.
    if (defaultTargetPlatform != TargetPlatform.android) {
      return _CameraPermissionState.granted;
    }

    try {
      final status = await _cameraPermissionChannel.invokeMethod<String>(
        'ensurePermission',
      );
      return switch (status) {
        'granted' => _CameraPermissionState.granted,
        'permanentlyDenied' => _CameraPermissionState.permanentlyDenied,
        'denied' => _CameraPermissionState.denied,
        _ => _CameraPermissionState.unavailable,
      };
    } on MissingPluginException {
      return _CameraPermissionState.unavailable;
    } on PlatformException {
      return _CameraPermissionState.unavailable;
    }
  }

  Future<void> _openCamera() async {
    if (_busy || _cameraExpectingReturn) return;
    if (defaultTargetPlatform == TargetPlatform.android) {
      await _launchAndroidCamera();
    } else {
      // iOS keeps its existing image_picker camera behaviour.
      await _openPickerCamera();
    }
  }

  /// Opens Android's full camera app with the documented still-image intent.
  /// The launch time is kept so the newest photo can be found and opened
  /// automatically when the user returns.
  Future<void> _launchAndroidCamera() async {
    final launchedAt = DateTime.now();
    await _savePendingCapture(launchedAt);
    if (!mounted) return;
    setState(() {
      _busy = true;
      _busyLabel = 'Opening your camera…';
      _error = null;
      _cameraExpectingReturn = true;
      _cameraReturned = false;
      _cameraLaunchTime = launchedAt;
    });

    try {
      final result = await _nativeCamera.openStillImageCamera();
      if (!mounted) return;
      if (!result.launched) {
        await _clearPendingCapture();
        if (result.reason == 'bridge_unavailable') {
          // The Dart code can be hot-reloaded, but native Kotlin cannot. When
          // the installed build predates the camera bridge, fall back to the
          // standard camera so the button still works, and tell the user how
          // to get the full camera app back.
          setState(() {
            _cameraExpectingReturn = false;
            _busy = false;
            _cameraLaunchTime = null;
          });
          _showMessage(
            'This installed build is missing the native camera bridge. '
            'Opened the standard camera instead — fully rebuild and reinstall '
            'the app to use your phone\'s camera app.',
          );
          await _openPickerCamera();
          return;
        }
        setState(() {
          _cameraExpectingReturn = false;
          _cameraLaunchTime = null;
          _error = _nativeCameraMessage(result);
        });
      }
    } catch (_) {
      await _clearPendingCapture();
      if (!mounted) return;
      setState(() {
        _cameraExpectingReturn = false;
        _cameraLaunchTime = null;
        _error = 'The camera app could not be opened. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// After the camera closes, find the newest photo it saved and open it in the
  /// editor. Camera apps can keep processing a shot (HDR, night mode) after the
  /// shutter tap, so this keeps checking for several seconds before offering a
  /// manual retry.
  Future<void> _loadRecentCapture() async {
    final since = _cameraLaunchTime;
    if (since == null ||
        !mounted ||
        _loadingCapture ||
        _cameraExpectingReturn) {
      return;
    }

    setState(() {
      _loadingCapture = true;
      _busy = true;
      _busyLabel = 'Loading your photo…';
      _error = null;
    });

    var askedForPermission = false;
    try {
      Uint8List? captured;
      for (var attempt = 0; attempt <= _captureRetryDelays.length; attempt++) {
        var photo = await _nativeCamera.latestCameraPhoto(since: since);
        if (!mounted) return;

        if (photo.status == NativeCameraPhotoStatus.permissionRequired) {
          if (askedForPermission) break;
          askedForPermission = true;
          final granted = await _nativeCamera.ensureMediaPermission();
          if (!mounted) return;
          if (!granted) {
            _showMessage(
              'Allow photo access to load the shot automatically, or choose '
              'it from the gallery.',
            );
            return;
          }
          photo = await _nativeCamera.latestCameraPhoto(since: since);
          if (!mounted) return;
        }

        if (photo.hasBytes) {
          captured = photo.bytes;
          break;
        }

        if (photo.status == NativeCameraPhotoStatus.error) {
          _showMessage(
            photo.message ??
                'The new photo could not be loaded. Choose it from the gallery.',
          );
          return;
        }

        if (attempt < _captureRetryDelays.length) {
          setState(() {
            _busyLabel = attempt < 4
                ? 'Loading your photo…'
                : 'Waiting for your camera to save the shot…';
          });
          await Future<void>.delayed(
            Duration(milliseconds: _captureRetryDelays[attempt]),
          );
        }
      }

      if (!mounted) return;
      if (captured != null && captured.isNotEmpty) {
        await _clearPendingCapture();
        if (!mounted) return;
        setState(() {
          _cameraReturned = false;
          _cameraLaunchTime = null;
        });
        await _openEditor(captured);
        return;
      }

      _showMessage(
        'No new photo was found yet. It may still be saving — tap LOAD NEWEST '
        'SHOT to try again, or choose it from the gallery.',
      );
    } catch (_) {
      if (mounted) {
        _showMessage(
          'The new photo could not be loaded. Choose it from the gallery.',
        );
      }
    } finally {
      await _clearPendingCapture();
      if (mounted) {
        setState(() {
          _loadingCapture = false;
          _busy = false;
          _cameraReturned = false;
        });
      }
    }
  }

  static const _captureRetryDelays = <int>[
    400,
    400,
    600,
    600,
    800,
    800,
    1000,
    1000,
    1200,
    1200,
    1500,
    1500,
    2000,
    2000,
  ];

  Future<void> _openPickerCamera() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyLabel = 'Opening your camera…';
      _error = null;
    });

    Uint8List? bytes;
    try {
      final permission = await _ensureCameraPermission();
      if (!mounted) return;
      if (permission == _CameraPermissionState.denied ||
          permission == _CameraPermissionState.permanentlyDenied) {
        final blocked = permission == _CameraPermissionState.permanentlyDenied;
        setState(() {
          _permissionPermanentlyDenied = blocked;
          _error = blocked
              ? 'Camera access is turned off for Orbit. Enable it in your phone settings, then come back.'
              : 'Camera access is needed to open your camera app.';
        });
        return;
      }

      final shot = await _picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
      );
      if (shot == null || !mounted) return;
      bytes = await shot.readAsBytes();
    } on PlatformException catch (error) {
      if (mounted) _showMessage(_pickerMessage(error));
      return;
    } catch (_) {
      if (mounted) {
        _showMessage('Your camera could not be opened. Please try again.');
      }
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }

    await _openEditor(bytes);
  }

  /// Separately choose a photo that the native camera already saved.
  Future<void> _pickFromGallery() async {
    if (_busy || _cameraExpectingReturn) return;
    await _clearPendingCapture();
    setState(() {
      _busy = true;
      _busyLabel = 'Opening your gallery…';
      _cameraReturned = false;
      _cameraLaunchTime = null;
    });

    Uint8List? bytes;
    try {
      final shot = await _picker.pickImage(source: ImageSource.gallery);
      if (shot == null || !mounted) return;
      bytes = await shot.readAsBytes();
    } on PlatformException catch (error) {
      if (mounted) _showMessage(_pickerMessage(error));
      return;
    } catch (_) {
      if (mounted) {
        _showMessage('Your gallery could not be opened. Please try again.');
      }
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }

    await _openEditor(bytes);
  }

  Future<void> _openEditor(Uint8List source) async {
    try {
      final prepared = _polaroid.preparePhoto(source);
      if (!mounted) return;
      final saved = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(
          builder: (_) => PolaroidEditorScreen(photo: prepared),
        ),
      );
      if (!mounted || saved == null) return;
      setState(() => _lastPolaroid = saved);
      _showMessage('Snap saved to your gallery.');
    } on PolaroidException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('That photo could not be opened. Please try again.');
    }
  }

  /// Keeps photos safe if iOS kills the app while image_picker's camera is
  /// open. Android's full-camera path finds the shot through MediaStore.
  Future<void> _recoverLostPhoto() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final lost = await _picker.retrieveLostData();
      if (lost.isEmpty || !mounted) return;
      final file = lost.file;
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      await _openEditor(bytes);
    } catch (_) {
      // Nothing was lost; the normal camera flow still works.
    }
  }

  Future<void> _handlePermissionAction() async {
    if (_permissionPermanentlyDenied) {
      _waitingForSettings = true;
      try {
        final opened = await _cameraPermissionChannel.invokeMethod<bool>(
          'openSettings',
        );
        if (opened == false && mounted) {
          _waitingForSettings = false;
          _showMessage(
            'Could not open settings. Enable camera access from your phone settings.',
          );
        }
      } on MissingPluginException {
        _waitingForSettings = false;
        _showMessage(
          'Could not open settings. Enable camera access from your phone settings.',
        );
      } on PlatformException {
        _waitingForSettings = false;
        _showMessage(
          'Could not open settings. Enable camera access from your phone settings.',
        );
      }
      return;
    }
    await _openCamera();
  }

  String _nativeCameraMessage(NativeCameraResult result) {
    switch (result.reason) {
      case 'no_handler':
        return 'No installed camera app handles Android\'s full still-image camera intent.';
      case 'activity_not_found':
        return 'The camera app could not be found on this device.';
      case 'security_exception':
        return result.message ??
            'The camera app could not be opened because of a security restriction.';
      case 'bridge_unavailable':
        return 'The native camera bridge is missing from this installed build. '
            'Fully rebuild and reinstall the app to enable it.';
      default:
        return result.message ??
            'The camera app could not be opened. Please try again.';
    }
  }

  String _pickerMessage(PlatformException error) {
    switch (error.code) {
      case 'camera_access_denied':
      case 'camera_access_restricted':
        return 'Camera access is needed to open your camera app. Allow it in your phone settings and try again.';
      case 'photo_access_denied':
      case 'photo_access_restricted':
        return 'Photo access is needed to choose a picture. Allow it in your phone settings and try again.';
      case 'no_available_camera':
        return 'No camera was found on this device.';
      default:
        return 'Your camera could not be opened. Please try again.';
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: AppTheme.ink,
        title: const Text(
          'SNAPS CAMERA',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        top: false,
        child: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                if (_error != null) ...[
                  _errorCard(),
                  const SizedBox(height: 16),
                ],
                _introCard(),
                const SizedBox(height: 18),
                _openButton(),
                const SizedBox(height: 10),
                _galleryButton(),
                if (_cameraLaunchTime != null) ...[
                  const SizedBox(height: 10),
                  _retryCaptureButton(),
                ],
                const SizedBox(height: 10),
                Text(
                  _cameraReturned
                      ? 'Looking for the photo you just took…'
                      : 'Take as many shots as you like. When you return, the '
                            'newest one loads in the editor automatically.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 10.5,
                    height: 1.45,
                  ),
                ),
                if (_lastPolaroid != null) ...[
                  const SizedBox(height: 22),
                  _lastSavedCard(),
                ],
              ],
            ),
            if (_busy)
              Positioned.fill(
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: .6),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(color: AppTheme.teal),
                        const SizedBox(height: 14),
                        Text(
                          _busyLabel,
                          style: const TextStyle(
                            color: AppTheme.ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _introCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.line),
      ),
      child: Column(
        children: [
          Center(
            child: SizedBox(
              width: 176,
              height: 212,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 30),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(5),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 18,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF2A2450), Color(0xFF6C5CE7)],
                      ),
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.camera_alt_rounded,
                            color: Colors.white.withValues(alpha: .92),
                            size: 38,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'your camera',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: .85),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              fontFamily: 'Caveat',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Use your phone camera',
            style: TextStyle(
              color: AppTheme.ink,
              fontSize: 17,
              fontWeight: FontWeight.w800,
              letterSpacing: .2,
            ),
          ),
          const SizedBox(height: 7),
          const Text(
            'Orbit opens the full camera app installed on your phone. When '
            'you return, the newest shot is loaded into the Snaps editor '
            'automatically.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppTheme.muted,
              fontSize: 11.5,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  Widget _openButton() {
    return SizedBox(
      height: 56,
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: _busy || _cameraExpectingReturn ? null : _openCamera,
        icon: const Icon(Icons.photo_camera_rounded),
        label: const Text(
          'OPEN CAMERA',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.1,
          ),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: AppTheme.teal,
          foregroundColor: const Color(0xFF171425),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
    );
  }

  Widget _galleryButton() {
    return SizedBox(
      height: 50,
      width: double.infinity,
      child: FilledButton.tonalIcon(
        onPressed: _busy || _cameraExpectingReturn ? null : _pickFromGallery,
        icon: const Icon(Icons.photo_library_outlined, size: 19),
        label: const Text(
          'CHOOSE FROM GALLERY',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1,
          ),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: AppTheme.surfaceRaised,
          foregroundColor: AppTheme.ink,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppTheme.line),
          ),
        ),
      ),
    );
  }

  Widget _retryCaptureButton() {
    return SizedBox(
      height: 50,
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: _busy ? null : _loadRecentCapture,
        icon: const Icon(Icons.refresh_rounded, size: 19),
        label: const Text(
          'LOAD NEWEST SHOT',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1,
          ),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppTheme.ink,
          side: const BorderSide(color: AppTheme.line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }

  Widget _errorCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: const Color(0xFF2A1B25),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF5C3548)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.no_photography_outlined,
            color: Color(0xFFFFA8B8),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _error!,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 11.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: _handlePermissionAction,
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    _permissionPermanentlyDenied
                        ? 'OPEN SETTINGS'
                        : 'TRY AGAIN',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _lastSavedCard() {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(5, 5, 5, 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(4),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: Image.memory(
              _lastPolaroid!,
              width: 62,
              height: 78,
              fit: BoxFit.cover,
              cacheWidth: 186,
            ),
          ),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'LAST SNAP',
                style: TextStyle(
                  color: AppTheme.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .9,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Saved to your gallery. Take another whenever you like.',
                style: TextStyle(
                  color: AppTheme.ink,
                  fontSize: 11.5,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
