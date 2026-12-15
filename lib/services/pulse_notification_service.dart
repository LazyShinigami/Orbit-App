import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../models/orbit_pulse.dart';
import 'pulse_calculations_service.dart';

/// Contextual Orbit Pulse reminders. Habit and goal reminders are scheduled as
/// a short horizon of one-shot notifications, de-duplicated by source, day and
/// minute, then cancelled before every reschedule.
class PulseNotificationService {
  PulseNotificationService._();

  static final PulseNotificationService instance = PulseNotificationService._();

  static const String _channelId = 'orbit_pulse_reminders';
  static const String _channelName = 'Orbit Pulse reminders';
  static const String _channelDescription =
      'Private reminders for your habits and goals';
  static const int _idBase = 640000000;
  static const int _horizonDays = 14;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _permissionGranted = false;
  String _uid = '';

  bool get isPermissionGranted => _permissionGranted;

  String get _scheduleKey =>
      'orbit_pulse_notification_ids_v1_${Uri.encodeComponent(_uid)}';
  String get _promptedKey =>
      'orbit_pulse_notifications_prompted_v1_${Uri.encodeComponent(_uid)}';

  Future<void> initialize(String uid) async {
    _uid = uid;
    if (_initialized) {
      _permissionGranted = await _checkPermission();
      return;
    }
    _initialized = true;
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const initSettings = InitializationSettings(android: androidSettings);
    await _notifications.initialize(initSettings);
    await _createChannel();
    _permissionGranted = await _checkPermission();
  }

  Future<void> _createChannel() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await _notifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(
            const AndroidNotificationChannel(
              _channelId,
              _channelName,
              description: _channelDescription,
              importance: Importance.defaultImportance,
              enableVibration: false,
              playSound: false,
            ),
          );
    }
  }

  Future<bool> _checkPermission() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final android = _notifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return await android?.areNotificationsEnabled() ?? false;
    }
    return true;
  }

  Future<bool> requestPermission() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final android = _notifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final granted = await android?.requestNotificationsPermission() ?? false;
      _permissionGranted = granted;
      return granted;
    }
    _permissionGranted = true;
    return true;
  }

  Future<bool> hasBeenPrompted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_promptedKey) ?? false;
  }

  Future<void> markPrompted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_promptedKey, true);
  }

  Future<void> reschedule(PulseData data) async {
    if (!_initialized) return;
    await cancelScheduled();
    if (!data.settings.remindersEnabled) return;
    _permissionGranted = await _checkPermission();
    if (!_permissionGranted) return;

    final now = DateTime.now();
    final today = pulseDateOnly(now);
    final ids = <int>[];
    final seen = <String>{};
    var sequence = 0;

    Future<void> schedule({
      required String sourceKey,
      required DateTime when,
      required String title,
      required String body,
    }) async {
      if (!when.isAfter(now)) return;
      if (!seen.add('$sourceKey|${when.toIso8601String()}')) return;
      final id = _idBase + (sequence++ % 900000);
      try {
        await _notifications.zonedSchedule(
          id,
          title,
          body,
          _toTz(when),
          NotificationDetails(
            android: AndroidNotificationDetails(
              _channelId,
              _channelName,
              channelDescription: _channelDescription,
              importance: Importance.defaultImportance,
              priority: Priority.defaultPriority,
              visibility: NotificationVisibility.private,
              category: AndroidNotificationCategory.reminder,
              icon: '@mipmap/ic_launcher',
              playSound: false,
              enableVibration: false,
              onlyAlertOnce: true,
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
        ids.add(id);
      } catch (_) {
        // A reminder failure must not block habit logging.
      }
    }

    for (final habit in data.activeHabits) {
      final minutes = habit.reminderMinutes.toSet().toList()..sort();
      if (minutes.isEmpty) continue;
      for (var offset = 0; offset < _horizonDays; offset++) {
        final day = today.add(Duration(days: offset));
        if (!habit.scheduledOn(day)) continue;
        if (!_shouldPromptHabit(data, habit, day, today)) continue;
        for (final rawMinute in minutes) {
          final minute = data.settings.shiftOutOfQuietHours(rawMinute);
          final when = DateTime(
            day.year,
            day.month,
            day.day,
            minute ~/ 60,
            minute % 60,
          );
          await schedule(
            sourceKey: 'habit:${habit.id}',
            when: when,
            title: 'Orbit Pulse',
            body: 'A moment for ${habit.name}.',
          );
        }
      }
    }

    for (final goal in data.activeGoals) {
      if (goal.complete) continue;
      if (goal.archived) continue;
      final deadline = goal.deadline;
      if (deadline != null && deadline.isBefore(today)) continue;
      final minutes = goal.reminderMinutes.toSet().toList()..sort();
      if (minutes.isEmpty) continue;
      for (var offset = 0; offset < _horizonDays; offset++) {
        final day = today.add(Duration(days: offset));
        if (deadline != null && day.isAfter(deadline)) break;
        for (final rawMinute in minutes) {
          final minute = data.settings.shiftOutOfQuietHours(rawMinute);
          final when = DateTime(
            day.year,
            day.month,
            day.day,
            minute ~/ 60,
            minute % 60,
          );
          await schedule(
            sourceKey: 'goal:${goal.id}',
            when: when,
            title: 'Orbit Pulse',
            body: 'Keep ${goal.title} moving · ${goal.progressPercent}%.',
          );
        }
      }
    }

    await _storeScheduledIds(ids);
  }

  bool _shouldPromptHabit(
    PulseData data,
    PulseHabit habit,
    DateTime day,
    DateTime today,
  ) {
    if (habit.frequency != PulseHabitFrequency.timesPerWeek) return true;
    if (pulseWeekStart(day) != pulseWeekStart(today)) return true;
    return PulseCalculations.weeklyDoneCount(data, habit, today: today) <
        habit.timesPerWeek.clamp(1, 7);
  }

  Future<void> cancelScheduled() async {
    if (!_initialized) return;
    await _cancelIds(_scheduleKey);
  }

  Future<void> cancelForUser(String uid) async {
    await initialize(uid);
    await _cancelIds(_scheduleKey);
  }

  Future<void> _cancelIds(String key) async {
    final preferences = await SharedPreferences.getInstance();
    final ids = (preferences.getStringList(key) ?? const <String>[])
        .map(int.tryParse)
        .whereType<int>();
    for (final id in ids) {
      try {
        await _notifications.cancel(id);
      } catch (_) {
        // Best effort.
      }
    }
    await preferences.remove(key);
  }

  Future<void> _storeScheduledIds(List<int> ids) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setStringList(
      _scheduleKey,
      ids.toSet().map((id) => '$id').toList(),
    );
  }

  tz.TZDateTime _toTz(DateTime dateTime) =>
      tz.TZDateTime.from(dateTime.toUtc(), tz.UTC);
}
