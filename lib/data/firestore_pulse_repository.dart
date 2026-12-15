import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/firestore_collections.dart';
import '../models/orbit_pulse.dart';
import 'local_pulse_repository.dart';

class PulseRestoreSummary {
  const PulseRestoreSummary({
    required this.habitsAdded,
    required this.habitsUpdated,
    required this.goalsAdded,
    required this.goalsUpdated,
    required this.logsAdded,
    required this.logsUpdated,
    required this.settingsRestored,
  });

  final int habitsAdded;
  final int habitsUpdated;
  final int goalsAdded;
  final int goalsUpdated;
  final int logsAdded;
  final int logsUpdated;
  final bool settingsRestored;

  int get totalRecords =>
      habitsAdded +
      habitsUpdated +
      goalsAdded +
      goalsUpdated +
      logsAdded +
      logsUpdated;
}

/// Local-first Orbit Pulse repository. Reads always come from the local store
/// first so the feature works offline; Firestore mirrors the user's own records
/// and feeds the Drive backup payload.
class FirestorePulseRepository {
  FirestorePulseRepository({
    required this.userId,
    required this.email,
    FirebaseFirestore? firestore,
    LocalPulseRepository? local,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       local = local ?? LocalPulseRepository(userId);

  final String userId;
  final String email;
  final FirebaseFirestore _firestore;
  final LocalPulseRepository local;

  CollectionReference<Map<String, dynamic>> get _habits =>
      _firestore.collection(FirestoreCollections.pulseHabits);
  CollectionReference<Map<String, dynamic>> get _goals =>
      _firestore.collection(FirestoreCollections.pulseGoals);
  CollectionReference<Map<String, dynamic>> get _logs =>
      _firestore.collection(FirestoreCollections.pulseLogs);
  DocumentReference<Map<String, dynamic>> get _settings =>
      _firestore.collection(FirestoreCollections.pulseSettings).doc(userId);

  String _habitDoc(String id) => '${userId}_$id';
  String _goalDoc(String id) => '${userId}_$id';
  String _logDoc(String key) => '${userId}_${key.replaceAll('|', '_')}';

  Future<PulseData> loadLocal() => local.load();

  Future<PulseData> load() async {
    final localData = await local.load();
    try {
      final cloud = await _loadCloud();
      if (cloud == null) return localData;
      return await _mergeCloud(localData, cloud);
    } catch (_) {
      // Offline or unpublished rules leave the local copy available.
      return localData;
    }
  }

  Future<_PulseCloudData?> _loadCloud() async {
    const timeout = Duration(seconds: 4);
    final snapshots = await Future.wait<QuerySnapshot<Map<String, dynamic>>>([
      _habits.where('ownerUid', isEqualTo: userId).get().timeout(timeout),
      _goals.where('ownerUid', isEqualTo: userId).get().timeout(timeout),
      _logs.where('ownerUid', isEqualTo: userId).get().timeout(timeout),
    ]);
    DocumentSnapshot<Map<String, dynamic>>? settingsSnapshot;
    try {
      final snapshot = await _settings.get().timeout(timeout);
      if (snapshot.exists && snapshot.data()?['ownerUid'] == userId) {
        settingsSnapshot = snapshot;
      }
    } catch (_) {
      settingsSnapshot = null;
    }

    final habits = <PulseHabit>[];
    for (final doc in snapshots[0].docs) {
      final data = doc.data();
      if (data['ownerUid'] != userId) continue;
      try {
        habits.add(PulseHabit.fromJson(_stringMap(data)));
      } catch (_) {
        // Skip malformed cloud records.
      }
    }
    final goals = <PulseGoal>[];
    for (final doc in snapshots[1].docs) {
      final data = doc.data();
      if (data['ownerUid'] != userId) continue;
      try {
        goals.add(PulseGoal.fromJson(_stringMap(data)));
      } catch (_) {
        // Skip malformed cloud records.
      }
    }
    final logs = <String, PulseHabitLog>{};
    for (final doc in snapshots[2].docs) {
      final data = doc.data();
      if (data['ownerUid'] != userId) continue;
      try {
        final log = PulseHabitLog.fromJson(_stringMap(data));
        if (log.habitId.isEmpty) continue;
        logs[log.key] = log;
      } catch (_) {
        // Skip malformed cloud records.
      }
    }

    PulseSettings? settings;
    if (settingsSnapshot != null) {
      try {
        settings = PulseSettings.fromJson(
          _stringMap(settingsSnapshot.data() ?? const {}),
        );
      } catch (_) {
        settings = null;
      }
    }
    return _PulseCloudData(
      habits: habits,
      goals: goals,
      logs: logs,
      settings: settings,
    );
  }

  Future<PulseData> _mergeCloud(
    PulseData localData,
    _PulseCloudData cloud,
  ) async {
    final pendingHabits = await local.pendingHabits();
    final deletedHabits = await local.deletedHabits();
    final pendingGoals = await local.pendingGoals();
    final deletedGoals = await local.deletedGoals();
    final pendingLogs = await local.pendingLogs();
    final deletedLogs = await local.deletedLogs();

    final habits = {for (final habit in localData.habits) habit.id: habit};
    for (final habit in cloud.habits) {
      if (deletedHabits.contains(habit.id)) continue;
      if (pendingHabits.contains(habit.id)) continue;
      final existing = habits[habit.id];
      if (existing == null || habit.updatedAt.isAfter(existing.updatedAt)) {
        habits[habit.id] = habit;
        await local.putHabit(habit, pending: false);
      }
    }

    final goals = {for (final goal in localData.goals) goal.id: goal};
    for (final goal in cloud.goals) {
      if (deletedGoals.contains(goal.id)) continue;
      if (pendingGoals.contains(goal.id)) continue;
      final existing = goals[goal.id];
      if (existing == null || goal.updatedAt.isAfter(existing.updatedAt)) {
        goals[goal.id] = goal;
        await local.putGoal(goal, pending: false);
      }
    }

    final logs = {...localData.logs};
    for (final entry in cloud.logs.entries) {
      if (deletedLogs.contains(entry.key)) continue;
      if (pendingLogs.contains(entry.key)) continue;
      final existing = logs[entry.key];
      if (existing == null ||
          entry.value.updatedAt.isAfter(existing.updatedAt)) {
        logs[entry.key] = entry.value;
        await local.putLog(entry.value, pending: false);
      }
    }

    var settings = localData.settings;
    if (!await local.settingsPending() && cloud.settings != null) {
      final cloudSettings = cloud.settings!;
      if (cloudSettings.updatedAt.isAfter(settings.updatedAt)) {
        settings = cloudSettings;
        await local.putSettings(settings, pending: false);
      }
    }

    final sortedHabits = habits.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final sortedGoals = goals.values.toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return PulseData(
      habits: sortedHabits,
      goals: sortedGoals,
      logs: logs,
      settings: settings,
    );
  }

  Future<void> saveHabit(PulseHabit habit) async {
    await local.putHabit(habit);
    await _syncHabit(habit);
  }

  Future<void> deleteHabit(String id) async {
    await local.removeHabit(id);
    await _deleteHabit(id);
  }

  Future<void> saveLog(PulseHabitLog log) async {
    await local.putLog(log);
    await _syncLog(log);
  }

  Future<void> deleteLog(String key) async {
    await local.removeLog(key);
    await _deleteLog(key);
  }

  Future<void> saveGoal(PulseGoal goal) async {
    await local.putGoal(goal);
    await _syncGoal(goal);
  }

  Future<void> deleteGoal(String id) async {
    await local.removeGoal(id);
    await _deleteGoal(id);
  }

  Future<void> saveSettings(PulseSettings settings) async {
    final stamped = settings.copyWith(updatedAt: DateTime.now());
    await local.putSettings(stamped);
    await _syncSettings(stamped);
  }

  Future<void> _syncHabit(PulseHabit habit) async {
    try {
      await _habits
          .doc(_habitDoc(habit.id))
          .set({
            ...habit.toJson(),
            'ownerUid': userId,
            'ownerEmail': email,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true))
          .timeout(const Duration(seconds: 6));
      await local.clearHabitPending(habit.id);
    } catch (_) {
      // The pending marker stays so a later foreground launch retries it.
    }
  }

  Future<void> _deleteHabit(String id) async {
    try {
      await _habits
          .doc(_habitDoc(id))
          .delete()
          .timeout(const Duration(seconds: 6));
      await local.clearHabitDeleted(id);
    } catch (_) {
      // Retried later.
    }
  }

  Future<void> _syncGoal(PulseGoal goal) async {
    try {
      await _goals
          .doc(_goalDoc(goal.id))
          .set({
            ...goal.toJson(),
            'ownerUid': userId,
            'ownerEmail': email,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true))
          .timeout(const Duration(seconds: 6));
      await local.clearGoalPending(goal.id);
    } catch (_) {
      // Retried later.
    }
  }

  Future<void> _deleteGoal(String id) async {
    try {
      await _goals
          .doc(_goalDoc(id))
          .delete()
          .timeout(const Duration(seconds: 6));
      await local.clearGoalDeleted(id);
    } catch (_) {
      // Retried later.
    }
  }

  Future<void> _syncLog(PulseHabitLog log) async {
    try {
      await _logs
          .doc(_logDoc(log.key))
          .set({
            ...log.toJson(),
            'ownerUid': userId,
            'ownerEmail': email,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true))
          .timeout(const Duration(seconds: 6));
      await local.clearLogPending(log.key);
    } catch (_) {
      // Retried later.
    }
  }

  Future<void> _deleteLog(String key) async {
    try {
      await _logs
          .doc(_logDoc(key))
          .delete()
          .timeout(const Duration(seconds: 6));
      await local.clearLogDeleted(key);
    } catch (_) {
      // Retried later.
    }
  }

  Future<void> _syncSettings(PulseSettings settings) async {
    try {
      await _settings
          .set({
            ...settings.toJson(),
            'ownerUid': userId,
            'ownerEmail': email,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true))
          .timeout(const Duration(seconds: 6));
      await local.clearSettingsPending();
    } catch (_) {
      // Retried later.
    }
  }

  Future<void> retryPending() async {
    final data = await local.load();
    final habits = {for (final habit in data.habits) habit.id: habit};
    final goals = {for (final goal in data.goals) goal.id: goal};

    for (final id in await local.deletedHabits()) {
      await _deleteHabit(id);
    }
    for (final id in await local.pendingHabits()) {
      final habit = habits[id];
      if (habit != null) await _syncHabit(habit);
    }

    for (final id in await local.deletedGoals()) {
      await _deleteGoal(id);
    }
    for (final id in await local.pendingGoals()) {
      final goal = goals[id];
      if (goal != null) await _syncGoal(goal);
    }

    for (final key in await local.deletedLogs()) {
      await _deleteLog(key);
    }
    for (final key in await local.pendingLogs()) {
      final log = data.logs[key];
      if (log != null) await _syncLog(log);
    }

    if (await local.settingsPending()) {
      await _syncSettings(data.settings);
    }
  }

  /// Merges a Drive backup payload into the local store and then syncs it to
  /// Firestore. Records are matched by id/date, so restoring the same backup
  /// twice never creates duplicate records.
  Future<PulseRestoreSummary> applyBackupPayload(
    Map<String, dynamic> payload,
  ) async {
    if (payload['ownerUid'] != userId) {
      throw const FormatException(
        'This backup belongs to a different Google account.',
      );
    }
    final remoteHabits = _parseList(
      payload['habitRecords'] ?? payload['records'],
      PulseHabit.fromJson,
    );
    final remoteGoals = _parseList(payload['goalRecords'], PulseGoal.fromJson);
    final remoteLogs = _parseList(
      payload['logRecords'],
      PulseHabitLog.fromJson,
    );

    final localData = await loadLocal();
    final habits = {for (final habit in localData.habits) habit.id: habit};
    var habitsAdded = 0;
    var habitsUpdated = 0;
    for (final habit in remoteHabits) {
      final existing = habits[habit.id];
      if (existing == null) {
        habitsAdded++;
        habits[habit.id] = habit;
        await local.putHabit(habit);
      } else if (habit.updatedAt.isAfter(existing.updatedAt)) {
        habitsUpdated++;
        habits[habit.id] = habit;
        await local.putHabit(habit);
      }
    }

    final goals = {for (final goal in localData.goals) goal.id: goal};
    var goalsAdded = 0;
    var goalsUpdated = 0;
    for (final goal in remoteGoals) {
      final existing = goals[goal.id];
      if (existing == null) {
        goalsAdded++;
        goals[goal.id] = goal;
        await local.putGoal(goal);
      } else if (goal.updatedAt.isAfter(existing.updatedAt)) {
        goalsUpdated++;
        goals[goal.id] = goal;
        await local.putGoal(goal);
      }
    }

    final logs = {...localData.logs};
    var logsAdded = 0;
    var logsUpdated = 0;
    for (final log in remoteLogs) {
      final existing = logs[log.key];
      if (existing == null) {
        logsAdded++;
        logs[log.key] = log;
        await local.putLog(log);
      } else if (log.updatedAt.isAfter(existing.updatedAt)) {
        logsUpdated++;
        logs[log.key] = log;
        await local.putLog(log);
      }
    }

    var settingsRestored = false;
    final rawSettings = payload['settingsRecord'];
    if (rawSettings is Map) {
      try {
        final remote = PulseSettings.fromJson(_stringMap(rawSettings));
        if (remote.updatedAt.isAfter(localData.settings.updatedAt)) {
          await local.putSettings(remote);
          settingsRestored = true;
        }
      } catch (_) {
        // Settings are optional; the other records still restore.
      }
    }

    await retryPending();
    return PulseRestoreSummary(
      habitsAdded: habitsAdded,
      habitsUpdated: habitsUpdated,
      goalsAdded: goalsAdded,
      goalsUpdated: goalsUpdated,
      logsAdded: logsAdded,
      logsUpdated: logsUpdated,
      settingsRestored: settingsRestored,
    );
  }

  List<T> _parseList<T>(
    Object? value,
    T Function(Map<String, dynamic>) parser,
  ) {
    if (value is! List) return const [];
    final records = <T>[];
    for (final item in value) {
      if (item is! Map) continue;
      try {
        records.add(parser(_stringMap(item)));
      } catch (_) {
        // Skip malformed records.
      }
    }
    return records;
  }

  Map<String, dynamic> _stringMap(Map<dynamic, dynamic> value) =>
      value.map<String, dynamic>((key, item) => MapEntry(key.toString(), item));
}

class _PulseCloudData {
  const _PulseCloudData({
    required this.habits,
    required this.goals,
    required this.logs,
    required this.settings,
  });

  final List<PulseHabit> habits;
  final List<PulseGoal> goals;
  final Map<String, PulseHabitLog> logs;
  final PulseSettings? settings;
}
