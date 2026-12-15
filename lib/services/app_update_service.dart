import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Release manifest fetched from a static HTTPS location or a GitHub release
/// asset. Every field needed to verify the download is mandatory.
class UpdateManifest {
  const UpdateManifest({
    required this.versionCode,
    required this.versionName,
    required this.apkUrl,
    required this.sha256,
    required this.releaseNotes,
    required this.publishedAt,
    required this.mandatory,
  });

  final int versionCode;
  final String versionName;
  final String apkUrl;
  final String sha256;
  final String releaseNotes;
  final DateTime? publishedAt;
  final bool mandatory;

  static UpdateManifest? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final versionCode = _int(raw['versionCode']);
    final versionName = raw['versionName'];
    final apkUrl = raw['apkUrl'];
    final checksum = raw['sha256'];
    if (versionCode == null ||
        versionCode <= 0 ||
        versionName is! String ||
        versionName.trim().isEmpty ||
        apkUrl is! String ||
        !apkUrl.startsWith('https://') ||
        checksum is! String) {
      return null;
    }
    final normalised = checksum.trim().toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(normalised)) return null;
    return UpdateManifest(
      versionCode: versionCode,
      versionName: versionName.trim(),
      apkUrl: apkUrl,
      sha256: normalised,
      releaseNotes: (raw['releaseNotes'] as String? ?? '').trim(),
      publishedAt: DateTime.tryParse(raw['publishedAt'] as String? ?? ''),
      mandatory: raw['mandatory'] == true,
    );
  }

  static int? _int(Object? value) => switch (value) {
    int number => number,
    num number => number.toInt(),
    String text => int.tryParse(text.trim()),
    _ => null,
  };
}

class InstalledVersion {
  const InstalledVersion({
    required this.versionCode,
    required this.versionName,
  });

  final int versionCode;
  final String versionName;
}

enum UpdateCheckStatus {
  notConfigured,
  upToDate,
  available,
  invalidManifest,
  failed,
}

class UpdateCheck {
  const UpdateCheck({
    required this.status,
    required this.message,
    this.manifest,
    this.installed,
  });

  final UpdateCheckStatus status;
  final String message;
  final UpdateManifest? manifest;
  final InstalledVersion? installed;

  bool get hasUpdate => status == UpdateCheckStatus.available;
}

enum InstallStatus { launched, blocked, failed }

class InstallResult {
  const InstallResult({required this.status, required this.message});

  final InstallStatus status;
  final String message;

  bool get launched => status == InstallStatus.launched;
}

/// Checks a structured release manifest, downloads the APK, verifies its
/// SHA-256 and asks Android to run the normal package installer.
///
/// This class never claims a silent install: launching the installer still
/// requires the user to confirm, and a refusal is reported as blocked.
class AppUpdateService {
  AppUpdateService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('com.orbitvault.app/updates');

  /// The production channel is the manifest committed to the Orbit repository.
  /// A build can still override it with
  /// `flutter build apk --dart-define=ORBIT_UPDATE_MANIFEST_URL=https://...`.
  static const defaultManifestUrl =
      'https://raw.githubusercontent.com/LazyShinigami/Orbit-App/main/updates/manifest.json';

  static const manifestUrl = String.fromEnvironment(
    'ORBIT_UPDATE_MANIFEST_URL',
    defaultValue: defaultManifestUrl,
  );

  static const packageName = 'com.orbitvault.app';

  final MethodChannel _channel;

  bool get configured => manifestUrl.trim().isNotEmpty;

  Future<InstalledVersion> installedVersion() async {
    final map =
        await _channel.invokeMapMethod<String, Object?>(
          'getInstalledVersion',
        ) ??
        const {};
    return InstalledVersion(
      versionCode: (map['versionCode'] as num?)?.toInt() ?? 0,
      versionName: map['versionName'] as String? ?? 'unknown',
    );
  }

  Future<UpdateCheck> check() async {
    if (!configured) {
      return const UpdateCheck(
        status: UpdateCheckStatus.notConfigured,
        message:
            'No update manifest is configured for this build. Set '
            'ORBIT_UPDATE_MANIFEST_URL when building a release.',
      );
    }
    InstalledVersion installed;
    try {
      installed = await installedVersion();
    } catch (error) {
      return UpdateCheck(
        status: UpdateCheckStatus.failed,
        message: 'Could not read the installed version: $error',
      );
    }
    try {
      final manifest = await fetchManifest();
      if (manifest == null) {
        return UpdateCheck(
          status: UpdateCheckStatus.invalidManifest,
          message:
              'The update manifest is missing required fields or uses an '
              'unsafe download URL.',
          installed: installed,
        );
      }
      final available = manifest.versionCode > installed.versionCode;
      return UpdateCheck(
        status: available
            ? UpdateCheckStatus.available
            : UpdateCheckStatus.upToDate,
        message: available
            ? 'Version ${manifest.versionName} is available.'
            : 'You are on the latest version (${installed.versionName}).',
        manifest: manifest,
        installed: installed,
      );
    } catch (error) {
      return UpdateCheck(
        status: UpdateCheckStatus.failed,
        message: 'The update manifest could not be read: $error',
        installed: installed,
      );
    }
  }

  Future<UpdateManifest?> fetchManifest() async {
    if (!configured) return null;
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(manifestUrl));
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Manifest request returned HTTP ${response.statusCode}.',
        );
      }
      final body = await utf8.decodeStream(response);
      // Some manifest writers emit a UTF-8 BOM; JSON parsing must not see it.
      final sanitised = body.startsWith('\uFEFF') ? body.substring(1) : body;
      final decoded = jsonDecode(sanitised);
      return UpdateManifest.tryParse(decoded);
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads the APK into cache and verifies the declared SHA-256.
  /// Throws [UpdateVerificationException] when the checksum does not match.
  Future<File> download(
    UpdateManifest manifest, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final directory = await getApplicationCacheDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}orbit-${manifest.versionCode}.apk',
    );
    if (await file.exists()) await file.delete();

    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(manifest.apkUrl));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Download returned HTTP ${response.statusCode}.');
      }
      final sink = file.openWrite();
      var received = 0;
      final total = response.contentLength > 0 ? response.contentLength : null;
      try {
        await for (final chunk in response) {
          sink.add(chunk);
          received += chunk.length;
          onProgress?.call(received, total);
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
    } finally {
      client.close(force: true);
    }

    final digest = await sha256.bind(file.openRead()).first;
    if (digest.toString() != manifest.sha256) {
      await file.delete();
      throw const UpdateVerificationException(
        'The downloaded file did not match the published checksum and was '
        'deleted.',
      );
    }
    return file;
  }

  /// Verifies archive package/version on the Android side, then launches the
  /// standard package installer. The user always confirms the install.
  Future<InstallResult> verifyAndInstall(
    UpdateManifest manifest,
    File apk,
  ) async {
    try {
      final map =
          await _channel.invokeMapMethod<String, Object?>('verifyAndInstall', {
            'path': apk.path,
            'expectedPackage': packageName,
            'expectedVersionCode': manifest.versionCode,
          }) ??
          const {};
      final launched = map['launched'] == true;
      final message = map['message'] as String? ?? '';
      if (launched) {
        return InstallResult(
          status: InstallStatus.launched,
          message:
              'Android is opening the installer. Confirm the update there to '
              'finish.',
        );
      }
      if (map['blocked'] == true) {
        return InstallResult(
          status: InstallStatus.blocked,
          message: message.isEmpty
              ? 'Android blocked the installer. Allow installs from Orbit in '
                    'system settings, then try again.'
              : message,
        );
      }
      return InstallResult(
        status: InstallStatus.failed,
        message: message.isEmpty ? 'The installer did not start.' : message,
      );
    } on PlatformException catch (error) {
      return InstallResult(
        status: InstallStatus.failed,
        message: error.message ?? 'The installer bridge failed.',
      );
    }
  }
}

class UpdateVerificationException implements Exception {
  const UpdateVerificationException(this.message);

  final String message;

  @override
  String toString() => message;
}
