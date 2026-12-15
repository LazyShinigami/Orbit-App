import 'dart:math' as math;

import '../models/period_tracker.dart';

class CycleHistoryEntry {
  const CycleHistoryEntry({
    required this.cycle,
    this.cycleLength,
    this.duration,
  });

  final PeriodCycle cycle;

  /// Days between this start and the next recorded start, when known.
  final int? cycleLength;

  /// Recorded period duration in days, when an end date exists.
  final int? duration;
}

class PredictedCycle {
  const PredictedCycle({
    required this.periodStart,
    required this.periodEnd,
    required this.ovulation,
    required this.fertileStart,
    required this.fertileEnd,
  });

  final DateTime periodStart;
  final DateTime periodEnd;
  final DateTime ovulation;
  final DateTime fertileStart;
  final DateTime fertileEnd;

  bool isPeriodDay(DateTime date) =>
      !date.isBefore(periodStart) && !date.isAfter(periodEnd);

  bool isFertileDay(DateTime date) =>
      !date.isBefore(fertileStart) && !date.isAfter(fertileEnd);

  bool isOvulationDay(DateTime date) => periodSameDay(date, ovulation);
}

/// Deterministic, on-device cycle estimate. The service never writes to
/// Firestore and never calls an external service; the screen re-runs it after
/// every record change so estimates always match the current history.
class PeriodPrediction {
  const PeriodPrediction({
    required this.averageCycleLength,
    required this.averagePeriodDuration,
    required this.shortestCycle,
    required this.longestCycle,
    required this.regularityLabel,
    required this.regularityStdDev,
    required this.recordedCycleCount,
    required this.currentCycleStart,
    required this.currentCycleDay,
    required this.expectedNextStart,
    required this.daysUntilNext,
    required this.lateDays,
    required this.currentOvulation,
    required this.currentFertileStart,
    required this.currentFertileEnd,
    required this.history,
    required this.predictions,
    required this.adaptedToHistory,
  });

  final int averageCycleLength;
  final int averagePeriodDuration;
  final int? shortestCycle;
  final int? longestCycle;
  final String regularityLabel;
  final double? regularityStdDev;
  final int recordedCycleCount;
  final DateTime? currentCycleStart;
  final int? currentCycleDay;

  /// Estimated start of the next period. This may be in the past when a cycle
  /// is running later than the estimate; the UI labels it as an estimate.
  final DateTime? expectedNextStart;
  final int? daysUntilNext;
  final int lateDays;
  final DateTime? currentOvulation;
  final DateTime? currentFertileStart;
  final DateTime? currentFertileEnd;
  final List<CycleHistoryEntry> history;
  final List<PredictedCycle> predictions;
  final bool adaptedToHistory;

  bool get hasCycle => currentCycleStart != null;
  bool get isLate => lateDays > 0;

  String get nextPeriodLabel {
    final next = expectedNextStart;
    if (next == null) return 'Not enough data yet';
    if (lateDays > 0) {
      return 'Estimated ${lateDays == 1 ? 'a day' : '$lateDays days'} later '
          'than predicted · about ${periodShortDate(next)}';
    }
    if (daysUntilNext == 0) return 'Estimated for today';
    if (daysUntilNext == 1) return 'Estimated tomorrow';
    return 'In about $daysUntilNext days · ${periodShortDate(next)}';
  }
}

class PeriodPredictionService {
  const PeriodPredictionService._();

  static int _weightedAverage(List<int> values, int fallback) {
    if (values.isEmpty) return fallback;
    final recent = values.length > 6
        ? values.sublist(values.length - 6)
        : values;
    var weighted = 0.0;
    var total = 0.0;
    for (var index = 0; index < recent.length; index++) {
      final weight = index + 1;
      weighted += recent[index] * weight;
      total += weight;
    }
    return (weighted / total).round();
  }

  static List<int> _plausibleCycleLengths(List<PeriodCycle> cycles) {
    final lengths = <int>[];
    for (var index = 0; index + 1 < cycles.length; index++) {
      final length = periodDayDifference(
        cycles[index].startDate,
        cycles[index + 1].startDate,
      );
      if (length >= 10 && length <= 120) lengths.add(length);
    }
    return lengths;
  }

  static List<int> _recordedDurations(List<PeriodCycle> cycles) {
    final durations = <int>[];
    for (final cycle in cycles) {
      final end = cycle.endDate;
      if (end == null) continue;
      final duration = periodDayDifference(cycle.startDate, end) + 1;
      if (duration >= 1 && duration <= 15) durations.add(duration);
    }
    return durations;
  }

  static double? _standardDeviation(List<int> values) {
    if (values.length < 2) return null;
    final mean = values.reduce((a, b) => a + b) / values.length;
    final variance =
        values
            .map((value) => math.pow(value - mean, 2).toDouble())
            .reduce((a, b) => a + b) /
        values.length;
    return math.sqrt(variance);
  }

  static String _regularityLabel(double? deviation) {
    if (deviation == null) return 'Not enough data';
    if (deviation <= 1.5) return 'Very regular';
    if (deviation <= 3) return 'Regular';
    if (deviation <= 5) return 'Somewhat variable';
    return 'Variable';
  }

  static PeriodPrediction compute({
    required List<PeriodCycle> cycles,
    required PeriodSettings settings,
    DateTime? now,
  }) {
    final today = periodDateOnly(now ?? DateTime.now());
    final sorted = [...cycles]
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    final lengths = _plausibleCycleLengths(sorted);
    final durations = _recordedDurations(sorted);

    final averageCycleLength = _weightedAverage(lengths, settings.cycleLength);
    var averagePeriodDuration = _weightedAverage(
      durations,
      settings.periodLength,
    );
    // A period cannot reasonably run longer than the whole cycle.
    if (averagePeriodDuration >= averageCycleLength - 3) {
      averagePeriodDuration = math.max(1, averageCycleLength - 4);
    }

    final deviation = _standardDeviation(lengths);

    PeriodCycle? current;
    for (final cycle in sorted) {
      if (!cycle.startDate.isAfter(today)) current = cycle;
    }

    DateTime? expectedNextStart;
    int? daysUntilNext;
    var lateDays = 0;
    DateTime? currentOvulation;
    DateTime? currentFertileStart;
    DateTime? currentFertileEnd;

    if (current != null) {
      expectedNextStart = periodDateOnly(
        current.startDate.add(Duration(days: averageCycleLength)),
      );
      daysUntilNext = periodDayDifference(today, expectedNextStart);
      if (daysUntilNext < 0) lateDays = -daysUntilNext;
      currentOvulation = periodDateOnly(
        expectedNextStart.subtract(const Duration(days: 14)),
      );
      currentFertileStart = currentOvulation.subtract(const Duration(days: 5));
      currentFertileEnd = currentOvulation.add(const Duration(days: 1));
    }

    final predictions = <PredictedCycle>[];
    if (expectedNextStart != null) {
      var start = expectedNextStart;
      final limit = today.add(const Duration(days: 400));
      var guard = 0;
      while (!start.isAfter(limit) && guard < 24) {
        final end = start.add(
          Duration(days: math.max(1, averagePeriodDuration) - 1),
        );
        final ovulation = start.subtract(const Duration(days: 14));
        predictions.add(
          PredictedCycle(
            periodStart: start,
            periodEnd: end,
            ovulation: ovulation,
            fertileStart: ovulation.subtract(const Duration(days: 5)),
            fertileEnd: ovulation.add(const Duration(days: 1)),
          ),
        );
        start = periodDateOnly(start.add(Duration(days: averageCycleLength)));
        guard++;
      }
    }

    final history = <CycleHistoryEntry>[];
    for (var index = 0; index < sorted.length; index++) {
      final cycle = sorted[index];
      final length = index + 1 < sorted.length
          ? periodDayDifference(cycle.startDate, sorted[index + 1].startDate)
          : null;
      final end = cycle.endDate;
      history.add(
        CycleHistoryEntry(
          cycle: cycle,
          cycleLength: length != null && length > 0 && length <= 120
              ? length
              : null,
          duration: end == null
              ? null
              : periodDayDifference(cycle.startDate, end) + 1,
        ),
      );
    }

    return PeriodPrediction(
      averageCycleLength: averageCycleLength,
      averagePeriodDuration: averagePeriodDuration,
      shortestCycle: lengths.isEmpty
          ? null
          : lengths.reduce((a, b) => a < b ? a : b),
      longestCycle: lengths.isEmpty
          ? null
          : lengths.reduce((a, b) => a > b ? a : b),
      regularityLabel: _regularityLabel(deviation),
      regularityStdDev: deviation,
      recordedCycleCount: sorted.length,
      currentCycleStart: current?.startDate,
      currentCycleDay: current == null
          ? null
          : periodDayDifference(current.startDate, today) + 1,
      expectedNextStart: expectedNextStart,
      daysUntilNext: daysUntilNext,
      lateDays: lateDays,
      currentOvulation: currentOvulation,
      currentFertileStart: currentFertileStart,
      currentFertileEnd: currentFertileEnd,
      history: history,
      predictions: predictions,
      adaptedToHistory: lengths.isNotEmpty || durations.isNotEmpty,
    );
  }

  static Map<String, int> symptomFrequency(Iterable<PeriodDayLog> logs) {
    final counts = <String, int>{};
    for (final log in logs) {
      for (final entry in log.symptoms.entries) {
        if (entry.value <= 0) continue;
        counts[entry.key] = (counts[entry.key] ?? 0) + 1;
      }
    }
    return counts;
  }

  static Map<String, int> moodCounts(Iterable<PeriodDayLog> logs) {
    final counts = <String, int>{};
    for (final log in logs) {
      if (log.mood.isEmpty) continue;
      counts[log.mood] = (counts[log.mood] ?? 0) + 1;
    }
    return counts;
  }

  /// Most common symptom ids, highest first.
  static List<MapEntry<String, int>> topSymptoms(
    Iterable<PeriodDayLog> logs, {
    int limit = 6,
  }) {
    final counts = symptomFrequency(logs).entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        if (byCount != 0) return byCount;
        return a.key.compareTo(b.key);
      });
    return counts.take(limit).toList(growable: false);
  }

  static List<MapEntry<String, int>> topMoods(
    Iterable<PeriodDayLog> logs, {
    int limit = 8,
  }) {
    final counts = moodCounts(logs).entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        if (byCount != 0) return byCount;
        return a.key.compareTo(b.key);
      });
    return counts.take(limit).toList(growable: false);
  }
}
