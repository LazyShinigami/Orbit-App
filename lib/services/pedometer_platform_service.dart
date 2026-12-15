import 'package:flutter/services.dart';

class PedometerSnapshot {
  const PedometerSnapshot({
    required this.steps,
    required this.distanceMeters,
    required this.goal,
    required this.tracking,
    required this.healthConnected,
    required this.lastHealthSyncMillis,
    required this.stepsAvailable,
    required this.distanceAvailable,
    required this.screenTimeAvailable,
    required this.screenTimeMillis,
  });

  factory PedometerSnapshot.fromMap(Map<Object?, Object?> values) {
    return PedometerSnapshot(
      steps: _intValue(values['steps'], 0),
      distanceMeters: _doubleValue(values['distanceMeters'], 0),
      goal: _intValue(values['goal'], 10000),
      tracking: values['tracking'] == true,
      healthConnected: values['healthConnected'] == true,
      lastHealthSyncMillis: _intValue(values['lastHealthSyncMillis'], 0),
      stepsAvailable: values['stepsAvailable'] == true,
      distanceAvailable: values['distanceAvailable'] == true,
      screenTimeAvailable: values['screenTimeAvailable'] == true,
      screenTimeMillis: _intValue(values['screenTimeMillis'], 0),
    );
  }

  static int _intValue(Object? value, int fallback) =>
      value is num ? value.toInt() : fallback;

  static double _doubleValue(Object? value, double fallback) =>
      value is num ? value.toDouble() : fallback;

  final int steps;
  final double distanceMeters;
  final int goal;
  final bool tracking;
  final bool healthConnected;
  final int lastHealthSyncMillis;
  final bool stepsAvailable;
  final bool distanceAvailable;
  final bool screenTimeAvailable;
  final int screenTimeMillis;
}

class PedometerHistoryDay {
  const PedometerHistoryDay({
    required this.date,
    required this.steps,
    required this.distanceMeters,
    required this.screenTimeMillis,
    required this.stepsAvailable,
    required this.distanceAvailable,
    required this.screenTimeAvailable,
  });

  factory PedometerHistoryDay.fromMap(Map<Object?, Object?> values) {
    return PedometerHistoryDay(
      date: values['date'] as String? ?? '',
      steps: _intValue(values['steps']),
      distanceMeters: _doubleValue(values['distanceMeters']),
      screenTimeMillis: _intValue(values['screenTimeMillis']),
      stepsAvailable: values['stepsAvailable'] == true,
      distanceAvailable: values['distanceAvailable'] == true,
      screenTimeAvailable: values['screenTimeAvailable'] == true,
    );
  }

  final String date;
  final int steps;
  final double distanceMeters;
  final int screenTimeMillis;
  final bool stepsAvailable;
  final bool distanceAvailable;
  final bool screenTimeAvailable;

  PedometerHistoryDay copyWithSnapshot(PedometerSnapshot snapshot) =>
      PedometerHistoryDay(
        date: date,
        steps: snapshot.steps,
        distanceMeters: snapshot.distanceMeters,
        screenTimeMillis: snapshot.screenTimeMillis,
        stepsAvailable: snapshot.stepsAvailable,
        distanceAvailable: snapshot.distanceAvailable,
        screenTimeAvailable: snapshot.screenTimeAvailable,
      );

  static int _intValue(Object? value) => value is num ? value.toInt() : 0;
  static double _doubleValue(Object? value) =>
      value is num ? value.toDouble() : 0;
}

class PedometerPlatformService {
  static const _methods = MethodChannel('com.orbitvault.app/pedometer');
  static const _updates = EventChannel('com.orbitvault.app/pedometer/updates');

  Stream<PedometerSnapshot> get updates => _updates
      .receiveBroadcastStream()
      .where((event) => event is Map)
      .map(
        (event) =>
            PedometerSnapshot.fromMap(Map<Object?, Object?>.from(event as Map)),
      );

  Future<PedometerSnapshot> getSnapshot() async {
    final values = await _methods.invokeMapMethod<Object?, Object?>(
      'getSnapshot',
    );
    if (values == null) {
      throw PlatformException(
        code: 'empty_snapshot',
        message: 'The pedometer did not return a current snapshot.',
      );
    }
    return PedometerSnapshot.fromMap(values);
  }

  Future<List<PedometerHistoryDay>> getHistory({int days = 7}) async {
    final values = await _methods.invokeListMethod<Object?>('getHistory', {
      'days': days,
    });
    return (values ?? const <Object?>[])
        .whereType<Map<Object?, Object?>>()
        .map(PedometerHistoryDay.fromMap)
        .toList(growable: false);
  }

  Future<bool> hasStepCounterSensor() async =>
      await _methods.invokeMethod<bool>('hasStepSensor') ?? false;

  Future<bool> requestActivityRecognitionPermission() async =>
      await _methods.invokeMethod<bool>(
        'requestActivityRecognitionPermission',
      ) ??
      false;

  Future<bool> hasActivityRecognitionPermission() async =>
      await _methods.invokeMethod<bool>('hasActivityRecognitionPermission') ??
      false;

  Future<bool> hasUsageStatsAccess() async =>
      await _methods.invokeMethod<bool>('hasUsageStatsAccess') ?? false;

  Future<void> openUsageStatsSettings() =>
      _methods.invokeMethod<void>('openUsageStatsSettings');

  Future<bool> shouldShowSetup() async =>
      await _methods.invokeMethod<bool>('shouldShowPedometerSetup') ?? true;

  Future<void> markSetupShown() =>
      _methods.invokeMethod<void>('markPedometerSetupShown');

  Future<void> startLiveTracking() =>
      _methods.invokeMethod<void>('startLiveTracking');

  Future<void> stopLiveTracking() =>
      _methods.invokeMethod<void>('stopLiveTracking');

  Future<PedometerSnapshot> syncHealthSummary({
    required int? steps,
    required double? distanceMeters,
  }) async {
    final values = await _methods.invokeMapMethod<Object?, Object?>(
      'syncHealthSummary',
      {'steps': ?steps, 'distanceMeters': ?distanceMeters},
    );
    if (values == null) {
      throw PlatformException(
        code: 'empty_snapshot',
        message: 'The pedometer did not return the synced totals.',
      );
    }
    return PedometerSnapshot.fromMap(values);
  }
}
