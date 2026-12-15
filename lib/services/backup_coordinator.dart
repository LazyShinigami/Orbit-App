import 'package:firebase_auth/firebase_auth.dart';

import 'drive_backup_service.dart';
import 'firestore_backup_service.dart';
import 'google_drive_service.dart';

/// Outcome of a single backup stage. A stage is only successful when the
/// underlying service completed; skipped means no work was attempted.
enum BackupStageStatus { success, failed, skipped }

class BackupStageResult {
  const BackupStageResult._(this.status, this.message, [this.error]);

  const BackupStageResult.success(String message)
    : this._(BackupStageStatus.success, message);

  const BackupStageResult.failed(String message, [Object? error])
    : this._(BackupStageStatus.failed, message, error);

  const BackupStageResult.skipped(String message)
    : this._(BackupStageStatus.skipped, message);

  final BackupStageStatus status;
  final String message;
  final Object? error;

  bool get isSuccess => status == BackupStageStatus.success;
  bool get isFailed => status == BackupStageStatus.failed;
  bool get isSkipped => status == BackupStageStatus.skipped;
}

/// One honest summary of a backup run. It never reports the whole run as
/// successful when any attempted stage failed.
class BackupRunResult {
  const BackupRunResult({
    required this.firestore,
    required this.firestoreStage,
    required this.drive,
    required this.driveStage,
  });

  final FirestoreBackupSummary? firestore;
  final BackupStageResult firestoreStage;
  final DriveBackupResult? drive;
  final BackupStageResult driveStage;

  bool get complete => !firestoreStage.isFailed && !driveStage.isFailed;

  bool get anyWorkDone => firestoreStage.isSuccess || driveStage.isSuccess;

  /// A short, user-facing summary that avoids claiming more than happened.
  String get summary {
    final parts = <String>[];
    parts.add('Firestore: ${firestoreStage.message}');
    parts.add('Google Drive: ${driveStage.message}');
    return parts.join('\n');
  }
}

/// Pre-flight information needed before asking the user how to back up.
class BackupPreparation {
  const BackupPreparation({
    required this.drive,
    required this.connection,
    required this.versions,
  });

  final GoogleDriveService drive;
  final DriveConnection connection;
  final List<DriveBackupVersion> versions;

  bool get connected => connection.connected;
  bool get hasExistingVersions => versions.isNotEmpty;
}

/// The single UI-facing backup entry point.
///
/// It composes the existing services instead of replacing them:
/// - [FirestoreBackupService] flushes the live Firestore data.
/// - [DriveBackupService] writes versioned metadata/media into Google Drive.
///
/// Version folders stay immutable: callers choose merge-latest or a new
/// version, and this coordinator only forwards that choice.
class BackupCoordinator {
  BackupCoordinator({
    FirestoreBackupService? firestoreBackup,
    DriveBackupService? driveBackup,
  }) : _firestoreBackup = firestoreBackup ?? FirestoreBackupService(),
       _driveBackup = driveBackup ?? DriveBackupService();

  final FirestoreBackupService _firestoreBackup;
  final DriveBackupService _driveBackup;

  Future<BackupPreparation> prepare(User user) async {
    final drive = GoogleDriveService(uid: user.uid);
    final connection = await drive.loadConnection();
    final versions = connection.connected && !connection.expired
        ? await drive.inspectVersions()
        : const <DriveBackupVersion>[];
    return BackupPreparation(
      drive: drive,
      connection: connection,
      versions: versions,
    );
  }

  Future<BackupRunResult> run({
    required User user,
    required bool mergeLatest,
    bool includeDrive = true,
    void Function(String message)? onProgress,
  }) async {
    FirestoreBackupSummary? firestoreSummary;
    late BackupStageResult firestoreStage;
    onProgress?.call('Flushing your data to Firestore…');
    try {
      firestoreSummary = await _firestoreBackup.backupAll(user);
      firestoreStage = BackupStageResult.success(
        '${firestoreSummary.passwords} passwords, '
        '${firestoreSummary.notes} notes, '
        '${firestoreSummary.pedometerDays} step days, '
        '${firestoreSummary.plannerDays} planner days, '
        '${firestoreSummary.periodCycles + firestoreSummary.periodLogs} cycle records, '
        '${firestoreSummary.pulseHabits + firestoreSummary.pulseGoals + firestoreSummary.pulseCheckins} pulse records.',
      );
    } catch (error) {
      firestoreStage = BackupStageResult.failed(
        'Firestore backup did not finish.',
        error,
      );
    }

    DriveBackupResult? driveResult;
    BackupStageResult driveStage;
    if (!includeDrive) {
      driveStage = const BackupStageResult.skipped(
        'Skipped because Drive backup was not requested.',
      );
    } else {
      onProgress?.call('Checking the Google Drive connection…');
      try {
        final drive = GoogleDriveService(uid: user.uid);
        final connection = await drive.loadConnection();
        if (!connection.connected) {
          driveStage = const BackupStageResult.skipped(
            'Not connected. No cloud files were copied.',
          );
        } else if (connection.expired) {
          driveStage = const BackupStageResult.failed(
            'Authorization expired. Reconnect Google Drive and try again.',
          );
        } else {
          driveResult = await _driveBackup.backupAll(
            user: user,
            mergeLatest: mergeLatest,
            onProgress: onProgress,
          );
          final failures =
              driveResult.failed.length +
              driveResult.legacyMigrationFailures.length;
          if (failures == 0) {
            driveStage = BackupStageResult.success(
              '${driveResult.uploadedFiles} file'
              '${driveResult.uploadedFiles == 1 ? '' : 's'} saved to '
              '${driveResult.layout.versionName}.',
            );
          } else {
            driveStage = BackupStageResult.failed(
              '$failures item${failures == 1 ? '' : 's'} need attention in '
              '${driveResult.layout.versionName}.',
            );
          }
        }
      } on GoogleDriveAuthException catch (error) {
        driveStage = BackupStageResult.failed(error.message, error);
      } on GoogleDriveException catch (error) {
        driveStage = BackupStageResult.failed(error.message, error);
      } catch (error) {
        driveStage = BackupStageResult.failed(
          'Drive backup did not finish.',
          error,
        );
      }
    }

    return BackupRunResult(
      firestore: firestoreSummary,
      firestoreStage: firestoreStage,
      drive: driveResult,
      driveStage: driveStage,
    );
  }
}
