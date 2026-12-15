import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/planner_task.dart';

class LocalPlannerRepository {
  LocalPlannerRepository(String userId)
    : _key = 'orbit_planner_v1_${Uri.encodeComponent(userId)}';

  final String _key;
  String get _pendingKey => '${_key}_pending_sync';
  Map<String, PlannerDay>? _cache;

  Future<Map<String, PlannerDay>> _all() async {
    if (_cache != null) return _cache!;
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_key);
    if (raw == null || raw.isEmpty) return _cache = {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return _cache = decoded.map(
        (key, value) => MapEntry(
          key,
          PlannerDay.fromJson(Map<String, dynamic>.from(value as Map)),
        ),
      );
    } on FormatException {
      return _cache = {};
    } on TypeError {
      return _cache = {};
    }
  }

  Future<PlannerDay> load(DateTime date) async {
    final all = await _all();
    return all[_dateKey(date)] ?? PlannerDay();
  }

  Future<void> save(DateTime date, PlannerDay day) async {
    final all = await _all();
    all[_dateKey(date)] = day;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _key,
      jsonEncode(all.map((key, value) => MapEntry(key, value.toJson()))),
    );
  }

  Future<void> markPending(DateTime date, {required bool pending}) async {
    final preferences = await SharedPreferences.getInstance();
    final pendingDates = (preferences.getStringList(_pendingKey) ?? <String>[])
        .toSet();
    final key = _dateKey(date);
    if (pending) {
      pendingDates.add(key);
    } else {
      pendingDates.remove(key);
    }
    await preferences.setStringList(_pendingKey, pendingDates.toList()..sort());
  }

  Future<List<String>> pendingDates() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getStringList(_pendingKey) ?? const [];
  }

  DateTime? dateFromKey(String key) => DateTime.tryParse(key);

  String dateKey(DateTime date) => _dateKey(date);

  static String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}
