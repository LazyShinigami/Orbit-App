import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_vault/services/backup_coordinator.dart';
import 'package:orbit_vault/services/firestore_backup_service.dart';

FirestoreBackupSummary _summary() => const FirestoreBackupSummary(
  passwords: 1,
  notes: 2,
  pedometerDays: 3,
  memories: 4,
  plannerDays: 5,
  periodCycles: 6,
  periodLogs: 7,
  pulseHabits: 8,
  pulseGoals: 9,
  pulseCheckins: 10,
);

void main() {
  test('a run is complete only when no attempted stage failed', () {
    final result = BackupRunResult(
      firestore: _summary(),
      firestoreStage: const BackupStageResult.success('ok'),
      drive: null,
      driveStage: const BackupStageResult.failed('expired'),
    );
    expect(result.complete, isFalse);
    expect(result.anyWorkDone, isTrue);
    expect(result.summary, contains('Firestore: ok'));
    expect(result.summary, contains('Google Drive: expired'));
  });

  test('a skipped Drive stage does not make the run incomplete', () {
    final result = BackupRunResult(
      firestore: _summary(),
      firestoreStage: const BackupStageResult.success('ok'),
      drive: null,
      driveStage: const BackupStageResult.skipped('not connected'),
    );
    expect(result.complete, isTrue);
    expect(result.driveStage.isSkipped, isTrue);
  });

  test('a failed Firestore stage makes the run incomplete', () {
    final result = BackupRunResult(
      firestore: null,
      firestoreStage: const BackupStageResult.failed('offline'),
      drive: null,
      driveStage: const BackupStageResult.skipped('not requested'),
    );
    expect(result.complete, isFalse);
    expect(result.anyWorkDone, isFalse);
  });
}
