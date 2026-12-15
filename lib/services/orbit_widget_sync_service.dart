import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data/firestore_notes_repository.dart';
import '../data/firestore_period_repository.dart';
import '../data/firestore_planner_repository.dart';
import '../data/firestore_pulse_repository.dart';
import '../data/firestore_vault_repository.dart';
import '../models/orbit_pulse.dart';
import '../models/orbit_note.dart';
import '../models/period_tracker.dart';
import '../services/geo_scrapbook_service.dart';
import '../services/orbit_widget_bridge.dart';
import '../services/orbit_timer_service.dart';
import '../services/orbit_wallet_service.dart';
import '../services/pedometer_platform_service.dart';
import '../services/period_prediction_service.dart';
import '../services/polaroid_gallery_service.dart';
import '../services/pulse_calculations_service.dart';

/// Pushes the existing local-first repositories into the native widget cache
/// and applies widget-originated edits back into those same repositories.
///
/// Nothing is stored twice: the native snapshots are disposable summaries and
/// every real change flows through the repositories that already own Firestore
/// sync, offline queues and backup payloads.
class OrbitWidgetSyncService {
  static bool _merging = false;

  static Future<void> syncAll({User? user}) async {
    final signedIn = user ?? FirebaseAuth.instance.currentUser;
    if (signedIn == null) return;
    await OrbitWidgetBridge.prepareForUser(signedIn.uid);
    await OrbitTimerService.prepareForUser(signedIn.uid);
    await _guard(
      () => OrbitWalletService.instance.prepareForUser(signedIn.uid),
    );
    await Future.wait([
      _guard(() => syncNotes(signedIn)),
      _guard(() => syncPlanner(signedIn)),
      _guard(() => syncPulse(signedIn)),
      _guard(() => syncPeriod(signedIn)),
      _guard(() => syncPedometer()),
      _guard(() => syncGeo(signedIn)),
      _guard(() => syncPolaroid(signedIn)),
      _guard(() => syncVault(signedIn)),
    ]);
    await _guard(consumeMutations);
  }

  static Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      // Each service is independent; one failure must not stop the others.
    }
  }

  static Future<void> syncNotes(User user) async {
    final repository = FirestoreNotesRepository(user: user);
    await repository.initialize();
    final notes = await repository.watchNotes().first;
    final payload = [
      for (final note in notes)
        {
          'id': note.id,
          'title': note.title.trim().isEmpty ? 'Untitled note' : note.title,
          'preview': _notePreview(note),
          'updatedAt': note.updatedAt.millisecondsSinceEpoch,
        },
    ];
    await OrbitWidgetBridge.updateSnapshot('notes', {'notes': payload});
  }

  static String _notePreview(OrbitNote note) {
    final text = note.blocks
        .map((block) => block.content.trim())
        .where((value) => value.isNotEmpty)
        .join(' ');
    if (text.isEmpty) return 'No text yet';
    return text.length > 150 ? '${text.substring(0, 150)}…' : text;
  }

  static Future<void> syncPlanner(User user) async {
    final repository = FirestorePlannerRepository(
      userId: user.uid,
      email: user.email ?? '',
    );
    final today = DateUtils.dateOnly(DateTime.now());
    final days = <String, Object?>{};
    final week = <Map<String, Object?>>[];
    for (var offset = 0; offset < 7; offset++) {
      final date = today.add(Duration(days: offset));
      final day = await repository.loadLocal(date);
      final key = _dateKey(date);
      days[key] = {
        'intention': day.intention,
        'tasks': day.tasks.map((task) => task.toJson()).toList(),
        'updatedAt': day.updatedAt.millisecondsSinceEpoch,
      };
      final done = day.tasks.where((task) => task.done).length;
      week.add({
        'date': key,
        'done': done,
        'open': day.tasks.length - done,
        'total': day.tasks.length,
      });
    }
    await OrbitWidgetBridge.updateSnapshot('planner', {
      'today': _dateKey(today),
      'days': days,
      'week': week,
    });
  }

  static Future<void> syncPulse(User user) async {
    final repository = FirestorePulseRepository(
      userId: user.uid,
      email: user.email ?? '',
    );
    final data = await repository.loadLocal();
    final today = pulseDateOnly(DateTime.now());
    final scheduled = data.habitsScheduledOn(today);
    final habits = <Map<String, Object?>>[];
    var done = 0;
    var partial = 0;
    for (final habit in scheduled) {
      final state = data.stateFor(habit.id, today);
      if (state == PulseLogState.done) done++;
      if (state == PulseLogState.partial) partial++;
      habits.add({
        'id': habit.id,
        'name': habit.name,
        'state': state?.id ?? 'none',
        'streak': PulseCalculations.currentStreak(data, habit, today: today),
      });
    }
    final week = <Map<String, Object?>>[];
    for (var offset = 6; offset >= 0; offset--) {
      final date = today.subtract(Duration(days: offset));
      final summary = PulseCalculations.summaryFor(data, date);
      week.add({
        'date': pulseDateKey(date),
        'done': summary.done,
        'total': summary.scheduled,
      });
    }
    await OrbitWidgetBridge.updateSnapshot('habits', {
      'date': pulseDateKey(today),
      'habits': habits,
      'done': done,
      'partial': partial,
      'total': scheduled.length,
      'streak': PulseCalculations.activeStreak(data, today: today),
      'goal': data.activeGoals.isEmpty ? '' : data.activeGoals.first.title,
      'week': week,
    });
  }

  static Future<void> syncPeriod(User user) async {
    final repository = FirestorePeriodRepository(
      userId: user.uid,
      email: user.email ?? '',
    );
    final data = await repository.loadLocal();
    final prediction = PeriodPredictionService.compute(
      cycles: data.cycles,
      settings: data.settings,
    );
    final today = periodDateOnly(DateTime.now());
    final cycleDay = prediction.currentCycleDay;
    final phase = _phase(prediction, cycleDay, today);
    final next = prediction.expectedNextStart;
    await OrbitWidgetBridge.updateSnapshot('period', {
      'phase': phase,
      'cycleDay': cycleDay ?? 0,
      'daysUntil': prediction.daysUntilNext ?? -1,
      'nextPeriodDate': next == null ? '' : periodShortDate(next),
      'averageCycle': prediction.averageCycleLength,
      'periodLength': prediction.averagePeriodDuration,
      'lastStart': prediction.currentCycleStart == null
          ? ''
          : periodShortDate(prediction.currentCycleStart!),
      'loggedToday': data.logs.containsKey(periodDateKey(today)),
    });
  }

  static String _phase(
    PeriodPrediction prediction,
    int? cycleDay,
    DateTime today,
  ) {
    if (cycleDay == null) return 'No data';
    if (cycleDay <= prediction.averagePeriodDuration) return 'Menstrual';
    final fertileStart = prediction.currentFertileStart;
    final fertileEnd = prediction.currentFertileEnd;
    if (fertileStart != null &&
        fertileEnd != null &&
        !today.isBefore(periodDateOnly(fertileStart)) &&
        !today.isAfter(periodDateOnly(fertileEnd))) {
      return 'Fertile window';
    }
    if (cycleDay <= prediction.averageCycleLength / 2) return 'Follicular';
    return 'Luteal';
  }

  static Future<void> syncPedometer() async {
    final service = PedometerPlatformService();
    final snapshot = await service.getSnapshot();
    await OrbitWidgetBridge.updateSnapshot('pedometer', {
      'steps': snapshot.steps,
      'distanceMeters': snapshot.distanceMeters,
      'goal': snapshot.goal,
      'tracking': snapshot.tracking,
      'screenTimeMillis': snapshot.screenTimeMillis,
      'stepsAvailable': snapshot.stepsAvailable,
      'distanceAvailable': snapshot.distanceAvailable,
      'screenTimeAvailable': snapshot.screenTimeAvailable,
    });
  }

  static Future<void> syncGeo(User user) async {
    final service = GeoScrapbookService(user: user);
    await service.initialize();
    final memories = await service.fetchMemories();
    final collections = await service.fetchCollections();
    final places = <String>{};
    final countries = <String>{};
    for (final memory in memories) {
      final place = memory.locationName.trim();
      if (place.isNotEmpty) {
        places.add(place);
        final parts = place.split(',');
        if (parts.length > 1) {
          final country = parts.last.trim();
          if (country.isNotEmpty) countries.add(country);
        }
      }
    }
    final payload = [
      for (final memory in memories.take(12))
        {
          'id': memory.id,
          'title': memory.caption.trim().isEmpty
              ? 'Memory'
              : memory.caption.trim(),
          'place': memory.locationName,
          'date': _shortDate(memory.capturedAt ?? memory.createdAt),
          'imagePath': memory.localThumbResolved,
        },
    ];
    await OrbitWidgetBridge.updateSnapshot('geo', {
      'memories': payload,
      'stats': {
        'memories': memories.length,
        'places': places.length,
        'countries': countries.length,
        'collections': collections.length,
      },
    });
  }

  static Future<void> syncPolaroid(User user) async {
    final gallery = PolaroidGalleryService();
    final recent = await gallery.recent(user.uid);
    final favourites = await gallery.favourites(user.uid);
    await OrbitWidgetBridge.updateSnapshot('polaroid', {
      'recent': recent.map((photo) => photo.toWidgetMap()).toList(),
      'favourites': favourites.map((photo) => photo.toWidgetMap()).toList(),
    });
  }

  static Future<void> syncVault(User user) async {
    final repository = FirestoreVaultRepository(user: user);
    final entries = await repository.watchEntries().first;
    final sorted = [...entries]
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    await OrbitWidgetBridge.updateSnapshot('vault', {
      'entries': [
        for (final entry in sorted.take(12))
          {
            'id': entry.id ?? '',
            'title': entry.title,
            'username': entry.username,
            'category': entry.category,
          },
      ],
    });
  }

  /// Applies queued widget taps to the same repositories the app uses, then
  /// refreshes the affected widget snapshots.
  static Future<void> consumeMutations({User? user}) async {
    if (_merging) return;
    _merging = true;
    try {
      final signedIn = user ?? FirebaseAuth.instance.currentUser;
      if (signedIn == null) return;
      final changes = await OrbitWidgetBridge.takeMutations();
      if (changes.isEmpty) return;
      var plannerChanged = false;
      var pulseChanged = false;
      var periodChanged = false;

      final planner = FirestorePlannerRepository(
        userId: signedIn.uid,
        email: signedIn.email ?? '',
      );
      final pulse = FirestorePulseRepository(
        userId: signedIn.uid,
        email: signedIn.email ?? '',
      );
      final period = FirestorePeriodRepository(
        userId: signedIn.uid,
        email: signedIn.email ?? '',
      );

      for (final change in changes) {
        try {
          final service = change['service']?.toString();
          final action = change['action']?.toString() ?? '';
          final date = DateTime.tryParse(change['date']?.toString() ?? '');
          switch (service) {
            case 'planner':
              if (date == null || action != 'toggle') continue;
              final taskId = change['taskId']?.toString() ?? '';
              if (taskId.isEmpty) continue;
              final day = await planner.loadLocal(date);
              final tasks = [
                for (final task in day.tasks)
                  task.id == taskId ? task.copyWith(done: !task.done) : task,
              ];
              final next = day.copyWith(
                tasks: tasks,
                updatedAt: DateTime.now(),
              );
              await planner.saveLocal(date, next);
              await planner.sync(date, next);
              plannerChanged = true;
            case 'habits':
              if (date == null) continue;
              final habitId = change['habitId']?.toString() ?? '';
              if (habitId.isEmpty) continue;
              final state = PulseLogStateInfo.fromId(
                change['state']?.toString(),
              );
              final key = pulseLogKey(habitId, date);
              if (state == null || change['state'] == 'none') {
                await pulse.deleteLog(key);
              } else {
                await pulse.saveLog(
                  PulseHabitLog(
                    habitId: habitId,
                    date: pulseDateOnly(date),
                    state: state,
                    updatedAt: DateTime.now(),
                  ),
                );
              }
              pulseChanged = true;
            case 'period':
              final day = date ?? DateTime.now();
              if (action == 'startPeriod') {
                final existing = await period.loadLocal();
                final already = existing.cycles.any(
                  (cycle) => cycle.startDate == periodDateOnly(day),
                );
                if (!already) {
                  await period.saveCycle(
                    PeriodCycle(
                      id: periodDateKey(day),
                      startDate: periodDateOnly(day),
                      updatedAt: DateTime.now(),
                    ),
                  );
                }
              } else {
                final existing = await period.loadLocal();
                final key = periodDateKey(day);
                final log =
                    existing.logs[key] ??
                    PeriodDayLog(
                      date: periodDateOnly(day),
                      updatedAt: DateTime.now(),
                    );
                final value = change['value']?.toString() ?? '';
                switch (action) {
                  case 'flow':
                    await period.saveLog(
                      log.copyWith(
                        flow: PeriodFlowLabel.fromId(value),
                        updatedAt: DateTime.now(),
                      ),
                    );
                  case 'mood':
                    await period.saveLog(
                      log.copyWith(mood: value, updatedAt: DateTime.now()),
                    );
                  case 'symptom':
                    if (value.isEmpty) continue;
                    await period.saveLog(
                      log.copyWith(
                        symptoms: {...log.symptoms, value: 2},
                        updatedAt: DateTime.now(),
                      ),
                    );
                }
              }
              periodChanged = true;
          }
        } catch (_) {
          // Put this tap back so a later sync can retry it; the optimistic
          // native snapshot already reflects the user's intent.
          await OrbitWidgetBridge.restoreMutations([change]);
        }
      }

      if (plannerChanged) await _guard(() => syncPlanner(signedIn));
      if (pulseChanged) await _guard(() => syncPulse(signedIn));
      if (periodChanged) await _guard(() => syncPeriod(signedIn));
      await OrbitWidgetBridge.refresh();
    } finally {
      _merging = false;
    }
  }

  static String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static String _shortDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}';
  }
}
