import '../data/firestore_pulse_repository.dart';
import '../models/orbit_pulse.dart';
import 'pulse_widget_service.dart';

/// Applies habit check-ins made from the Android launcher widget to the local
/// repository and the user's Firestore copy.
class PulseWidgetSyncService {
  const PulseWidgetSyncService._();

  static Future<void> mergePending(FirestorePulseRepository repository) async {
    final changes = await PulseWidgetService.consumePendingChanges();
    if (changes.isEmpty) return;

    var data = await repository.loadLocal();
    final affectedHabits = <String>{};
    for (final change in changes) {
      final habitId = (change['habitId'] ?? '').toString();
      final date = pulseDateFromKey((change['date'] ?? '').toString());
      if (habitId.isEmpty || date == null) continue;
      if (data.habitById(habitId) == null) continue;
      final state = PulseLogStateInfo.fromId(change['state']?.toString());
      final key = pulseLogKey(habitId, date);
      if (state == null) {
        if (data.logs.containsKey(key)) {
          await repository.deleteLog(key);
          affectedHabits.add(habitId);
        }
        continue;
      }
      final millis = change['at'] is num
          ? (change['at'] as num).toInt()
          : int.tryParse('${change['at']}') ?? 0;
      final updatedAt = millis > 0
          ? DateTime.fromMillisecondsSinceEpoch(millis)
          : DateTime.now();
      await repository.saveLog(
        PulseHabitLog(
          habitId: habitId,
          date: date,
          state: state,
          updatedAt: updatedAt,
        ),
      );
      affectedHabits.add(habitId);
    }

    await repository.retryPending();
    data = await repository.loadLocal();
    await PulseWidgetService.updateToday(data);
  }
}
