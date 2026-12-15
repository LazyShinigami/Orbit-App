import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../models/planner_task.dart';

/// Local notification service for Day Planner reminders.
///
/// Requests notification permission once on first Day Planner open after install,
/// then schedules/cancels per-task reminders using flutter_local_notifications.
class PlannerNotificationService {
  PlannerNotificationService._();

  static final PlannerNotificationService instance =
      PlannerNotificationService._();

  static const String _channelId = 'orbit_planner_reminders';
  static const String _channelName = 'Daybook reminders';
  static const String _channelDescription =
      'Reminders for your scheduled day plans';

  static const String _promptedKey = 'planner_notifications_prompted';

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _permissionGranted = false;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const initSettings = InitializationSettings(android: androidSettings);
    await _notifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onNotificationTapped,
    );

    await _createAndroidChannel();
    _permissionGranted = await _checkPermission();
  }

  Future<void> _createAndroidChannel() async {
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
              importance: Importance.high,
              enableVibration: true,
              playSound: true,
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

  /// Whether notification permission has been granted by the user.
  bool get isPermissionGranted => _permissionGranted;

  /// Request notification permission. On Android 13+ this shows the system dialog.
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

  /// Returns true if the first-run permission prompt has already been shown.
  Future<bool> hasBeenPrompted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_promptedKey) ?? false;
  }

  /// Mark the first-run prompt as shown so it is not repeated.
  Future<void> markPrompted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_promptedKey, true);
  }

  /// Schedule a reminder for a timed task on [date].
  Future<void> scheduleTaskReminder(PlannerTask task, DateTime date) async {
    if (!_permissionGranted || task.startMinutes == null || task.done) return;

    final scheduled = DateTime(
      date.year,
      date.month,
      date.day,
      task.startMinutes! ~/ 60,
      task.startMinutes! % 60,
    );
    if (!scheduled.isAfter(DateTime.now())) return;

    const androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDescription,
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
    );

    const details = NotificationDetails(android: androidDetails);

    try {
      await _notifications.zonedSchedule(
        notificationIdFor(date, task),
        'Plan reminder',
        task.title,
        _toTZDateTime(scheduled),
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    } catch (_) {
      // Exact alarms can be disallowed by the system; an inexact reminder is
      // better than silently losing the reminder.
      await _notifications.zonedSchedule(
        notificationIdFor(date, task),
        'Plan reminder',
        task.title,
        _toTZDateTime(scheduled),
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  }

  /// Cancel the reminder for a specific task on a specific date.
  Future<void> cancelTaskReminder(PlannerTask task, DateTime date) async {
    await _notifications.cancel(notificationIdFor(date, task));
  }

  int notificationIdFor(DateTime date, PlannerTask task) {
    final key =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}:${task.id}';
    return key.hashCode & 0x7fffffff;
  }

  /// Cancel all scheduled planner reminders.
  Future<void> cancelAllReminders() async {
    await _notifications.cancelAll();
  }

  void _onNotificationTapped(NotificationResponse details) {
    // Tapping a reminder could open the Day Planner screen; handled by the app.
  }

  tz.TZDateTime _toTZDateTime(DateTime dateTime) {
    final local = tz.TZDateTime.from(dateTime, tz.local);
    return local;
  }
}
