import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../models/period_tracker.dart';
import 'period_prediction_service.dart';

/// On-device reminders for the Period Tracker. Lock-screen content is generic
/// by default; detailed text is only used when the user explicitly enables it.
class PeriodNotificationService {
  PeriodNotificationService._();

  static final PeriodNotificationService instance =
      PeriodNotificationService._();

  static const String _channelId = 'orbit_period_reminders';
  static const String _channelName = 'Orbit reminders';
  static const String _channelDescription = 'Private Orbit reminders';
  static const int _idBase = 712000000;
  static const int _dailyHorizonDays = 14;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _permissionGranted = false;
  String _uid = '';

  bool get isPermissionGranted => _permissionGranted;

  String get _scheduleKey =>
      'orbit_period_notification_ids_v1_${Uri.encodeComponent(_uid)}';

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

  String get _promptedKey =>
      'orbit_period_notifications_prompted_v1_${Uri.encodeComponent(_uid)}';

  Future<void> reschedule({
    required PeriodSettings settings,
    required PeriodPrediction prediction,
  }) async {
    if (!_initialized) return;
    await cancelScheduled();
    await _permissionGrantedCheck();
    if (!_permissionGranted) return;

    final ids = <int>[];
    final now = DateTime.now();
    final detailed = settings.detailedNotifications;

    Future<void> schedule({
      required int id,
      required DateTime when,
      required String genericTitle,
      required String genericBody,
      required String detailedTitle,
      required String detailedBody,
    }) async {
      if (!when.isAfter(now)) return;
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: _channelDescription,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          visibility: detailed
              ? NotificationVisibility.public
              : NotificationVisibility.private,
          category: AndroidNotificationCategory.reminder,
          icon: '@mipmap/ic_launcher',
          playSound: false,
          enableVibration: false,
          onlyAlertOnce: true,
        ),
      );
      try {
        await _notifications.zonedSchedule(
          id,
          detailed ? detailedTitle : genericTitle,
          detailed ? detailedBody : genericBody,
          _toTz(when),
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
        ids.add(id);
      } catch (_) {
        // Reminders are optional; a failed schedule must not break logging.
      }
    }

    // Expected period and cycle start for the next few predicted cycles.
    for (var index = 0; index < prediction.predictions.length; index++) {
      final cycle = prediction.predictions[index];
      if (index >= 3) break;
      if (settings.expectedPeriodReminder) {
        final when = DateTime(
          cycle.periodStart.year,
          cycle.periodStart.month,
          cycle.periodStart.day,
          settings.expectedHour,
          settings.expectedMinute,
        ).subtract(Duration(days: settings.expectedDaysBefore));
        await schedule(
          id: _idBase + index * 10 + 1,
          when: when,
          genericTitle: 'Orbit reminder',
          genericBody: 'A private reminder is ready.',
          detailedTitle: 'Period estimate',
          detailedBody: settings.expectedDaysBefore == 0
              ? 'Your next period is estimated to start today based on your '
                    'recorded cycles.'
              : 'Your next period is estimated in ${settings.expectedDaysBefore} '
                    'day${settings.expectedDaysBefore == 1 ? '' : 's'} based on '
                    'your recorded cycles.',
        );
      }
      if (settings.cycleStartReminder) {
        final when = DateTime(
          cycle.periodStart.year,
          cycle.periodStart.month,
          cycle.periodStart.day,
          settings.cycleStartHour,
          settings.cycleStartMinute,
        );
        await schedule(
          id: _idBase + index * 10 + 2,
          when: when,
          genericTitle: 'Orbit reminder',
          genericBody: 'A private reminder is ready.',
          detailedTitle: 'Cycle start estimate',
          detailedBody:
              'Today is the estimated start of a new cycle. Estimates are not '
              'contraception or medical advice.',
        );
      }
    }

    // Daily logging and custom reminders are scheduled as a short horizon of
    // one-shot notifications. This keeps the wall-clock time correct without
    // depending on a device timezone database.
    if (settings.dailyLogReminder) {
      for (var day = 0; day < _dailyHorizonDays; day++) {
        final when = DateTime(
          now.year,
          now.month,
          now.day,
          settings.dailyLogHour,
          settings.dailyLogMinute,
        ).add(Duration(days: day));
        if (!when.isAfter(now)) continue;
        await schedule(
          id: _idBase + 100 + day,
          when: when,
          genericTitle: 'Orbit reminder',
          genericBody: 'A moment to check in.',
          detailedTitle: 'Daily check-in',
          detailedBody: 'Log symptoms, mood and flow for today if you like.',
        );
      }
    }
    for (final reminder in settings.customReminders) {
      if (!reminder.enabled) continue;
      final base = _idBase + 300 + (reminder.id.hashCode & 0x3ff) * 20;
      for (var day = 0; day < _dailyHorizonDays; day++) {
        final when = DateTime(
          now.year,
          now.month,
          now.day,
          reminder.hour,
          reminder.minute,
        ).add(Duration(days: day));
        if (!when.isAfter(now)) continue;
        await schedule(
          id: base + day,
          when: when,
          genericTitle: 'Orbit reminder',
          genericBody: 'A private reminder is ready.',
          detailedTitle: 'Orbit reminder',
          detailedBody: reminder.label,
        );
      }
    }

    await _storeScheduledIds(ids);
  }

  Future<void> _permissionGrantedCheck() async {
    _permissionGranted = await _checkPermission();
  }

  Future<void> cancelScheduled() async {
    if (!_initialized) return;
    await _cancelIds(_scheduleKey);
  }

  /// Cancels this account's reminders even when Period Tracker was not opened
  /// during the current app session (for example from sign-out).
  Future<void> cancelForUser(String uid) async {
    await initialize(uid);
    await _cancelIds(_scheduleKey);
  }

  Future<void> _cancelIds(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final ids = (prefs.getStringList(key) ?? const <String>[])
        .map(int.tryParse)
        .whereType<int>();
    for (final id in ids) {
      try {
        await _notifications.cancel(id);
      } catch (_) {
        // Best effort.
      }
    }
    await prefs.remove(key);
  }

  Future<void> _storeScheduledIds(List<int> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _scheduleKey,
      ids.toSet().map((id) => '$id').toList(),
    );
  }

  tz.TZDateTime _toTz(DateTime dateTime) =>
      tz.TZDateTime.from(dateTime.toUtc(), tz.UTC);
}
