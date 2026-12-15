import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'google_drive_service.dart';

/// What Orbit should offer the signed-in account on this device.
enum BackupOnboardingKind {
  /// Already handled for this account, or the account is not Android.
  none,

  /// A brand-new account: offer to create the versioned Drive backup tree.
  newAccount,

  /// A returning account with no local Drive grant. Offer to connect and
  /// look for an existing backup.
  returningNeedsConnection,

  /// A returning account whose Drive already contains versioned backups.
  returningWithBackup,

  /// A returning account with a working Drive grant but no backup yet.
  returningWithoutBackup,

  /// The backup lookup itself failed. Reported honestly instead of pretending
  /// that no backup exists.
  checkFailed,
}

class BackupOnboardingSnapshot {
  const BackupOnboardingSnapshot({
    required this.kind,
    this.connection,
    this.versions = const [],
    this.message = '',
  });

  final BackupOnboardingKind kind;
  final DriveConnection? connection;
  final List<DriveBackupVersion> versions;
  final String message;

  bool get hasBackup => versions.isNotEmpty;
}

/// Decides whether this account is new and, for returning accounts, whether a
/// versioned Drive backup already exists.
///
/// The prompt is shown once per account per device. Dismissing it is recorded,
/// so Orbit never blocks the home screen with the same question on every
/// launch. The user can always reconnect or inspect versions from
/// Settings → Backup & Storage.
class BackupOnboardingService {
  BackupOnboardingService({
    required this.user,
    GoogleDriveService? drive,
    DateTime Function()? now,
  }) : drive = drive ?? GoogleDriveService(uid: user.uid),
       _now = now ?? DateTime.now;

  final User user;
  final GoogleDriveService drive;
  final DateTime Function() _now;

  static const _seenPrefix = 'orbit_backup_onboarding_seen_v1_';

  /// Firebase sets `creationTime` and `lastSignInTime` to nearly the same
  /// instant when an account is first created, including first-time Google
  /// sign-in. An older account signing in on a new device stays outside this
  /// window.
  static const newAccountWindow = Duration(minutes: 10);
  static const firstSignInWindow = Duration(minutes: 2);

  String get _seenKey => '$_seenPrefix${user.uid}';

  static bool looksLikeNewAccount({
    required DateTime? creationTime,
    required DateTime? lastSignInTime,
    required DateTime now,
    Duration newAccountWindow = BackupOnboardingService.newAccountWindow,
    Duration firstSignInWindow = BackupOnboardingService.firstSignInWindow,
  }) {
    if (creationTime == null) return false;
    if (now.difference(creationTime) > newAccountWindow) return false;
    if (lastSignInTime == null) return true;
    return lastSignInTime.difference(creationTime).abs() <= firstSignInWindow;
  }

  bool get isNewAccount {
    final metadata = user.metadata;
    return looksLikeNewAccount(
      creationTime: metadata.creationTime,
      lastSignInTime: metadata.lastSignInTime,
      now: _now(),
    );
  }

  Future<bool> hasBeenSeen() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_seenKey) ?? false;
  }

  Future<void> markSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_seenKey, true);
  }

  Future<BackupOnboardingSnapshot> inspect() async {
    if (await hasBeenSeen()) {
      return const BackupOnboardingSnapshot(kind: BackupOnboardingKind.none);
    }
    if (isNewAccount) {
      return const BackupOnboardingSnapshot(
        kind: BackupOnboardingKind.newAccount,
      );
    }

    final connection = await drive.loadConnection();
    if (!connection.connected || connection.expired) {
      return BackupOnboardingSnapshot(
        kind: BackupOnboardingKind.returningNeedsConnection,
        connection: connection,
      );
    }

    try {
      final versions = await drive.inspectVersions();
      return BackupOnboardingSnapshot(
        kind: versions.isEmpty
            ? BackupOnboardingKind.returningWithoutBackup
            : BackupOnboardingKind.returningWithBackup,
        connection: connection,
        versions: versions,
      );
    } on GoogleDriveAuthException {
      return BackupOnboardingSnapshot(
        kind: BackupOnboardingKind.returningNeedsConnection,
        connection: connection.copyWith(expired: true),
      );
    } on GoogleDriveException catch (error) {
      return BackupOnboardingSnapshot(
        kind: BackupOnboardingKind.checkFailed,
        connection: connection,
        message: error.message,
      );
    }
  }
}
