import 'package:flutter/foundation.dart';

/// Date helpers shared by the Period Tracker service. All cycle dates are
/// stored at local midnight so a day always maps to the same calendar cell.
DateTime periodDateOnly(DateTime date) =>
    DateTime(date.year, date.month, date.day);

String periodDateKey(DateTime date) {
  final day = periodDateOnly(date);
  return '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

DateTime? periodDateFromKey(String key) => DateTime.tryParse(key);

bool periodSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

int periodDayDifference(DateTime from, DateTime to) =>
    periodDateOnly(to).difference(periodDateOnly(from)).inDays;

String periodMonthLabel(DateTime date) {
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

String periodShortDate(DateTime date) {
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

enum PeriodFlow { none, light, medium, heavy }

extension PeriodFlowLabel on PeriodFlow {
  String get label => switch (this) {
    PeriodFlow.none => 'None',
    PeriodFlow.light => 'Light',
    PeriodFlow.medium => 'Medium',
    PeriodFlow.heavy => 'Heavy',
  };

  String get id => name;

  static PeriodFlow fromId(String? value) => PeriodFlow.values.firstWhere(
    (flow) => flow.name == value,
    orElse: () => PeriodFlow.none,
  );
}

/// Fixed symptom catalogue. Custom symptoms are stored with their own labels
/// in the same map so insights do not need a separate code path.
const Map<String, String> periodKnownSymptoms = {
  'cramps': 'Cramps',
  'headache': 'Headache',
  'bloating': 'Bloating',
  'acne': 'Acne',
  'fatigue': 'Fatigue',
  'breast_tenderness': 'Breast tenderness',
  'back_pain': 'Back pain',
  'nausea': 'Nausea',
};

const Map<String, String> periodKnownMoods = {
  'happy': 'Happy',
  'calm': 'Calm',
  'sensitive': 'Sensitive',
  'irritable': 'Irritable',
  'low': 'Low',
  'anxious': 'Anxious',
  'energetic': 'Energetic',
  'tired': 'Tired',
};

String periodSymptomLabel(String id) {
  final known = periodKnownSymptoms[id];
  if (known != null) return known;
  final cleaned = id.replaceAll('_', ' ').trim();
  if (cleaned.isEmpty) return 'Symptom';
  return '${cleaned[0].toUpperCase()}${cleaned.substring(1)}';
}

String periodMoodLabel(String id) =>
    periodKnownMoods[id] ?? (id.isEmpty ? 'Mood' : id);

/// A recorded period range. `endDate` is null while the period is still being
/// logged. The record id is the start-date key, which also prevents two
/// periods from starting on the same day.
@immutable
class PeriodCycle {
  const PeriodCycle({
    required this.id,
    required this.startDate,
    this.endDate,
    this.note = '',
    required this.updatedAt,
  });

  final String id;
  final DateTime startDate;
  final DateTime? endDate;
  final String note;
  final DateTime updatedAt;

  DateTime effectiveEnd(DateTime today) {
    final end = endDate;
    if (end != null) return periodDateOnly(end);
    final day = periodDateOnly(today);
    return day.isAfter(startDate) ? day : startDate;
  }

  int durationDays(DateTime today) =>
      periodDayDifference(startDate, effectiveEnd(today)) + 1;

  bool contains(DateTime date, DateTime today) {
    final day = periodDateOnly(date);
    return !day.isBefore(startDate) && !day.isAfter(effectiveEnd(today));
  }

  bool overlaps(PeriodCycle other, DateTime today) {
    final start = startDate;
    final end = effectiveEnd(today);
    final otherStart = other.startDate;
    final otherEnd = other.effectiveEnd(today);
    return !end.isBefore(otherStart) && !otherEnd.isBefore(start);
  }

  PeriodCycle copyWith({
    DateTime? startDate,
    DateTime? endDate,
    bool clearEnd = false,
    String? note,
    DateTime? updatedAt,
  }) {
    final nextStart = startDate == null
        ? this.startDate
        : periodDateOnly(startDate);
    return PeriodCycle(
      id: periodDateKey(nextStart),
      startDate: nextStart,
      endDate: clearEnd
          ? null
          : (endDate == null ? this.endDate : periodDateOnly(endDate)),
      note: note ?? this.note,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'startDate': periodDateKey(startDate),
    'endDate': endDate == null ? null : periodDateKey(endDate!),
    'note': note,
    'updatedAtMs': updatedAt.millisecondsSinceEpoch,
  };

  factory PeriodCycle.fromJson(Map<String, dynamic> data) {
    final start = periodDateFromKey('${data['startDate'] ?? ''}');
    if (start == null) {
      throw const FormatException('A period record is missing its start date.');
    }
    final end = periodDateFromKey('${data['endDate'] ?? ''}');
    if (end != null && end.isBefore(start)) {
      throw const FormatException('A period record ends before it starts.');
    }
    final updated = data['updatedAtMs'];
    return PeriodCycle(
      id: periodDateKey(start),
      startDate: periodDateOnly(start),
      endDate: end == null ? null : periodDateOnly(end),
      note: (data['note'] as String?) ?? '',
      updatedAt: updated is num
          ? DateTime.fromMillisecondsSinceEpoch(updated.toInt())
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// One editable daily entry. Logs are independent of cycles: a user can log
/// symptoms, mood or flow on any day, including days outside a period range.
@immutable
class PeriodDayLog {
  const PeriodDayLog({
    required this.date,
    this.flow = PeriodFlow.none,
    this.symptoms = const {},
    this.mood = '',
    this.medication = '',
    this.notes = '',
    required this.updatedAt,
  });

  final DateTime date;
  final PeriodFlow flow;

  /// Symptom id to intensity, where 1 is mild, 2 moderate and 3 severe.
  final Map<String, int> symptoms;
  final String mood;
  final String medication;
  final String notes;
  final DateTime updatedAt;

  String get dateKey => periodDateKey(date);

  bool get isEmpty =>
      flow == PeriodFlow.none &&
      symptoms.isEmpty &&
      mood.isEmpty &&
      medication.trim().isEmpty &&
      notes.trim().isEmpty;

  List<String> get symptomLabels => symptoms.entries
      .where((entry) => entry.value > 0)
      .map((entry) => periodSymptomLabel(entry.key))
      .toList(growable: false);

  PeriodDayLog copyWith({
    DateTime? date,
    PeriodFlow? flow,
    Map<String, int>? symptoms,
    String? mood,
    String? medication,
    String? notes,
    DateTime? updatedAt,
  }) => PeriodDayLog(
    date: date ?? this.date,
    flow: flow ?? this.flow,
    symptoms: symptoms ?? this.symptoms,
    mood: mood ?? this.mood,
    medication: medication ?? this.medication,
    notes: notes ?? this.notes,
    updatedAt: updatedAt ?? DateTime.now(),
  );

  Map<String, Object?> toJson() => {
    'date': dateKey,
    'flow': flow.name,
    'symptoms': symptoms,
    'mood': mood,
    'medication': medication,
    'notes': notes,
    'updatedAtMs': updatedAt.millisecondsSinceEpoch,
  };

  factory PeriodDayLog.fromJson(Map<String, dynamic> data) {
    final date = periodDateFromKey('${data['date'] ?? ''}');
    if (date == null) {
      throw const FormatException('A daily log is missing its date.');
    }
    final rawSymptoms = data['symptoms'];
    final symptoms = <String, int>{};
    if (rawSymptoms is Map) {
      for (final entry in rawSymptoms.entries) {
        final key = entry.key.toString();
        final value = entry.value;
        if (key.isEmpty || value is! num) continue;
        final intensity = value.toInt().clamp(1, 3);
        if (intensity > 0) symptoms[key] = intensity;
      }
    }
    final updated = data['updatedAtMs'];
    return PeriodDayLog(
      date: periodDateOnly(date),
      flow: PeriodFlowLabel.fromId(data['flow'] as String?),
      symptoms: symptoms,
      mood: (data['mood'] as String?) ?? '',
      medication: (data['medication'] as String?) ?? '',
      notes: (data['notes'] as String?) ?? '',
      updatedAt: updated is num
          ? DateTime.fromMillisecondsSinceEpoch(updated.toInt())
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

@immutable
class PeriodReminder {
  const PeriodReminder({
    required this.id,
    required this.label,
    required this.hour,
    required this.minute,
    this.enabled = true,
  });

  final String id;
  final String label;
  final int hour;
  final int minute;
  final bool enabled;

  PeriodReminder copyWith({
    String? label,
    int? hour,
    int? minute,
    bool? enabled,
  }) => PeriodReminder(
    id: id,
    label: label ?? this.label,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    enabled: enabled ?? this.enabled,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'hour': hour,
    'minute': minute,
    'enabled': enabled,
  };

  factory PeriodReminder.fromJson(Map<String, dynamic> data) => PeriodReminder(
    id: (data['id'] as String?) ?? 'reminder',
    label: (data['label'] as String?)?.trim().isNotEmpty == true
        ? data['label'] as String
        : 'Reminder',
    hour: (data['hour'] as num?)?.toInt().clamp(0, 23) ?? 9,
    minute: (data['minute'] as num?)?.toInt().clamp(0, 59) ?? 0,
    enabled: (data['enabled'] as bool?) ?? true,
  );
}

@immutable
class PeriodSettings {
  const PeriodSettings({
    this.cycleLength = 28,
    this.periodLength = 5,
    this.expectedPeriodReminder = false,
    this.expectedDaysBefore = 2,
    this.expectedHour = 9,
    this.expectedMinute = 0,
    this.cycleStartReminder = false,
    this.cycleStartHour = 9,
    this.cycleStartMinute = 0,
    this.dailyLogReminder = false,
    this.dailyLogHour = 20,
    this.dailyLogMinute = 0,
    this.customReminders = const [],
    this.detailedNotifications = false,
    this.updatedAt,
  });

  final int cycleLength;
  final int periodLength;
  final bool expectedPeriodReminder;
  final int expectedDaysBefore;
  final int expectedHour;
  final int expectedMinute;
  final bool cycleStartReminder;
  final int cycleStartHour;
  final int cycleStartMinute;
  final bool dailyLogReminder;
  final int dailyLogHour;
  final int dailyLogMinute;
  final List<PeriodReminder> customReminders;

  /// Off by default so lock-screen notifications never reveal health details.
  final bool detailedNotifications;
  final DateTime? updatedAt;

  PeriodSettings copyWith({
    int? cycleLength,
    int? periodLength,
    bool? expectedPeriodReminder,
    int? expectedDaysBefore,
    int? expectedHour,
    int? expectedMinute,
    bool? cycleStartReminder,
    int? cycleStartHour,
    int? cycleStartMinute,
    bool? dailyLogReminder,
    int? dailyLogHour,
    int? dailyLogMinute,
    List<PeriodReminder>? customReminders,
    bool? detailedNotifications,
    DateTime? updatedAt,
  }) => PeriodSettings(
    cycleLength: (cycleLength ?? this.cycleLength).clamp(20, 45),
    periodLength: (periodLength ?? this.periodLength).clamp(1, 12),
    expectedPeriodReminder:
        expectedPeriodReminder ?? this.expectedPeriodReminder,
    expectedDaysBefore: (expectedDaysBefore ?? this.expectedDaysBefore).clamp(
      0,
      7,
    ),
    expectedHour: (expectedHour ?? this.expectedHour).clamp(0, 23),
    expectedMinute: (expectedMinute ?? this.expectedMinute).clamp(0, 59),
    cycleStartReminder: cycleStartReminder ?? this.cycleStartReminder,
    cycleStartHour: (cycleStartHour ?? this.cycleStartHour).clamp(0, 23),
    cycleStartMinute: (cycleStartMinute ?? this.cycleStartMinute).clamp(0, 59),
    dailyLogReminder: dailyLogReminder ?? this.dailyLogReminder,
    dailyLogHour: (dailyLogHour ?? this.dailyLogHour).clamp(0, 23),
    dailyLogMinute: (dailyLogMinute ?? this.dailyLogMinute).clamp(0, 59),
    customReminders: customReminders ?? this.customReminders,
    detailedNotifications: detailedNotifications ?? this.detailedNotifications,
    updatedAt: updatedAt ?? DateTime.now(),
  );

  static PeriodSettings defaults() => PeriodSettings(updatedAt: DateTime(2000));

  Map<String, Object?> toJson() => {
    'cycleLength': cycleLength,
    'periodLength': periodLength,
    'expectedPeriodReminder': expectedPeriodReminder,
    'expectedDaysBefore': expectedDaysBefore,
    'expectedHour': expectedHour,
    'expectedMinute': expectedMinute,
    'cycleStartReminder': cycleStartReminder,
    'cycleStartHour': cycleStartHour,
    'cycleStartMinute': cycleStartMinute,
    'dailyLogReminder': dailyLogReminder,
    'dailyLogHour': dailyLogHour,
    'dailyLogMinute': dailyLogMinute,
    'customReminders': customReminders.map((item) => item.toJson()).toList(),
    'detailedNotifications': detailedNotifications,
    'updatedAtMs': updatedAt?.millisecondsSinceEpoch,
  };

  factory PeriodSettings.fromJson(Map<String, dynamic> data) {
    final rawReminders = data['customReminders'];
    final reminders = <PeriodReminder>[];
    if (rawReminders is List) {
      for (final item in rawReminders) {
        if (item is Map) {
          reminders.add(
            PeriodReminder.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    final updated = data['updatedAtMs'];
    return PeriodSettings(
      cycleLength: ((data['cycleLength'] as num?)?.toInt() ?? 28).clamp(20, 45),
      periodLength: ((data['periodLength'] as num?)?.toInt() ?? 5).clamp(1, 12),
      expectedPeriodReminder:
          (data['expectedPeriodReminder'] as bool?) ?? false,
      expectedDaysBefore: ((data['expectedDaysBefore'] as num?)?.toInt() ?? 2)
          .clamp(0, 7),
      expectedHour: ((data['expectedHour'] as num?)?.toInt() ?? 9).clamp(0, 23),
      expectedMinute: ((data['expectedMinute'] as num?)?.toInt() ?? 0).clamp(
        0,
        59,
      ),
      cycleStartReminder: (data['cycleStartReminder'] as bool?) ?? false,
      cycleStartHour: ((data['cycleStartHour'] as num?)?.toInt() ?? 9).clamp(
        0,
        23,
      ),
      cycleStartMinute: ((data['cycleStartMinute'] as num?)?.toInt() ?? 0)
          .clamp(0, 59),
      dailyLogReminder: (data['dailyLogReminder'] as bool?) ?? false,
      dailyLogHour: ((data['dailyLogHour'] as num?)?.toInt() ?? 20).clamp(
        0,
        23,
      ),
      dailyLogMinute: ((data['dailyLogMinute'] as num?)?.toInt() ?? 0).clamp(
        0,
        59,
      ),
      customReminders: reminders.take(20).toList(growable: false),
      detailedNotifications: (data['detailedNotifications'] as bool?) ?? false,
      updatedAt: updated is num
          ? DateTime.fromMillisecondsSinceEpoch(updated.toInt())
          : DateTime(2000),
    );
  }
}

/// Snapshot of everything the Period Tracker needs to render.
@immutable
class PeriodData {
  const PeriodData({
    required this.cycles,
    required this.logs,
    required this.settings,
  });

  final List<PeriodCycle> cycles;
  final Map<String, PeriodDayLog> logs;
  final PeriodSettings settings;

  PeriodData copyWith({
    List<PeriodCycle>? cycles,
    Map<String, PeriodDayLog>? logs,
    PeriodSettings? settings,
  }) => PeriodData(
    cycles: cycles ?? this.cycles,
    logs: logs ?? this.logs,
    settings: settings ?? this.settings,
  );

  static PeriodData empty() => PeriodData(
    cycles: const [],
    logs: const {},
    settings: PeriodSettings.defaults(),
  );
}

/// Result of restoring Period Tracker data from a Google Drive backup.
class PeriodRestoreSummary {
  const PeriodRestoreSummary({
    required this.cyclesAdded,
    required this.cyclesUpdated,
    required this.logsAdded,
    required this.logsUpdated,
    required this.settingsRestored,
  });

  final int cyclesAdded;
  final int cyclesUpdated;
  final int logsAdded;
  final int logsUpdated;
  final bool settingsRestored;

  int get total => cyclesAdded + cyclesUpdated + logsAdded + logsUpdated;

  String get message {
    if (total == 0 && !settingsRestored) {
      return 'No newer Period Tracker records were found.';
    }
    final parts = <String>[];
    if (cyclesAdded + cyclesUpdated > 0) {
      parts.add(
        '${cyclesAdded + cyclesUpdated} cycle${cyclesAdded + cyclesUpdated == 1 ? '' : 's'}',
      );
    }
    if (logsAdded + logsUpdated > 0) {
      parts.add(
        '${logsAdded + logsUpdated} daily log${logsAdded + logsUpdated == 1 ? '' : 's'}',
      );
    }
    if (settingsRestored) parts.add('settings');
    return 'Restored ${parts.join(', ')} from Google Drive.';
  }
}
