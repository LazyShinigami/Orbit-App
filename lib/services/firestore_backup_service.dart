import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../core/constants/firestore_collections.dart';
import '../data/firestore_notes_repository.dart';
import '../data/firestore_pedometer_repository.dart';
import '../data/firestore_period_repository.dart';
import '../data/firestore_planner_repository.dart';
import '../data/firestore_pulse_repository.dart';
import '../data/firestore_vault_repository.dart';
import 'day_planner_widget_service.dart';
import 'geo_scrapbook_service.dart';
import 'pedometer_platform_service.dart';
import 'planner_widget_sync_service.dart';
import 'pulse_widget_sync_service.dart';

class FirestoreBackupSummary {
  const FirestoreBackupSummary({
    required this.passwords,
    required this.notes,
    required this.pedometerDays,
    required this.memories,
    required this.plannerDays,
    required this.periodCycles,
    required this.periodLogs,
    required this.pulseHabits,
    required this.pulseGoals,
    required this.pulseCheckins,
  });

  final int passwords;
  final int notes;
  final int pedometerDays;
  final int memories;
  final int plannerDays;
  final int periodCycles;
  final int periodLogs;
  final int pulseHabits;
  final int pulseGoals;
  final int pulseCheckins;
}

/// Flushes each service's current data to its own collection. There is no
/// duplicate snapshot under users: these collections are the live backup.
class FirestoreBackupService {
  FirestoreBackupService({
    FirebaseFirestore? firestore,
    PedometerPlatformService? pedometer,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _pedometer = pedometer ?? PedometerPlatformService();

  final FirebaseFirestore _firestore;
  final PedometerPlatformService _pedometer;

  Future<FirestoreBackupSummary> backupAll(User user) async {
    final vault = FirestoreVaultRepository(firestore: _firestore, user: user);
    await vault.migrateLegacyEntries();
    final passwords = await _firestore
        .collection(FirestoreCollections.vault)
        .where('ownerUid', isEqualTo: user.uid)
        .get();

    final notesRepository = FirestoreNotesRepository(
      user: user,
      firestore: _firestore,
    );
    await notesRepository.initialize();
    await notesRepository.syncPending();
    await notesRepository.dispose();
    final notes = await _firestore
        .collection(FirestoreCollections.notes)
        .where('ownerUid', isEqualTo: user.uid)
        .get();

    // The planner collection is the live backup. Flush any offline widget or
    // planner edits first, then count the user's saved days.
    final planner = FirestorePlannerRepository(
      userId: user.uid,
      email: user.email ?? '',
      firestore: _firestore,
    );
    await planner.retryPending();
    await DayPlannerWidgetService.prepareForUser(user.uid);
    await PlannerWidgetSyncService.mergePending(planner);
    final plannerDays = await _firestore
        .collection(FirestoreCollections.planner)
        .where('ownerUid', isEqualTo: user.uid)
        .get();

    // Flush any local-first Period Tracker edits, then count the user's own
    // cycle and daily-log records for the summary. Health data itself is not
    // copied into any other collection.
    var periodCycleCount = 0;
    var periodLogCount = 0;
    final period = FirestorePeriodRepository(
      userId: user.uid,
      email: user.email ?? '',
      firestore: _firestore,
    );
    try {
      await period.retryPending();
      final periodCycles = await _firestore
          .collection(FirestoreCollections.periodCycles)
          .where('ownerUid', isEqualTo: user.uid)
          .get();
      final periodLogs = await _firestore
          .collection(FirestoreCollections.periodLogs)
          .where('ownerUid', isEqualTo: user.uid)
          .get();
      periodCycleCount = periodCycles.docs.length;
      periodLogCount = periodLogs.docs.length;
    } catch (_) {
      // A missing rules deployment or offline state must not block the other
      // service backups. Fall back to the local counts.
      try {
        final local = await period.loadLocal();
        periodCycleCount = local.cycles.length;
        periodLogCount = local.logs.length;
      } catch (_) {
        periodCycleCount = 0;
        periodLogCount = 0;
      }
    }

    // Flush widget check-ins and local-first Pulse edits before counting.
    var pulseHabitCount = 0;
    var pulseGoalCount = 0;
    var pulseCheckinCount = 0;
    final pulse = FirestorePulseRepository(
      userId: user.uid,
      email: user.email ?? '',
      firestore: _firestore,
    );
    try {
      await PulseWidgetSyncService.mergePending(pulse);
      await pulse.retryPending();
      final habits = await _firestore
          .collection(FirestoreCollections.pulseHabits)
          .where('ownerUid', isEqualTo: user.uid)
          .get();
      final goals = await _firestore
          .collection(FirestoreCollections.pulseGoals)
          .where('ownerUid', isEqualTo: user.uid)
          .get();
      final logs = await _firestore
          .collection(FirestoreCollections.pulseLogs)
          .where('ownerUid', isEqualTo: user.uid)
          .get();
      pulseHabitCount = habits.docs.length;
      pulseGoalCount = goals.docs.length;
      pulseCheckinCount = logs.docs.length;
    } catch (_) {
      try {
        final local = await pulse.loadLocal();
        pulseHabitCount = local.habits.length;
        pulseGoalCount = local.goals.length;
        pulseCheckinCount = local.logs.length;
      } catch (_) {
        pulseHabitCount = 0;
        pulseGoalCount = 0;
        pulseCheckinCount = 0;
      }
    }

    final history = await _pedometer.getHistory(days: -1);
    await FirestorePedometerRepository(
      firestore: _firestore,
    ).sync(history, user: user);

    return FirestoreBackupSummary(
      passwords: passwords.docs.length,
      notes: notes.docs.length,
      pedometerDays: history.length,
      memories: await GeoScrapbookService(
        user: user,
        firestore: _firestore,
      ).backupMetadata(),
      plannerDays: plannerDays.docs.length,
      periodCycles: periodCycleCount,
      periodLogs: periodLogCount,
      pulseHabits: pulseHabitCount,
      pulseGoals: pulseGoalCount,
      pulseCheckins: pulseCheckinCount,
    );
  }
}
