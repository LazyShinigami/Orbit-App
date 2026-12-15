import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_vault/services/backup_onboarding_service.dart';

void main() {
  final now = DateTime.utc(2026, 12, 15, 12);

  test('an account created moments ago is treated as new', () {
    expect(
      BackupOnboardingService.looksLikeNewAccount(
        creationTime: now.subtract(const Duration(seconds: 20)),
        lastSignInTime: now.subtract(const Duration(seconds: 20)),
        now: now,
      ),
      isTrue,
    );
  });

  test('an older account signing in on a new device is not new', () {
    expect(
      BackupOnboardingService.looksLikeNewAccount(
        creationTime: DateTime.utc(2025, 1, 1),
        lastSignInTime: now,
        now: now,
      ),
      isFalse,
    );
  });

  test('an account older than the creation window is not new', () {
    expect(
      BackupOnboardingService.looksLikeNewAccount(
        creationTime: now.subtract(const Duration(hours: 2)),
        lastSignInTime: now.subtract(const Duration(hours: 2)),
        now: now,
      ),
      isFalse,
    );
  });

  test('missing creation metadata is never assumed to be new', () {
    expect(
      BackupOnboardingService.looksLikeNewAccount(
        creationTime: null,
        lastSignInTime: now,
        now: now,
      ),
      isFalse,
    );
  });

  test('concurrent creation and sign-in timestamps are treated as new', () {
    expect(
      BackupOnboardingService.looksLikeNewAccount(
        creationTime: now.subtract(const Duration(seconds: 30)),
        lastSignInTime: now.subtract(const Duration(seconds: 28)),
        now: now,
      ),
      isTrue,
    );
  });
}
