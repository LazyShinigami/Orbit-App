import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/firestore_collections.dart';
import '../models/period_tracker.dart';
import 'local_period_repository.dart';

/// Local-first Period Tracker repository. Reads always come from the local app
/// storage first so the feature works offline; Firestore is used only for the
/// user's own synced copy and for the Drive backup payload.
class FirestorePeriodRepository {
  FirestorePeriodRepository({
    required this.userId,
    required this.email,
    FirebaseFirestore? firestore,
    LocalPeriodRepository? local,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       local = local ?? LocalPeriodRepository(userId);

  final String userId;
  final String email;
  final FirebaseFirestore _firestore;
  final LocalPeriodRepository local;

  CollectionReference<Map<String, dynamic>> get _cycles =>
      _firestore.collection(FirestoreCollections.periodCycles);
  CollectionReference<Map<String, dynamic>> get _logs =>
      _firestore.collection(FirestoreCollections.periodLogs);
  CollectionReference<Map<String, dynamic>> get _settingsCollection =>
      _firestore.collection(FirestoreCollections.periodSettings);
  DocumentReference<Map<String, dynamic>> get _settings =>
      _settingsCollection.doc(userId);

  String _cycleDocId(String id) => '${userId}_$id';
  String _logDocId(String dateKey) => '${userId}_$dateKey';

  Future<PeriodData> loadLocal() async {
    final cycles = await local.loadCycles();
    final logs = await local.loadLogs();
    final settings = await local.loadSettings();
    return PeriodData(cycles: cycles, logs: logs, settings: settings);
  }

  /// Loads the local copy, then reconciles newer cloud records. A cloud error
  /// (offline, rules not published yet) silently keeps the local copy.
  Future<PeriodData> load() async {
    final localData = await loadLocal();
    try {
      final cloud = await _loadCloud();
      if (cloud == null) return localData;
      return await _mergeCloud(localData, cloud);
    } catch (_) {
      return localData;
    }
  }

  Future<PeriodData?> _loadCloud() async {
    final timeout = const Duration(seconds: 4);
    final snapshots = await Future.wait<QuerySnapshot<Map<String, dynamic>>>([
      _cycles.where('ownerUid', isEqualTo: userId).get().timeout(timeout),
      _logs.where('ownerUid', isEqualTo: userId).get().timeout(timeout),
    ]);
    final cycleSnapshot = snapshots[0];
    final logSnapshot = snapshots[1];
    DocumentSnapshot<Map<String, dynamic>>? settingsSnapshot;
    try {
      final settingsQuery = await _settingsCollection
          .where('ownerUid', isEqualTo: userId)
          .limit(1)
          .get()
          .timeout(timeout);
      if (settingsQuery.docs.isNotEmpty) {
        settingsSnapshot = settingsQuery.docs.first;
      }
    } catch (_) {
      // A missing settings document is not an error and must not block cycle
      // or log reconciliation.
      settingsSnapshot = null;
    }

    final cycles = <PeriodCycle>[];
    for (final doc in cycleSnapshot.docs) {
      final data = doc.data();
      if (data['ownerUid'] != userId) continue;
      try {
        cycles.add(PeriodCycle.fromJson(_stringMap(data)));
      } catch (_) {
        // Skip malformed cloud records.
      }
    }
    final logs = <String, PeriodDayLog>{};
    for (final doc in logSnapshot.docs) {
      final data = doc.data();
      if (data['ownerUid'] != userId) continue;
      try {
        final log = PeriodDayLog.fromJson(_stringMap(data));
        logs[log.dateKey] = log;
      } catch (_) {
        // Skip malformed cloud records.
      }
    }
    PeriodSettings? settings;
    if (settingsSnapshot != null && settingsSnapshot.exists) {
      final data = settingsSnapshot.data();
      if (data != null && data['ownerUid'] == userId) {
        try {
          settings = PeriodSettings.fromJson(_stringMap(data));
        } catch (_) {
          settings = null;
        }
      }
    }
    return PeriodData(
      cycles: cycles,
      logs: logs,
      settings: settings ?? PeriodSettings.defaults(),
    );
  }

  Future<PeriodData> _mergeCloud(PeriodData localData, PeriodData cloud) async {
    final deletedCycleIds = (await local.deletedCycles()).toSet();
    final deletedLogKeys = (await local.deletedLogs()).toSet();
    final cycles = {for (final cycle in localData.cycles) cycle.id: cycle};
    for (final cycle in cloud.cycles) {
      if (deletedCycleIds.contains(cycle.id)) continue;
      final existing = cycles[cycle.id];
      if (existing == null || cycle.updatedAt.isAfter(existing.updatedAt)) {
        cycles[cycle.id] = cycle;
        await local.saveCycle(cycle);
      }
    }
    final logs = {...localData.logs};
    for (final entry in cloud.logs.entries) {
      if (deletedLogKeys.contains(entry.key)) continue;
      final existing = logs[entry.key];
      if (existing == null ||
          entry.value.updatedAt.isAfter(existing.updatedAt)) {
        logs[entry.key] = entry.value;
        await local.saveLog(entry.value);
      }
    }
    var settings = localData.settings;
    final localSettingsAt = localData.settings.updatedAt;
    final cloudSettingsAt = cloud.settings.updatedAt;
    if (cloudSettingsAt != null &&
        (localSettingsAt == null || cloudSettingsAt.isAfter(localSettingsAt))) {
      settings = cloud.settings;
      await local.saveSettings(settings);
    }
    final sorted = cycles.values.toList()
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    return PeriodData(cycles: sorted, logs: logs, settings: settings);
  }

  Future<void> saveCycle(PeriodCycle cycle) async {
    await local.saveCycle(cycle);
    await local.markCyclePending(cycle.id);
    await _syncCycle(cycle);
  }

  Future<void> deleteCycle(String id) async {
    await local.deleteCycle(id);
    await local.markCycleDeleted(id);
    await _deleteCycle(id);
  }

  Future<void> saveLog(PeriodDayLog log) async {
    await local.saveLog(log);
    await local.markLogPending(log.dateKey);
    await _syncLog(log);
  }

  Future<void> deleteLog(String dateKey) async {
    await local.deleteLog(dateKey);
    await local.markLogDeleted(dateKey);
    await _deleteLog(dateKey);
  }

  Future<void> saveSettings(PeriodSettings settings) async {
    final stamped = settings.copyWith(updatedAt: DateTime.now());
    await local.saveSettings(stamped);
    await local.markSettingsPending();
    await _syncSettings(stamped);
  }

  Future<void> _syncCycle(PeriodCycle cycle) async {
    try {
      await _cycles
          .doc(_cycleDocId(cycle.id))
          .set({
            ...cycle.toJson(),
            'ownerUid': userId,
            'ownerEmail': email,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true))
          .timeout(const Duration(seconds: 6));
      await local.clearCyclePending(cycle.id);
    } catch (_) {
      // The pending marker stays so a later foreground launch retries it.
    }
  }

  Future<void> _deleteCycle(String id) async {
    try {
      await _cycles
          .doc(_cycleDocId(id))
          .delete()
          .timeout(const Duration(seconds: 6));
      await local.clearCyclePending(id);
    } catch (_) {
      // Retried later.
    }
  }

  Future<void> _syncLog(PeriodDayLog log) async {
    try {
      await _logs
          .doc(_logDocId(log.dateKey))
          .set({
            ...log.toJson(),
            'ownerUid': userId,
            'ownerEmail': email,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true))
          .timeout(const Duration(seconds: 6));
      await local.clearLogPending(log.dateKey);
    } catch (_) {
      // The pending marker stays so a later foreground launch retries it.
    }
  }

  Future<void> _deleteLog(String dateKey) async {
    try {
      await _logs
          .doc(_logDocId(dateKey))
          .delete()
          .timeout(const Duration(seconds: 6));
      await local.clearLogPending(dateKey);
    } catch (_) {
      // Retried later.
    }
  }

  Future<void> _syncSettings(PeriodSettings settings) async {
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
    final deletedCycleIds = await local.deletedCycles();
    for (final id in deletedCycleIds) {
      await _deleteCycle(id);
    }
    final cycles = await local.loadCycles();
    final byId = {for (final cycle in cycles) cycle.id: cycle};
    for (final id in await local.pendingCycles()) {
      final cycle = byId[id];
      if (cycle != null) await _syncCycle(cycle);
    }

    final deletedLogs = await local.deletedLogs();
    for (final dateKey in deletedLogs) {
      await _deleteLog(dateKey);
    }
    final logs = await local.loadLogs();
    for (final dateKey in await local.pendingLogs()) {
      final log = logs[dateKey];
      if (log != null) await _syncLog(log);
    }

    if (await local.settingsPending()) {
      await _syncSettings(await local.loadSettings());
    }
  }

  Future<int> cycleCount() async {
    try {
      final snapshot = await _cycles
          .where('ownerUid', isEqualTo: userId)
          .count()
          .get()
          .timeout(const Duration(seconds: 4));
      return snapshot.count ?? 0;
    } catch (_) {
      return (await local.loadCycles()).length;
    }
  }

  /// Merges a Drive backup payload into the local store and then syncs it to
  /// Firestore. Records are matched by id/date, so restoring the same backup
  /// twice never creates duplicates.
  Future<PeriodRestoreSummary> applyBackupPayload(
    Map<String, dynamic> payload,
  ) async {
    if (payload['ownerUid'] != userId) {
      throw const FormatException(
        'This backup belongs to a different Google account.',
      );
    }
    final rawCycles = payload['cycleRecords'] ?? payload['records'];
    final remoteCycles = <PeriodCycle>[];
    if (rawCycles is List) {
      for (final item in rawCycles) {
        if (item is Map) {
          try {
            remoteCycles.add(PeriodCycle.fromJson(_stringMap(item)));
          } catch (_) {
            // Skip malformed records.
          }
        }
      }
    }
    final rawLogs = payload['logRecords'];
    final remoteLogs = <PeriodDayLog>[];
    if (rawLogs is List) {
      for (final item in rawLogs) {
        if (item is Map) {
          try {
            remoteLogs.add(PeriodDayLog.fromJson(_stringMap(item)));
          } catch (_) {
            // Skip malformed records.
          }
        }
      }
    }
    Map<String, dynamic>? remoteSettings;
    final rawSettings = payload['settingsRecord'];
    if (rawSettings is Map) {
      remoteSettings = _stringMap(rawSettings);
    }

    final localData = await loadLocal();
    final byId = {for (final cycle in localData.cycles) cycle.id: cycle};
    var cyclesAdded = 0;
    var cyclesUpdated = 0;
    for (final cycle in remoteCycles) {
      final existing = byId[cycle.id];
      if (existing == null) {
        cyclesAdded++;
        byId[cycle.id] = cycle;
        await local.saveCycle(cycle);
        await local.markCyclePending(cycle.id);
      } else if (cycle.updatedAt.isAfter(existing.updatedAt)) {
        cyclesUpdated++;
        byId[cycle.id] = cycle;
        await local.saveCycle(cycle);
        await local.markCyclePending(cycle.id);
      }
    }

    final logs = {...localData.logs};
    var logsAdded = 0;
    var logsUpdated = 0;
    for (final log in remoteLogs) {
      final existing = logs[log.dateKey];
      if (existing == null) {
        logsAdded++;
        logs[log.dateKey] = log;
        await local.saveLog(log);
        await local.markLogPending(log.dateKey);
      } else if (log.updatedAt.isAfter(existing.updatedAt)) {
        logsUpdated++;
        logs[log.dateKey] = log;
        await local.saveLog(log);
        await local.markLogPending(log.dateKey);
      }
    }

    var settingsRestored = false;
    if (remoteSettings != null) {
      final remote = PeriodSettings.fromJson(remoteSettings);
      final localAt = localData.settings.updatedAt;
      if (remote.updatedAt != null &&
          (localAt == null || remote.updatedAt!.isAfter(localAt))) {
        await local.saveSettings(remote);
        await local.markSettingsPending();
        settingsRestored = true;
      }
    }

    await retryPending();
    return PeriodRestoreSummary(
      cyclesAdded: cyclesAdded,
      cyclesUpdated: cyclesUpdated,
      logsAdded: logsAdded,
      logsUpdated: logsUpdated,
      settingsRestored: settingsRestored,
    );
  }

  static Map<String, dynamic> _stringMap(Map<dynamic, dynamic> data) {
    final output = <String, dynamic>{};
    for (final entry in data.entries) {
      output[entry.key.toString()] = entry.value;
    }
    return output;
  }
}
