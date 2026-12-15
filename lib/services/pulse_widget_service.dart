import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/orbit_pulse.dart';
import 'pulse_calculations_service.dart';

/// Bridge between Orbit Pulse and the interactive Android widget.
///
/// The widget keeps a small native snapshot of today's habits so its buttons
/// work without Flutter. Every tap is persisted natively and queued; the app
/// merges those changes into the local repository and Firestore when it next
/// becomes active.
class PulseWidgetService {
  static const _channel = MethodChannel(
    'com.orbitvault.app/orbit-pulse/widget-data',
  );
  static const _events = EventChannel('com.orbitvault.app/orbit-pulse/widget');

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Stream<String>? _changes;

  /// Cached so the app shell and the Pulse screen can listen at the same time
  /// without replacing the single platform event channel.
  static Stream<String> get changes {
    if (!_supported) return const Stream.empty();
    return _changes ??= _events.receiveBroadcastStream().map(
      (event) => event.toString(),
    );
  }

  static Future<void> prepareForUser(String uid) async {
    if (!_supported || uid.isEmpty) return;
    try {
      await _channel.invokeMethod<bool>('prepareForUser', {'uid': uid});
    } catch (_) {
      // Widget support is optional; the app remains fully usable.
    }
  }

  static Future<void> clear() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('clear');
    } catch (_) {
      // Best effort.
    }
  }

  static Future<void> refresh() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('refresh');
    } catch (_) {
      // Best effort.
    }
  }

  static Future<void> updateToday(PulseData data, {DateTime? today}) async {
    if (!_supported) return;
    final day = pulseDateOnly(today ?? DateTime.now());
    final habits = data.habitsScheduledOn(day);
    final rows = <Map<String, Object?>>[];
    var done = 0;
    var partial = 0;
    for (final habit in habits) {
      final state = data.stateFor(habit.id, day);
      if (state == PulseLogState.done) done++;
      if (state == PulseLogState.partial) partial++;
      rows.add({
        'id': habit.id,
        'name': habit.name,
        'state': state?.id ?? 'none',
        'streak': PulseCalculations.currentStreak(data, habit, today: day),
      });
    }
    PulseGoal? focusGoal;
    for (final goal in data.activeGoals) {
      if (!goal.complete) {
        focusGoal = goal;
        break;
      }
    }
    try {
      await _channel.invokeMethod<void>('updateToday', {
        'date': pulseDateKey(day),
        'habits': rows,
        'done': done,
        'partial': partial,
        'total': habits.length,
        'streak': PulseCalculations.activeStreak(data, today: day),
        'goal': focusGoal == null
            ? ''
            : '${focusGoal.title} · ${focusGoal.progressPercent}%',
      });
    } catch (_) {
      // A launcher without widget support must not affect the feature.
    }
  }

  static Future<List<Map<String, dynamic>>> consumePendingChanges() async {
    if (!_supported) return const [];
    try {
      final raw = await _channel.invokeMethod<String>('getPendingChanges');
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final changes = <Map<String, dynamic>>[];
      for (final item in decoded) {
        if (item is Map) {
          changes.add(
            item.map<String, dynamic>(
              (key, value) => MapEntry(key.toString(), value),
            ),
          );
        }
      }
      return changes;
    } catch (_) {
      return const [];
    }
  }
}
