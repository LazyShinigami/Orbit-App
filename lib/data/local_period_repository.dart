import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/period_tracker.dart';

/// Local-first Period Tracker store. Health data never leaves the device here;
/// Firestore sync and Drive backup are handled by higher layers.
class LocalPeriodRepository {
  LocalPeriodRepository(String userId)
    : _base = 'orbit_period_v1_${Uri.encodeComponent(userId)}';

  final String _base;

  String get _cyclesKey => '${_base}_cycles';
  String get _logsKey => '${_base}_logs';
  String get _settingsKey => '${_base}_settings';
  String get _pendingCycleKey => '${_base}_pending_cycles';
  String get _deletedCycleKey => '${_base}_deleted_cycles';
  String get _pendingLogKey => '${_base}_pending_logs';
  String get _deletedLogKey => '${_base}_deleted_logs';
  String get _pendingSettingsKey => '${_base}_pending_settings';

  Future<List<PeriodCycle>> loadCycles() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_cyclesKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const [];
      final cycles = <PeriodCycle>[];
      for (final value in decoded.values) {
        if (value is Map) {
          try {
            cycles.add(PeriodCycle.fromJson(Map<String, dynamic>.from(value)));
          } catch (_) {
            // Skip malformed records while keeping the rest usable.
          }
        }
      }
      cycles.sort((a, b) => a.startDate.compareTo(b.startDate));
      return cycles;
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, PeriodDayLog>> loadLogs() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_logsKey);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final logs = <String, PeriodDayLog>{};
      for (final entry in decoded.entries) {
        if (entry.value is! Map) continue;
        try {
          final log = PeriodDayLog.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
          logs[log.dateKey] = log;
        } catch (_) {
          // Skip malformed entries.
        }
      }
      return logs;
    } catch (_) {
      return const {};
    }
  }

  Future<PeriodSettings> loadSettings() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_settingsKey);
    if (raw == null || raw.isEmpty) return PeriodSettings.defaults();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return PeriodSettings.defaults();
      return PeriodSettings.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return PeriodSettings.defaults();
    }
  }

  Future<void> saveCycle(PeriodCycle cycle) async {
    final cycles = await loadCycles();
    final next = cycles.where((item) => item.id != cycle.id).toList()
      ..add(cycle)
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    await _writeCycles(next);
  }

  Future<void> deleteCycle(String id) async {
    final cycles = await loadCycles();
    await _writeCycles(
      cycles.where((item) => item.id != id).toList(growable: false),
    );
  }

  Future<void> replaceCycles(List<PeriodCycle> cycles) async {
    final sorted = [...cycles]
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    await _writeCycles(sorted);
  }

  Future<void> saveLog(PeriodDayLog log) async {
    final logs = await loadLogs();
    final next = {...logs, log.dateKey: log};
    await _writeLogs(next);
  }

  Future<void> deleteLog(String dateKey) async {
    final logs = await loadLogs();
    final next = {...logs}..remove(dateKey);
    await _writeLogs(next);
  }

  Future<void> replaceLogs(Map<String, PeriodDayLog> logs) async {
    await _writeLogs(logs);
  }

  Future<void> saveSettings(PeriodSettings settings) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  Future<void> _writeCycles(List<PeriodCycle> cycles) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _cyclesKey,
      jsonEncode({for (final cycle in cycles) cycle.id: cycle.toJson()}),
    );
  }

  Future<void> _writeLogs(Map<String, PeriodDayLog> logs) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _logsKey,
      jsonEncode({
        for (final entry in logs.entries) entry.key: entry.value.toJson(),
      }),
    );
  }

  Future<void> markCyclePending(String id) async {
    final preferences = await SharedPreferences.getInstance();
    final pending =
        (preferences.getStringList(_pendingCycleKey) ?? <String>[]).toSet()
          ..add(id);
    final deleted =
        (preferences.getStringList(_deletedCycleKey) ?? <String>[]).toSet()
          ..remove(id);
    await preferences.setStringList(_pendingCycleKey, pending.toList());
    await preferences.setStringList(_deletedCycleKey, deleted.toList());
  }

  Future<void> markCycleDeleted(String id) async {
    final preferences = await SharedPreferences.getInstance();
    final pending =
        (preferences.getStringList(_pendingCycleKey) ?? <String>[]).toSet()
          ..remove(id);
    final deleted =
        (preferences.getStringList(_deletedCycleKey) ?? <String>[]).toSet()
          ..add(id);
    await preferences.setStringList(_pendingCycleKey, pending.toList());
    await preferences.setStringList(_deletedCycleKey, deleted.toList());
  }

  Future<void> clearCyclePending(String id) async {
    final preferences = await SharedPreferences.getInstance();
    final pending =
        (preferences.getStringList(_pendingCycleKey) ?? <String>[]).toSet()
          ..remove(id);
    final deleted =
        (preferences.getStringList(_deletedCycleKey) ?? <String>[]).toSet()
          ..remove(id);
    await preferences.setStringList(_pendingCycleKey, pending.toList());
    await preferences.setStringList(_deletedCycleKey, deleted.toList());
  }

  Future<void> markLogPending(String dateKey) async {
    final preferences = await SharedPreferences.getInstance();
    final pending =
        (preferences.getStringList(_pendingLogKey) ?? <String>[]).toSet()
          ..add(dateKey);
    final deleted =
        (preferences.getStringList(_deletedLogKey) ?? <String>[]).toSet()
          ..remove(dateKey);
    await preferences.setStringList(_pendingLogKey, pending.toList());
    await preferences.setStringList(_deletedLogKey, deleted.toList());
  }

  Future<void> markLogDeleted(String dateKey) async {
    final preferences = await SharedPreferences.getInstance();
    final pending =
        (preferences.getStringList(_pendingLogKey) ?? <String>[]).toSet()
          ..remove(dateKey);
    final deleted =
        (preferences.getStringList(_deletedLogKey) ?? <String>[]).toSet()
          ..add(dateKey);
    await preferences.setStringList(_pendingLogKey, pending.toList());
    await preferences.setStringList(_deletedLogKey, deleted.toList());
  }

  Future<void> clearLogPending(String dateKey) async {
    final preferences = await SharedPreferences.getInstance();
    final pending =
        (preferences.getStringList(_pendingLogKey) ?? <String>[]).toSet()
          ..remove(dateKey);
    final deleted =
        (preferences.getStringList(_deletedLogKey) ?? <String>[]).toSet()
          ..remove(dateKey);
    await preferences.setStringList(_pendingLogKey, pending.toList());
    await preferences.setStringList(_deletedLogKey, deleted.toList());
  }

  Future<void> markSettingsPending() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_pendingSettingsKey, true);
  }

  Future<void> clearSettingsPending() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_pendingSettingsKey, false);
  }

  Future<List<String>> pendingCycles() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getStringList(_pendingCycleKey) ?? const [];
  }

  Future<List<String>> deletedCycles() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getStringList(_deletedCycleKey) ?? const [];
  }

  Future<List<String>> pendingLogs() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getStringList(_pendingLogKey) ?? const [];
  }

  Future<List<String>> deletedLogs() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getStringList(_deletedLogKey) ?? const [];
  }

  Future<bool> settingsPending() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getBool(_pendingSettingsKey) ?? false;
  }

  Future<void> clearAll() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_cyclesKey);
    await preferences.remove(_logsKey);
    await preferences.remove(_settingsKey);
    await preferences.remove(_pendingCycleKey);
    await preferences.remove(_deletedCycleKey);
    await preferences.remove(_pendingLogKey);
    await preferences.remove(_deletedLogKey);
    await preferences.remove(_pendingSettingsKey);
  }
}
