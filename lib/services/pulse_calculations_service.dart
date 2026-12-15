import '../models/orbit_pulse.dart';

class PulseDaySummary {
  const PulseDaySummary({
    required this.date,
    required this.scheduled,
    required this.done,
    required this.partial,
    required this.skipped,
  });

  final DateTime date;
  final int scheduled;
  final int done;
  final int partial;
  final int skipped;

  int get unlogged {
    final value = scheduled - done - partial - skipped;
    return value < 0 ? 0 : value;
  }

  bool get isComplete => scheduled > 0 && done >= scheduled;

  double get ratio => scheduled == 0 ? 0 : done / scheduled;
}

class PulseWeekSummary {
  const PulseWeekSummary({
    required this.days,
    required this.scheduled,
    required this.done,
    required this.partial,
    required this.skipped,
  });

  final List<PulseDaySummary> days;
  final int scheduled;
  final int done;
  final int partial;
  final int skipped;

  double get ratio => scheduled == 0 ? 0 : done / scheduled;
}

/// Small, deterministic calculations shared by the UI and the native widget
/// bridge. Unscheduled days are skipped instead of counted as misses.
class PulseCalculations {
  const PulseCalculations._();

  static PulseDaySummary summaryFor(
    PulseData data,
    DateTime date, {
    bool includeArchived = false,
  }) {
    final habits = includeArchived
        ? data.habits.where((habit) => habit.scheduledOn(date)).toList()
        : data.habitsScheduledOn(date);
    var scheduled = 0;
    var done = 0;
    var partial = 0;
    var skipped = 0;
    for (final habit in habits) {
      final state = data.stateFor(habit.id, date);
      // A flexible weekly habit has no fixed scheduled day. It only becomes a
      // counted opportunity on a day it was actually logged, so the calendar
      // never treats the other days of the week as misses.
      if (habit.frequency == PulseHabitFrequency.timesPerWeek &&
          state == null) {
        continue;
      }
      scheduled++;
      switch (state) {
        case PulseLogState.done:
          done++;
        case PulseLogState.partial:
          partial++;
        case PulseLogState.skipped:
          skipped++;
        case null:
          break;
      }
    }
    return PulseDaySummary(
      date: pulseDateOnly(date),
      scheduled: scheduled,
      done: done,
      partial: partial,
      skipped: skipped,
    );
  }

  static int currentStreak(
    PulseData data,
    PulseHabit habit, {
    DateTime? today,
  }) {
    if (habit.archived) return 0;
    final now = pulseDateOnly(today ?? DateTime.now());
    if (habit.frequency == PulseHabitFrequency.timesPerWeek) {
      return _weeklyStreak(data, habit, now);
    }
    final start = pulseDateOnly(habit.startDate);
    var cursor = now;
    if (habit.scheduledOn(cursor) &&
        data.stateFor(habit.id, cursor) != PulseLogState.done) {
      // Today is still in progress; it must not erase yesterday's streak.
      cursor = cursor.subtract(const Duration(days: 1));
    }
    var streak = 0;
    for (var guard = 0; guard < 10000; guard++) {
      if (cursor.isBefore(start)) break;
      if (habit.scheduledOn(cursor)) {
        if (data.stateFor(habit.id, cursor) == PulseLogState.done) {
          streak++;
        } else {
          break;
        }
      }
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  static int longestStreak(
    PulseData data,
    PulseHabit habit, {
    DateTime? today,
  }) {
    if (habit.archived) return 0;
    final now = pulseDateOnly(today ?? DateTime.now());
    if (habit.frequency == PulseHabitFrequency.timesPerWeek) {
      return _longestWeeklyStreak(data, habit, now);
    }
    final start = pulseDateOnly(habit.startDate);
    var run = 0;
    var longest = 0;
    var cursor = start;
    for (var guard = 0; guard < 10000 && !cursor.isAfter(now); guard++) {
      if (habit.scheduledOn(cursor)) {
        if (data.stateFor(habit.id, cursor) == PulseLogState.done) {
          run++;
          if (run > longest) longest = run;
        } else {
          run = 0;
        }
      }
      cursor = cursor.add(const Duration(days: 1));
    }
    return longest;
  }

  static int _weeklyStreak(PulseData data, PulseHabit habit, DateTime today) {
    final target = habit.timesPerWeek.clamp(1, 7);
    var week = pulseWeekStart(today);
    if (_weeklyDoneCount(data, habit, week) < target) {
      week = week.subtract(const Duration(days: 7));
    }
    var streak = 0;
    for (var guard = 0; guard < 520; guard++) {
      if (week.add(const Duration(days: 6)).isBefore(habit.startDate)) break;
      if (_weeklyDoneCount(data, habit, week) >= target) {
        streak++;
      } else {
        break;
      }
      week = week.subtract(const Duration(days: 7));
    }
    return streak;
  }

  static int _longestWeeklyStreak(
    PulseData data,
    PulseHabit habit,
    DateTime today,
  ) {
    final target = habit.timesPerWeek.clamp(1, 7);
    final startWeek = pulseWeekStart(habit.startDate);
    final currentWeek = pulseWeekStart(today);
    var run = 0;
    var longest = 0;
    var week = startWeek;
    for (var guard = 0; guard < 520 && week.isBefore(currentWeek); guard++) {
      if (_weeklyDoneCount(data, habit, week) >= target) {
        run++;
        if (run > longest) longest = run;
      } else {
        run = 0;
      }
      week = week.add(const Duration(days: 7));
    }
    if (_weeklyDoneCount(data, habit, currentWeek) >= target) {
      run++;
      if (run > longest) longest = run;
    }
    return longest;
  }

  static int _weeklyDoneCount(
    PulseData data,
    PulseHabit habit,
    DateTime weekStart,
  ) {
    final start = pulseDateOnly(weekStart);
    var count = 0;
    for (var offset = 0; offset < 7; offset++) {
      final day = start.add(Duration(days: offset));
      if (data.stateFor(habit.id, day) == PulseLogState.done) count++;
    }
    return count;
  }

  /// Percentage of scheduled opportunities completed in the last [days].
  /// Weekly habits use completed weeks instead of individual days so the
  /// result is not distorted by having only a few scheduled sessions.
  static double completionRate(
    PulseData data,
    PulseHabit habit, {
    int days = 30,
    DateTime? today,
  }) {
    if (habit.archived) return 0;
    final now = pulseDateOnly(today ?? DateTime.now());
    if (habit.frequency == PulseHabitFrequency.timesPerWeek) {
      final startWeek = pulseWeekStart(habit.startDate);
      final currentWeek = pulseWeekStart(now);
      var weeks = 0;
      var met = 0;
      var week = startWeek;
      for (var guard = 0; guard < 520 && !week.isAfter(currentWeek); guard++) {
        weeks++;
        if (_weeklyDoneCount(data, habit, week) >=
            habit.timesPerWeek.clamp(1, 7)) {
          met++;
        }
        week = week.add(const Duration(days: 7));
      }
      return weeks == 0 ? 0 : met / weeks;
    }
    final earliest = now.subtract(Duration(days: days - 1));
    final start = pulseDateOnly(habit.startDate).isAfter(earliest)
        ? pulseDateOnly(habit.startDate)
        : earliest;
    var scheduled = 0;
    var done = 0;
    var cursor = start;
    for (var guard = 0; guard < 10000 && !cursor.isAfter(now); guard++) {
      if (habit.scheduledOn(cursor)) {
        scheduled++;
        if (data.stateFor(habit.id, cursor) == PulseLogState.done) done++;
      }
      cursor = cursor.add(const Duration(days: 1));
    }
    return scheduled == 0 ? 0 : done / scheduled;
  }

  static int weeklyDoneCount(
    PulseData data,
    PulseHabit habit, {
    DateTime? today,
  }) => _weeklyDoneCount(data, habit, pulseWeekStart(today ?? DateTime.now()));

  static PulseWeekSummary weekSummary(PulseData data, {DateTime? today}) {
    final now = pulseDateOnly(today ?? DateTime.now());
    final days = <PulseDaySummary>[];
    for (var offset = 6; offset >= 0; offset--) {
      days.add(summaryFor(data, now.subtract(Duration(days: offset))));
    }
    return PulseWeekSummary(
      days: days,
      scheduled: days.fold(0, (sum, day) => sum + day.scheduled),
      done: days.fold(0, (sum, day) => sum + day.done),
      partial: days.fold(0, (sum, day) => sum + day.partial),
      skipped: days.fold(0, (sum, day) => sum + day.skipped),
    );
  }

  static List<PulseDaySummary> monthSummary(PulseData data, DateTime month) {
    final first = DateTime(month.year, month.month);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final today = pulseDateOnly(DateTime.now());
    return List.generate(daysInMonth, (index) {
      final day = first.add(Duration(days: index));
      if (day.isAfter(today)) {
        return PulseDaySummary(
          date: day,
          scheduled: 0,
          done: 0,
          partial: 0,
          skipped: 0,
        );
      }
      return summaryFor(data, day);
    }, growable: false);
  }

  static int activeStreak(PulseData data, {DateTime? today}) {
    var best = 0;
    for (final habit in data.activeHabits) {
      final streak = currentStreak(data, habit, today: today);
      if (streak > best) best = streak;
    }
    return best;
  }

  static int completedToday(PulseData data, {DateTime? today}) =>
      summaryFor(data, today ?? DateTime.now()).done;

  static int scheduledToday(PulseData data, {DateTime? today}) =>
      summaryFor(data, today ?? DateTime.now()).scheduled;
}
