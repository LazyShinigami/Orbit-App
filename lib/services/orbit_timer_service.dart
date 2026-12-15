import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/orbit_timer.dart';

class TimerAlarmSound {
  const TimerAlarmSound({
    required this.uri,
    required this.label,
    required this.silent,
  });

  final String uri;
  final String label;
  final bool silent;

  factory TimerAlarmSound.fromMap(Map<String, dynamic> map) => TimerAlarmSound(
    uri: (map['uri'] as String?) ?? '',
    label: (map['label'] as String?)?.trim().isNotEmpty == true
        ? (map['label'] as String).trim()
        : 'System alarm',
    silent: map['silent'] == true,
  );
}

class TimerAlarmSoundException implements Exception {
  const TimerAlarmSoundException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Bridge to the native Orbit Timer engine.
///
/// The Kotlin engine owns presets, sessions, queues and history. Flutter only
/// renders snapshots and asks the engine to mutate state, so the app, widgets
/// and notifications can never disagree about a countdown.
class OrbitTimerService {
  static const _methods = MethodChannel('com.orbitvault.app/timer');
  static const _events = EventChannel('com.orbitvault.app/timer/events');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Stream<void> get changes {
    if (!supported) return const Stream<void>.empty();
    return _events.receiveBroadcastStream().map((_) {}).handleError((_) {});
  }

  static Future<TimerState> load() async {
    if (!supported) return TimerState.empty;
    try {
      final raw = await _methods.invokeMethod<String>('snapshot');
      return TimerState.fromJsonString(raw ?? '{}');
    } on PlatformException {
      return TimerState.empty;
    } on MissingPluginException {
      return TimerState.empty;
    }
  }

  static Future<void> reconcile() async {
    if (!supported) return;
    await _quiet('reconcile');
  }

  static Future<void> prepareForUser(String uid) async {
    if (!supported || uid.isEmpty) return;
    await _quiet('prepareForUser', {'uid': uid});
  }

  static Future<TimerSession?> startPreset(String presetId) async {
    final raw = await _invokeString('startPreset', {'presetId': presetId});
    return raw == null ? null : _session(raw);
  }

  static Future<TimerSession?> startQueue(String queueId) async {
    final raw = await _invokeString('startQueue', {'queueId': queueId});
    return raw == null ? null : _session(raw);
  }

  static Future<void> pause(String sessionId) =>
      _quiet('pause', {'sessionId': sessionId});

  static Future<void> resume(String sessionId) =>
      _quiet('resume', {'sessionId': sessionId});

  static Future<void> stop(String sessionId) =>
      _quiet('stop', {'sessionId': sessionId});

  static Future<void> reset(String sessionId) =>
      _quiet('reset', {'sessionId': sessionId});

  static Future<void> restart(String sessionId) =>
      _quiet('restart', {'sessionId': sessionId});

  static Future<void> dismiss(String sessionId) =>
      _quiet('dismiss', {'sessionId': sessionId});

  static Future<void> adjust(String sessionId, int deltaSeconds) =>
      _quiet('adjust', {'sessionId': sessionId, 'delta': deltaSeconds});

  static Future<void> advanceQueue(String sessionId) =>
      _quiet('advanceQueue', {'sessionId': sessionId});

  static Future<void> skipStage(String sessionId) =>
      _quiet('skipStage', {'sessionId': sessionId});

  static Future<void> restartStage(String sessionId) =>
      _quiet('restartStage', {'sessionId': sessionId});

  static Future<TimerPreset?> savePreset(TimerPreset preset) async {
    final raw = await _invokeString('savePreset', {
      'json': jsonEncode(preset.toJson()),
    });
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return TimerPreset.fromJson(Map<String, dynamic>.from(decoded));
  }

  static Future<void> deletePreset(String presetId) =>
      _quiet('deletePreset', {'presetId': presetId});

  static Future<TimerPreset?> duplicatePreset(String presetId) async {
    final raw = await _invokeString('duplicatePreset', {'presetId': presetId});
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return TimerPreset.fromJson(Map<String, dynamic>.from(decoded));
  }

  static Future<TimerCategory?> saveCategory(TimerCategory category) async {
    final raw = await _invokeString('saveCategory', {
      'json': jsonEncode(category.toJson()),
    });
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return TimerCategory.fromJson(Map<String, dynamic>.from(decoded));
  }

  static Future<void> deleteCategory(String categoryId) =>
      _quiet('deleteCategory', {'categoryId': categoryId});

  static Future<TimerQueue?> saveQueue(TimerQueue queue) async {
    final raw = await _invokeString('saveQueue', {
      'json': jsonEncode(queue.toJson()),
    });
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return TimerQueue.fromJson(Map<String, dynamic>.from(decoded));
  }

  static Future<void> deleteQueue(String queueId) =>
      _quiet('deleteQueue', {'queueId': queueId});

  static Future<TimerQueue?> duplicateQueue(String queueId) async {
    final raw = await _invokeString('duplicateQueue', {'queueId': queueId});
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return TimerQueue.fromJson(Map<String, dynamic>.from(decoded));
  }

  static Future<void> clearHistory() => _quiet('clearHistory');

  /// Requests POST_NOTIFICATIONS on Android 13+. Returns whether notifications
  /// are currently allowed.
  static Future<bool> ensureNotifications() async {
    if (!supported) return false;
    try {
      return await _methods.invokeMethod<bool>('ensureNotifications') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> ensureExactAlarms() async {
    if (!supported) return true;
    try {
      return await _methods.invokeMethod<bool>('ensureExactAlarms') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> canScheduleExactAlarms() async {
    if (!supported) return true;
    try {
      return await _methods.invokeMethod<bool>('canScheduleExactAlarms') ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Reads the selected system alarm tone used when a timer finishes.
  static Future<TimerAlarmSound> alarmSound() async {
    if (!supported) {
      return const TimerAlarmSound(
        uri: '',
        label: 'System alarm',
        silent: false,
      );
    }
    try {
      final map = await _methods.invokeMapMethod<dynamic, dynamic>(
        'alarmSound',
      );
      return TimerAlarmSound.fromMap(
        map == null ? const {} : Map<String, dynamic>.from(map),
      );
    } on PlatformException {
      return const TimerAlarmSound(
        uri: '',
        label: 'System alarm',
        silent: false,
      );
    } on MissingPluginException {
      return const TimerAlarmSound(
        uri: '',
        label: 'System alarm',
        silent: false,
      );
    }
  }

  /// Opens the Android system alarm-sound picker. Returns null when the user
  /// cancels; a real picker failure is surfaced so the UI can report it.
  static Future<TimerAlarmSound?> pickAlarmSound() async {
    if (!supported) return null;
    try {
      final map = await _methods.invokeMapMethod<dynamic, dynamic>(
        'pickAlarmSound',
      );
      if (map == null) return null;
      return TimerAlarmSound.fromMap(Map<String, dynamic>.from(map));
    } on PlatformException catch (error) {
      throw TimerAlarmSoundException(
        error.message ?? 'Android could not open the alarm sound picker.',
      );
    } on MissingPluginException {
      throw const TimerAlarmSoundException(
        'The alarm sound picker is only available in the Android app.',
      );
    }
  }

  static TimerSession? _session(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return TimerSession.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _invokeString(
    String method, [
    Map<String, dynamic>? arguments,
  ]) async {
    if (!supported) return null;
    try {
      return await _methods.invokeMethod<String>(method, arguments);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<void> _quiet(
    String method, [
    Map<String, dynamic>? arguments,
  ]) async {
    if (!supported) return;
    try {
      await _methods.invokeMethod<dynamic>(method, arguments);
    } on PlatformException {
      // A failed action leaves the persisted engine state untouched.
    } on MissingPluginException {
      // The host is unavailable (e.g. unit tests).
    }
  }
}
