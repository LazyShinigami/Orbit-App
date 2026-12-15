import 'dart:math';

import 'package:flutter/foundation.dart';

/// Orbit Pulse keeps every date at local midnight. A day therefore maps to the
/// same calendar cell and the same log record everywhere in the app.
DateTime pulseDateOnly(DateTime date) =>
    DateTime(date.year, date.month, date.day);

String pulseDateKey(DateTime date) {
  final day = pulseDateOnly(date);
  return '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

DateTime? pulseDateFromKey(String key) {
  final parsed = DateTime.tryParse(key);
  return parsed == null ? null : pulseDateOnly(parsed);
}

bool pulseSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

int pulseDayDifference(DateTime from, DateTime to) =>
    pulseDateOnly(to).difference(pulseDateOnly(from)).inDays;

/// Monday is 1 and Sunday is 7, matching DateTime.weekday.
DateTime pulseWeekStart(DateTime date) {
  final day = pulseDateOnly(date);
  return day.subtract(Duration(days: day.weekday - 1));
}

String pulseMonthLabel(DateTime date) {
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${months[date.month - 1]} ${date.year}';
}

String pulseShortDate(DateTime date) {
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
  return '${date.day} ${months[date.month - 1]}';
}

String pulseClockLabel(int minutes) {
  final safe = ((minutes % 1440) + 1440) % 1440;
  final hour = safe ~/ 60;
  final minute = safe % 60;
  final suffix = hour >= 12 ? 'PM' : 'AM';
  final hour12 = hour % 12 == 0 ? 12 : hour % 12;
  return '$hour12:${minute.toString().padLeft(2, '0')} $suffix';
}

String pulseWeekdayShort(int weekday) {
  const labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return labels[(weekday - 1).clamp(0, 6)];
}

String pulseNewId(String prefix) {
  final now = DateTime.now().microsecondsSinceEpoch;
  final random = Random().nextInt(0x7fffffff);
  return '$prefix${now.toRadixString(36)}$random';
}

String pulseLogKey(String habitId, DateTime date) =>
    '$habitId|${pulseDateKey(date)}';

enum PulseHabitFrequency { daily, selectedDays, timesPerWeek }

extension PulseHabitFrequencyInfo on PulseHabitFrequency {
  String get label => switch (this) {
    PulseHabitFrequency.daily => 'Every day',
    PulseHabitFrequency.selectedDays => 'Selected weekdays',
    PulseHabitFrequency.timesPerWeek => 'Times per week',
  };

  String get compactLabel => switch (this) {
    PulseHabitFrequency.daily => 'Daily',
    PulseHabitFrequency.selectedDays => 'Weekdays',
    PulseHabitFrequency.timesPerWeek => 'Weekly',
  };

  static PulseHabitFrequency fromId(String? value) =>
      PulseHabitFrequency.values.firstWhere(
        (item) => item.name == value,
        orElse: () => PulseHabitFrequency.daily,
      );
}

enum PulseLogState { done, partial, skipped }

extension PulseLogStateInfo on PulseLogState {
  String get label => switch (this) {
    PulseLogState.done => 'Done',
    PulseLogState.partial => 'Partial',
    PulseLogState.skipped => 'Skipped',
  };

  String get id => name;

  static PulseLogState? fromId(String? value) {
    for (final state in PulseLogState.values) {
      if (state.name == value) return state;
    }
    return null;
  }
}

@immutable
class PulseHabit {
  const PulseHabit({
    required this.id,
    required this.name,
    this.description = '',
    this.frequency = PulseHabitFrequency.daily,
    this.weekdays = const [1, 2, 3, 4, 5, 6, 7],
    this.timesPerWeek = 3,
    required this.startDate,
    this.target,
    this.unit = '',
    this.goalId,
    this.reminderMinutes = const [],
    this.archived = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String description;
  final PulseHabitFrequency frequency;
  final List<int> weekdays;
  final int timesPerWeek;
  final DateTime startDate;
  final double? target;
  final String unit;
  final String? goalId;
  final List<int> reminderMinutes;
  final bool archived;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get detail {
    switch (frequency) {
      case PulseHabitFrequency.daily:
        return 'Every day';
      case PulseHabitFrequency.selectedDays:
        if (weekdays.isEmpty) return 'No weekdays selected';
        final sorted = [...weekdays]..sort();
        if (sorted.length == 7) return 'Every day';
        if (sorted.length == 5 && sorted.every((day) => day >= 1 && day <= 5)) {
          return 'Weekdays';
        }
        if (sorted.length == 2 && sorted.contains(6) && sorted.contains(7)) {
          return 'Weekends';
        }
        return sorted.map(pulseWeekdayShort).join(' · ');
      case PulseHabitFrequency.timesPerWeek:
        return '$timesPerWeek ${timesPerWeek == 1 ? 'time' : 'times'} per week';
    }
  }

  bool scheduledOn(DateTime date) {
    if (archived) return false;
    final day = pulseDateOnly(date);
    if (day.isBefore(pulseDateOnly(startDate))) return false;
    switch (frequency) {
      case PulseHabitFrequency.daily:
        return true;
      case PulseHabitFrequency.selectedDays:
        return weekdays.contains(day.weekday);
      case PulseHabitFrequency.timesPerWeek:
        return true;
    }
  }

  PulseHabit copyWith({
    String? name,
    String? description,
    PulseHabitFrequency? frequency,
    List<int>? weekdays,
    int? timesPerWeek,
    DateTime? startDate,
    double? target,
    bool clearTarget = false,
    String? unit,
    String? goalId,
    bool clearGoal = false,
    List<int>? reminderMinutes,
    bool? archived,
    DateTime? updatedAt,
  }) => PulseHabit(
    id: id,
    name: name ?? this.name,
    description: description ?? this.description,
    frequency: frequency ?? this.frequency,
    weekdays: weekdays ?? this.weekdays,
    timesPerWeek: timesPerWeek ?? this.timesPerWeek,
    startDate: startDate == null ? this.startDate : pulseDateOnly(startDate),
    target: clearTarget ? null : (target ?? this.target),
    unit: unit ?? this.unit,
    goalId: clearGoal ? null : (goalId ?? this.goalId),
    reminderMinutes: reminderMinutes ?? this.reminderMinutes,
    archived: archived ?? this.archived,
    createdAt: createdAt,
    updatedAt: updatedAt ?? DateTime.now(),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'frequency': frequency.name,
    'weekdays': weekdays,
    'timesPerWeek': timesPerWeek,
    'startDate': pulseDateKey(startDate),
    'target': target,
    'unit': unit,
    'goalId': goalId,
    'reminderMinutes': reminderMinutes,
    'archived': archived,
    'createdAtMs': createdAt.millisecondsSinceEpoch,
    'updatedAtMs': updatedAt.millisecondsSinceEpoch,
  };

  factory PulseHabit.fromJson(Map<String, dynamic> json) {
    final rawDays = json['weekdays'];
    final days = <int>{};
    if (rawDays is List) {
      for (final value in rawDays) {
        final day = value is num ? value.toInt() : int.tryParse('$value');
        if (day != null && day >= 1 && day <= 7) days.add(day);
      }
    }
    final rawReminders = json['reminderMinutes'];
    final reminders = <int>{};
    if (rawReminders is List) {
      for (final value in rawReminders) {
        final minute = value is num ? value.toInt() : int.tryParse('$value');
        if (minute != null && minute >= 0 && minute < 1440) {
          reminders.add(minute);
        }
      }
    }
    final targetValue = json['target'];
    return PulseHabit(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Habit').toString().trim(),
      description: (json['description'] ?? '').toString(),
      frequency: PulseHabitFrequencyInfo.fromId(json['frequency']?.toString()),
      weekdays: days.isEmpty ? const [1, 2, 3, 4, 5, 6, 7] : days.toList(),
      timesPerWeek: _boundedInt(json['timesPerWeek'], 3, 1, 7),
      startDate:
          pulseDateFromKey((json['startDate'] ?? '').toString()) ??
          pulseDateOnly(DateTime.now()),
      target: targetValue is num
          ? targetValue.toDouble()
          : double.tryParse('$targetValue'),
      unit: (json['unit'] ?? '').toString(),
      goalId: _nullableString(json['goalId']),
      reminderMinutes: reminders.toList()..sort(),
      archived: json['archived'] == true,
      createdAt: _dateFromMillis(json['createdAtMs']),
      updatedAt: _dateFromMillis(json['updatedAtMs']),
    );
  }
}

@immutable
class PulseHabitLog {
  const PulseHabitLog({
    required this.habitId,
    required this.date,
    required this.state,
    required this.updatedAt,
  });

  final String habitId;
  final DateTime date;
  final PulseLogState state;
  final DateTime updatedAt;

  String get dateKey => pulseDateKey(date);
  String get key => '$habitId|$dateKey';

  PulseHabitLog copyWith({PulseLogState? state, DateTime? updatedAt}) =>
      PulseHabitLog(
        habitId: habitId,
        date: date,
        state: state ?? this.state,
        updatedAt: updatedAt ?? DateTime.now(),
      );

  Map<String, Object?> toJson() => {
    'habitId': habitId,
    'date': dateKey,
    'status': state.id,
    'updatedAtMs': updatedAt.millisecondsSinceEpoch,
  };

  factory PulseHabitLog.fromJson(Map<String, dynamic> json) {
    final habitId = (json['habitId'] ?? '').toString();
    final date =
        pulseDateFromKey((json['date'] ?? '').toString()) ??
        pulseDateOnly(DateTime.now());
    final state =
        PulseLogStateInfo.fromId(json['status']?.toString()) ??
        PulseLogState.done;
    return PulseHabitLog(
      habitId: habitId,
      date: date,
      state: state,
      updatedAt: _dateFromMillis(json['updatedAtMs']),
    );
  }
}

@immutable
class PulseGoal {
  const PulseGoal({
    required this.id,
    required this.title,
    this.description = '',
    required this.target,
    this.current = 0,
    this.unit = '',
    this.deadline,
    this.milestones = const [25, 50, 75],
    this.reminderMinutes = const [],
    this.archived = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String description;
  final double target;
  final double current;
  final String unit;
  final DateTime? deadline;
  final List<int> milestones;
  final List<int> reminderMinutes;
  final bool archived;
  final DateTime createdAt;
  final DateTime updatedAt;

  double get progress =>
      target <= 0 ? 0 : (current / target).clamp(0.0, 1.0).toDouble();

  int get progressPercent => (progress * 100).round();

  bool get complete => target > 0 && current >= target;

  String get progressLabel {
    final unitText = unit.trim();
    String format(double value) {
      if (value == value.roundToDouble()) return value.round().toString();
      return value.toStringAsFixed(1);
    }

    return '${format(current)} / ${format(target)}'
        '${unitText.isEmpty ? '' : ' $unitText'}';
  }

  bool milestoneReached(int percent) => progressPercent >= percent;

  PulseGoal copyWith({
    String? title,
    String? description,
    double? target,
    double? current,
    String? unit,
    DateTime? deadline,
    bool clearDeadline = false,
    List<int>? milestones,
    List<int>? reminderMinutes,
    bool? archived,
    DateTime? updatedAt,
  }) => PulseGoal(
    id: id,
    title: title ?? this.title,
    description: description ?? this.description,
    target: target ?? this.target,
    current: current ?? this.current,
    unit: unit ?? this.unit,
    deadline: clearDeadline
        ? null
        : (deadline == null ? this.deadline : pulseDateOnly(deadline)),
    milestones: milestones ?? this.milestones,
    reminderMinutes: reminderMinutes ?? this.reminderMinutes,
    archived: archived ?? this.archived,
    createdAt: createdAt,
    updatedAt: updatedAt ?? DateTime.now(),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'target': target,
    'current': current,
    'unit': unit,
    'deadline': deadline == null ? null : pulseDateKey(deadline!),
    'milestones': milestones,
    'reminderMinutes': reminderMinutes,
    'archived': archived,
    'createdAtMs': createdAt.millisecondsSinceEpoch,
    'updatedAtMs': updatedAt.millisecondsSinceEpoch,
  };

  factory PulseGoal.fromJson(Map<String, dynamic> json) {
    final rawMilestones = json['milestones'];
    final milestones = <int>{};
    if (rawMilestones is List) {
      for (final value in rawMilestones) {
        final percent = value is num ? value.toInt() : int.tryParse('$value');
        if (percent != null && percent > 0 && percent < 100) {
          milestones.add(percent);
        }
      }
    }
    final rawReminders = json['reminderMinutes'];
    final reminders = <int>{};
    if (rawReminders is List) {
      for (final value in rawReminders) {
        final minute = value is num ? value.toInt() : int.tryParse('$value');
        if (minute != null && minute >= 0 && minute < 1440) {
          reminders.add(minute);
        }
      }
    }
    final rawTarget = json['target'];
    final rawCurrent = json['current'];
    return PulseGoal(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? 'Goal').toString().trim(),
      description: (json['description'] ?? '').toString(),
      target: _positiveDouble(rawTarget, 1),
      current: _nonNegativeDouble(rawCurrent),
      unit: (json['unit'] ?? '').toString(),
      deadline: pulseDateFromKey((json['deadline'] ?? '').toString()),
      milestones: milestones.isEmpty
          ? const [25, 50, 75]
          : (milestones.toList()..sort()),
      reminderMinutes: reminders.toList()..sort(),
      archived: json['archived'] == true,
      createdAt: _dateFromMillis(json['createdAtMs']),
      updatedAt: _dateFromMillis(json['updatedAtMs']),
    );
  }
}

@immutable
class PulseSettings {
  const PulseSettings({
    this.remindersEnabled = true,
    this.quietHoursEnabled = false,
    this.quietStartMinute = 1320,
    this.quietEndMinute = 420,
    required this.updatedAt,
  });

  final bool remindersEnabled;
  final bool quietHoursEnabled;
  final int quietStartMinute;
  final int quietEndMinute;
  final DateTime updatedAt;

  factory PulseSettings.defaults() =>
      PulseSettings(updatedAt: DateTime.fromMillisecondsSinceEpoch(0));

  PulseSettings copyWith({
    bool? remindersEnabled,
    bool? quietHoursEnabled,
    int? quietStartMinute,
    int? quietEndMinute,
    DateTime? updatedAt,
  }) => PulseSettings(
    remindersEnabled: remindersEnabled ?? this.remindersEnabled,
    quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
    quietStartMinute: quietStartMinute ?? this.quietStartMinute,
    quietEndMinute: quietEndMinute ?? this.quietEndMinute,
    updatedAt: updatedAt ?? DateTime.now(),
  );

  bool isQuietMinute(int minute) {
    if (!quietHoursEnabled) return false;
    final safe = ((minute % 1440) + 1440) % 1440;
    final start = ((quietStartMinute % 1440) + 1440) % 1440;
    final end = ((quietEndMinute % 1440) + 1440) % 1440;
    if (start == end) return false;
    if (start < end) return safe >= start && safe < end;
    return safe >= start || safe < end;
  }

  int shiftOutOfQuietHours(int minute) {
    if (!isQuietMinute(minute)) return minute;
    return ((quietEndMinute % 1440) + 1440) % 1440;
  }

  Map<String, Object?> toJson() => {
    'remindersEnabled': remindersEnabled,
    'quietHoursEnabled': quietHoursEnabled,
    'quietStartMinute': quietStartMinute,
    'quietEndMinute': quietEndMinute,
    'updatedAtMs': updatedAt.millisecondsSinceEpoch,
  };

  factory PulseSettings.fromJson(Map<String, dynamic> json) => PulseSettings(
    remindersEnabled: json['remindersEnabled'] != false,
    quietHoursEnabled: json['quietHoursEnabled'] == true,
    quietStartMinute: _boundedInt(json['quietStartMinute'], 1320, 0, 1439),
    quietEndMinute: _boundedInt(json['quietEndMinute'], 420, 0, 1439),
    updatedAt: _dateFromMillis(json['updatedAtMs']),
  );
}

@immutable
class PulseData {
  PulseData({
    this.habits = const [],
    this.goals = const [],
    this.logs = const {},
    PulseSettings? settings,
  }) : settings = settings ?? PulseSettings.defaults();

  final List<PulseHabit> habits;
  final List<PulseGoal> goals;
  final Map<String, PulseHabitLog> logs;
  final PulseSettings settings;

  static PulseData empty() => PulseData(settings: PulseSettings.defaults());

  List<PulseHabit> get activeHabits =>
      habits.where((habit) => !habit.archived).toList(growable: false);

  List<PulseGoal> get activeGoals =>
      goals.where((goal) => !goal.archived).toList(growable: false);

  PulseHabit? habitById(String id) {
    for (final habit in habits) {
      if (habit.id == id) return habit;
    }
    return null;
  }

  PulseGoal? goalById(String id) {
    for (final goal in goals) {
      if (goal.id == id) return goal;
    }
    return null;
  }

  PulseHabitLog? logFor(String habitId, DateTime date) =>
      logs[pulseLogKey(habitId, date)];

  PulseLogState? stateFor(String habitId, DateTime date) =>
      logFor(habitId, date)?.state;

  List<PulseHabit> habitsScheduledOn(DateTime date) =>
      activeHabits.where((habit) => habit.scheduledOn(date)).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  List<PulseGoal> goalsLinkedTo(PulseHabit habit) {
    final goalId = habit.goalId;
    if (goalId == null) return const [];
    final goal = goalById(goalId);
    return goal == null ? const [] : [goal];
  }
}

int _boundedInt(Object? value, int fallback, int min, int max) {
  final parsed = value is num ? value.toInt() : int.tryParse('$value');
  if (parsed == null) return fallback;
  return parsed.clamp(min, max);
}

double _positiveDouble(Object? value, double fallback) {
  final parsed = value is num ? value.toDouble() : double.tryParse('$value');
  if (parsed == null || parsed <= 0) return fallback;
  return parsed;
}

double _nonNegativeDouble(Object? value) {
  final parsed = value is num ? value.toDouble() : double.tryParse('$value');
  if (parsed == null || parsed < 0) return 0;
  return parsed;
}

String? _nullableString(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

DateTime _dateFromMillis(Object? value) {
  final millis = value is num ? value.toInt() : int.tryParse('$value');
  if (millis == null || millis <= 0) {
    return DateTime.fromMillisecondsSinceEpoch(0);
  }
  return DateTime.fromMillisecondsSinceEpoch(millis);
}
