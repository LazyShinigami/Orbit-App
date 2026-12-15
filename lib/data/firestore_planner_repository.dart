import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/firestore_collections.dart';
import '../models/planner_task.dart';
import 'local_planner_repository.dart';

/// Local data stays immediately available; Firestore sync runs in the background.
class FirestorePlannerRepository {
  FirestorePlannerRepository({
    required this.userId,
    required this.email,
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       local = LocalPlannerRepository(userId);

  final String userId;
  final String email;
  final FirebaseFirestore _firestore;
  final LocalPlannerRepository local;

  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection(FirestoreCollections.planner);

  DocumentReference<Map<String, dynamic>> _document(DateTime date) =>
      _collection.doc('${userId}_${local.dateKey(date)}');

  Future<PlannerDay> loadLocal(DateTime date) => local.load(date);

  Future<PlannerDay?> loadNewerCloudCopy(DateTime date) async {
    if ((await local.pendingDates()).contains(local.dateKey(date))) return null;
    try {
      final snapshot = await _document(
        date,
      ).get().timeout(const Duration(seconds: 3));
      if (!snapshot.exists) return null;
      final data = snapshot.data();
      if (data == null || data['ownerUid'] != userId) return null;
      final cloudDay = _fromCloud(data);
      final localDay = await local.load(date);
      if (!cloudDay.updatedAt.isAfter(localDay.updatedAt)) return null;
      await local.save(date, cloudDay);
      return cloudDay;
    } catch (_) {
      // Offline or permission errors leave the local planner available.
      return null;
    }
  }

  Future<void> saveLocal(DateTime date, PlannerDay day) async {
    await local.save(date, day);
    await local.markPending(date, pending: true);
  }

  Future<bool> sync(DateTime date, PlannerDay day) async {
    try {
      await _document(date).set({
        'ownerUid': userId,
        'ownerEmail': email,
        'date': local.dateKey(date),
        'intention': day.intention,
        'tasks': day.tasks.map((task) => task.toJson()).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await local.markPending(date, pending: false);
      return true;
    } catch (_) {
      // Queue remains on device; a later foreground launch retries it.
      return false;
    }
  }

  Future<void> retryPending() async {
    for (final key in await local.pendingDates()) {
      final date = local.dateFromKey(key);
      if (date == null) {
        final preferences = await local.pendingDates();
        if (preferences.contains(key)) {
          // Ignore malformed keys; they contain no recoverable planner date.
        }
        continue;
      }
      await sync(date, await local.load(date));
    }
  }

  PlannerDay _fromCloud(Map<String, dynamic> data) {
    final rawTasks = data['tasks'] as List<dynamic>? ?? const [];
    final tasks = <PlannerTask>[];
    for (final raw in rawTasks.take(100)) {
      if (raw is Map) {
        try {
          tasks.add(PlannerTask.fromJson(Map<String, dynamic>.from(raw)));
        } catch (_) {
          // Skip malformed task data while preserving the rest of the day.
        }
      }
    }
    final timestamp = data['updatedAt'];
    final updatedAt = timestamp is Timestamp
        ? timestamp.toDate()
        : DateTime.fromMillisecondsSinceEpoch(0);
    return PlannerDay(
      intention: (data['intention'] as String? ?? '').trim(),
      tasks: tasks,
      updatedAt: updatedAt,
    );
  }
}
