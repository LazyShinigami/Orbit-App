import '../data/firestore_planner_repository.dart';
import '../models/planner_task.dart';
import 'day_planner_widget_service.dart';

/// Applies edits made in the Android launcher widget to the local planner and
/// the user's Firestore copy.
class PlannerWidgetSyncService {
  const PlannerWidgetSyncService._();

  static Future<Set<DateTime>> mergePending(
    FirestorePlannerRepository repository,
  ) async {
    final changes = await DayPlannerWidgetService.consumePendingChanges();
    if (changes.isEmpty) return const {};

    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final change in changes) {
      final date = change['date']?.toString() ?? '';
      if (DateTime.tryParse(date) == null) continue;
      grouped.putIfAbsent(date, () => []).add(change);
    }

    final affected = <DateTime>{};
    for (final entry in grouped.entries) {
      final date = DateTime.parse(entry.key);
      final local = await repository.loadLocal(date);
      final tasks = [...local.tasks];
      for (final change in entry.value) {
        final type = change['type']?.toString() ?? 'upsert';
        final rawTask = change['task'];
        if (rawTask is! Map) continue;
        final map = Map<String, dynamic>.from(rawTask);
        final id = map['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        if (type == 'delete') {
          tasks.removeWhere((task) => task.id == id);
          continue;
        }
        PlannerTask? task;
        try {
          task = PlannerTask.fromJson(map);
        } on Object {
          continue;
        }
        final index = tasks.indexWhere((item) => item.id == id);
        if (index < 0) {
          tasks.add(task);
        } else {
          tasks[index] = task;
        }
      }
      final merged = PlannerDay(
        intention: local.intention,
        tasks: _uniquePriorityRanks(tasks),
        updatedAt: DateTime.now(),
      );
      await repository.saveLocal(date, merged);
      await repository.sync(date, merged);
      await DayPlannerWidgetService.updateDay(date, merged);
      affected.add(date);
    }
    return affected;
  }

  static List<PlannerTask> _uniquePriorityRanks(List<PlannerTask> tasks) {
    final used = <int>{};
    return tasks
        .map((task) {
          final rank = task.priorityRank;
          if (rank == null) return task;
          if (!used.add(rank)) return task.copyWith(clearPriority: true);
          return task;
        })
        .toList(growable: false);
  }
}
