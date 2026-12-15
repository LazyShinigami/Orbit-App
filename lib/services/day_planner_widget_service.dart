import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/planner_task.dart';

/// Bridge between the Flutter Day Planner and the interactive Android widget.
///
/// The widget keeps a native copy of today's plan so its own buttons can work
/// without opening Flutter. Changes made there are queued and consumed here,
/// merged into the local planner and then synced to Firestore.
class DayPlannerWidgetService {
  static const _channel = MethodChannel(
    'com.orbitvault.app/day-planner/widget-data',
  );
  static const _events = EventChannel('com.orbitvault.app/day-planner/widget');

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> updateDay(DateTime date, PlannerDay day) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('updateDay', {
        'date': _dateKey(date),
        'intention': day.intention,
        'tasks': day.tasks.map((task) => task.toJson()).toList(),
      });
    } on PlatformException {
      // Keep planner editing independent from launcher widget availability.
    } on MissingPluginException {
      // The widget bridge exists on Android only.
    }
  }

  /// Scopes the widget's cached plan to [uid]. Switching accounts clears the
  /// previous account's cached tasks before anything is merged.
  static Future<void> prepareForUser(String uid) async {
    if (!_supported || uid.isEmpty) return;
    try {
      await _channel.invokeMethod<bool>('prepareForUser', {'uid': uid});
    } on PlatformException {
      // Widget data stays as-is if the host cannot answer.
    } on MissingPluginException {
      // Android only.
    }
  }

  /// Clears the widget's cached plan (used on sign-out so account data does
  /// not linger on the launcher).
  static Future<void> clear() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('clear');
    } on PlatformException {
      // Nothing to clear if the host is unavailable.
    } on MissingPluginException {
      // Android only.
    }
  }

  /// Widget-originated edits waiting to be merged into Flutter's local plan.
  static Future<List<Map<String, dynamic>>> consumePendingChanges() async {
    if (!_supported) return const [];
    try {
      final raw = await _channel.invokeMethod<String>('getPendingChanges');
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((change) => Map<String, dynamic>.from(change))
          .toList(growable: false);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    } on FormatException {
      return const [];
    }
  }

  static Future<void> refresh() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('refresh');
    } on PlatformException {
      // No widget placed yet.
    } on MissingPluginException {
      // Android only.
    }
  }

  static Stream<String>? _changes;

  /// Emits `openDayPlanner` when the widget asks to open the screen, and
  /// `changed` whenever the widget edits persistent task records.
  ///
  /// The stream is cached so the app and the planner screen can listen at the
  /// same time without replacing the single platform event channel.
  static Stream<String> get changes {
    if (!_supported) return const Stream.empty();
    return _changes ??= _events.receiveBroadcastStream().map(
      (event) => '$event',
    );
  }

  static String dateKey(DateTime date) => _dateKey(date);

  static String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
