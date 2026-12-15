import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/orbit_pulse.dart';

/// Local-first Orbit Pulse store. The whole user state is kept in one
/// account-scoped SharedPreferences entry so widget merges and UI edits cannot
/// produce partially written records. Firestore synchronisation is layered on
/// top by [FirestorePulseRepository].
class LocalPulseRepository {
  LocalPulseRepository(String userId)
    : _key = 'orbit_pulse_v1_${Uri.encodeComponent(userId)}';

  final String _key;
  Future<void> _writeTail = Future<void>.value();

  Future<PulseData> load() async {
    final raw = await _read();
    return _toData(raw);
  }

  Future<void> putHabit(PulseHabit habit, {bool pending = true}) =>
      _mutate((raw) {
        final habits = _stringMap(raw['habits']);
        habits[habit.id] = habit.toJson();
        raw['habits'] = habits;
        if (pending) {
          _markPending(raw, 'pendingHabits', habit.id);
          _removeValue(raw, 'deletedHabits', habit.id);
        }
      });

  Future<void> removeHabit(String id, {bool pending = true}) => _mutate((raw) {
    final habits = _stringMap(raw['habits']);
    habits.remove(id);
    raw['habits'] = habits;
    if (pending) {
      _removeValue(raw, 'pendingHabits', id);
      _markPending(raw, 'deletedHabits', id);
    }
  });

  Future<void> putLog(PulseHabitLog log, {bool pending = true}) =>
      _mutate((raw) {
        final logs = _stringMap(raw['logs']);
        logs[log.key] = log.toJson();
        raw['logs'] = logs;
        if (pending) {
          _markPending(raw, 'pendingLogs', log.key);
          _removeValue(raw, 'deletedLogs', log.key);
        }
      });

  Future<void> removeLog(String key, {bool pending = true}) => _mutate((raw) {
    final logs = _stringMap(raw['logs']);
    logs.remove(key);
    raw['logs'] = logs;
    if (pending) {
      _removeValue(raw, 'pendingLogs', key);
      _markPending(raw, 'deletedLogs', key);
    }
  });

  Future<void> putGoal(PulseGoal goal, {bool pending = true}) => _mutate((raw) {
    final goals = _stringMap(raw['goals']);
    goals[goal.id] = goal.toJson();
    raw['goals'] = goals;
    if (pending) {
      _markPending(raw, 'pendingGoals', goal.id);
      _removeValue(raw, 'deletedGoals', goal.id);
    }
  });

  Future<void> removeGoal(String id, {bool pending = true}) => _mutate((raw) {
    final goals = _stringMap(raw['goals']);
    goals.remove(id);
    raw['goals'] = goals;
    if (pending) {
      _removeValue(raw, 'pendingGoals', id);
      _markPending(raw, 'deletedGoals', id);
    }
  });

  Future<void> putSettings(PulseSettings settings, {bool pending = true}) =>
      _mutate((raw) {
        raw['settings'] = settings.toJson();
        if (pending) raw['pendingSettings'] = true;
      });

  Future<Set<String>> pendingHabits() async =>
      _readSet(await _read(), 'pendingHabits');
  Future<Set<String>> deletedHabits() async =>
      _readSet(await _read(), 'deletedHabits');
  Future<Set<String>> pendingLogs() async =>
      _readSet(await _read(), 'pendingLogs');
  Future<Set<String>> deletedLogs() async =>
      _readSet(await _read(), 'deletedLogs');
  Future<Set<String>> pendingGoals() async =>
      _readSet(await _read(), 'pendingGoals');
  Future<Set<String>> deletedGoals() async =>
      _readSet(await _read(), 'deletedGoals');

  Future<bool> settingsPending() async =>
      (await _read())['pendingSettings'] == true;

  Future<void> clearHabitPending(String id) =>
      _clearPending('pendingHabits', id);

  Future<void> clearLogPending(String key) => _clearPending('pendingLogs', key);

  Future<void> clearGoalPending(String id) => _clearPending('pendingGoals', id);

  Future<void> clearSettingsPending() => _mutate((raw) {
    raw['pendingSettings'] = false;
  });

  Future<void> clearHabitDeleted(String id) =>
      _clearPending('deletedHabits', id);

  Future<void> clearLogDeleted(String key) => _clearPending('deletedLogs', key);

  Future<void> clearGoalDeleted(String id) => _clearPending('deletedGoals', id);

  Future<void> _clearPending(String field, String value) =>
      _mutate((raw) => _removeValue(raw, field, value));

  Future<void> _mutate(void Function(Map<String, dynamic> raw) change) {
    final next = _writeTail.then((_) async {
      final raw = await _read();
      change(raw);
      await _write(raw);
    });
    _writeTail = next.catchError((_) {});
    return next;
  }

  Future<Map<String, dynamic>> _read() async {
    final preferences = await SharedPreferences.getInstance();
    final text = preferences.getString(_key);
    if (text == null || text.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        return decoded.map<String, dynamic>(
          (key, value) => MapEntry(key.toString(), value),
        );
      }
    } catch (_) {
      // A corrupt cache falls back to a clean local state instead of blocking
      // the feature. Firestore and Drive remain available for recovery.
    }
    return <String, dynamic>{};
  }

  Future<void> _write(Map<String, dynamic> raw) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_key, jsonEncode(raw));
  }

  PulseData _toData(Map<String, dynamic> raw) {
    final deletedHabits = _readSet(raw, 'deletedHabits');
    final deletedGoals = _readSet(raw, 'deletedGoals');
    final deletedLogs = _readSet(raw, 'deletedLogs');

    final habits = <PulseHabit>[];
    for (final entry in _stringMap(raw['habits']).entries) {
      if (deletedHabits.contains(entry.key)) continue;
      if (entry.value is! Map) continue;
      try {
        habits.add(PulseHabit.fromJson(_stringMap(entry.value)));
      } catch (_) {
        // Skip malformed records while preserving the rest.
      }
    }
    habits.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    final goals = <PulseGoal>[];
    for (final entry in _stringMap(raw['goals']).entries) {
      if (deletedGoals.contains(entry.key)) continue;
      if (entry.value is! Map) continue;
      try {
        goals.add(PulseGoal.fromJson(_stringMap(entry.value)));
      } catch (_) {
        // Skip malformed records.
      }
    }
    goals.sort(
      (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );

    final logs = <String, PulseHabitLog>{};
    for (final entry in _stringMap(raw['logs']).entries) {
      if (deletedLogs.contains(entry.key)) continue;
      if (entry.value is! Map) continue;
      try {
        final log = PulseHabitLog.fromJson(_stringMap(entry.value));
        if (log.habitId.isEmpty) continue;
        logs[entry.key] = log;
      } catch (_) {
        // Skip malformed logs.
      }
    }

    PulseSettings settings = PulseSettings.defaults();
    final rawSettings = raw['settings'];
    if (rawSettings is Map) {
      try {
        settings = PulseSettings.fromJson(_stringMap(rawSettings));
      } catch (_) {
        settings = PulseSettings.defaults();
      }
    }

    return PulseData(
      habits: habits,
      goals: goals,
      logs: logs,
      settings: settings,
    );
  }

  Set<String> _readSet(Map<String, dynamic> raw, String field) {
    final value = raw[field];
    if (value is! List) return <String>{};
    return value
        .map((item) => item?.toString() ?? '')
        .where((item) => item.isNotEmpty)
        .toSet();
  }

  Map<String, dynamic> _stringMap(Object? value) {
    if (value is! Map) return <String, dynamic>{};
    return value.map<String, dynamic>(
      (key, item) => MapEntry(key.toString(), item),
    );
  }

  void _markPending(Map<String, dynamic> raw, String field, String value) {
    final values = _readSet(raw, field)..add(value);
    raw[field] = values.toList(growable: false);
  }

  void _removeValue(Map<String, dynamic> raw, String field, String value) {
    final values = _readSet(raw, field)..remove(value);
    raw[field] = values.toList(growable: false);
  }
}
