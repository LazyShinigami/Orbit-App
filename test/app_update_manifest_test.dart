import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_vault/services/app_update_service.dart';

void main() {
  const checksum =
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

  test('UpdateManifest accepts a complete signed manifest', () {
    final manifest = UpdateManifest.tryParse({
      'versionCode': 42,
      'versionName': '1.4.2',
      'apkUrl': 'https://example.com/orbit-1.4.2.apk',
      'sha256': checksum.toUpperCase(),
      'releaseNotes': 'Bug fixes',
      'publishedAt': '2026-01-02T03:04:05Z',
      'mandatory': true,
    });
    expect(manifest, isNotNull);
    expect(manifest!.versionCode, 42);
    expect(manifest.sha256, checksum);
    expect(manifest.mandatory, isTrue);
    expect(manifest.publishedAt, isNotNull);
  });

  test('UpdateManifest rejects an insecure download URL', () {
    final manifest = UpdateManifest.tryParse({
      'versionCode': 42,
      'versionName': '1.4.2',
      'apkUrl': 'http://example.com/orbit.apk',
      'sha256': checksum,
    });
    expect(manifest, isNull);
  });

  test('UpdateManifest rejects a malformed checksum', () {
    final manifest = UpdateManifest.tryParse({
      'versionCode': 42,
      'versionName': '1.4.2',
      'apkUrl': 'https://example.com/orbit.apk',
      'sha256': 'not-a-checksum',
    });
    expect(manifest, isNull);
  });

  test('the default update channel targets the Orbit repository', () {
    expect(
      AppUpdateService.manifestUrl,
      'https://raw.githubusercontent.com/LazyShinigami/Orbit-App/main/updates/manifest.json',
    );
  });

  test('UpdateManifest rejects a missing version code', () {
    final manifest = UpdateManifest.tryParse({
      'versionName': '1.4.2',
      'apkUrl': 'https://example.com/orbit.apk',
      'sha256': checksum,
    });
    expect(manifest, isNull);
  });
}
