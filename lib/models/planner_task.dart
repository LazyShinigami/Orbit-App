enum PlannerCategory { focus, personal, health, errands, rest }

extension PlannerCategoryStyle on PlannerCategory {
  String get label => switch (this) {
    PlannerCategory.focus => 'Focus',
    PlannerCategory.personal => 'Personal',
    PlannerCategory.health => 'Health',
    PlannerCategory.errands => 'Errands',
    PlannerCategory.rest => 'Rest',
  };

  String get icon => switch (this) {
    PlannerCategory.focus => '✳',
    PlannerCategory.personal => '◌',
    PlannerCategory.health => '↗',
    PlannerCategory.errands => '⌁',
    PlannerCategory.rest => '☾',
  };
}

enum PlannerEnergy { low, medium, high }

extension PlannerEnergyStyle on PlannerEnergy {
  String get label => switch (this) {
    PlannerEnergy.low => 'Low',
    PlannerEnergy.medium => 'Medium',
    PlannerEnergy.high => 'High',
  };

  String get shortLabel => switch (this) {
    PlannerEnergy.low => 'L',
    PlannerEnergy.medium => 'M',
    PlannerEnergy.high => 'H',
  };

  String get description => switch (this) {
    PlannerEnergy.low => 'Light, easy, restorative',
    PlannerEnergy.medium => 'Steady everyday effort',
    PlannerEnergy.high => 'Deep focus or hard work',
  };
}

class PlannerTask {
  const PlannerTask({
    required this.id,
    required this.title,
    required this.category,
    required this.done,
    required this.createdAt,
    this.startMinutes,
    this.endMinutes,
    this.durationMinutes = 30,
    this.note = '',
    this.important = false,
    this.priority = 10,
    this.energy = PlannerEnergy.medium,
    this.priorityRank,
  });

  final String id;
  final String title;
  final PlannerCategory category;
  final bool done;
  final DateTime createdAt;
  final int? startMinutes;
  final int? endMinutes;
  final int durationMinutes;
  final String note;
  final bool important;
  final int priority;
  final PlannerEnergy energy;

  /// 1, 2 or 3 when this task is one of the day's top three priorities.
  final int? priorityRank;

  bool get isPriority =>
      priorityRank != null && priorityRank! >= 1 && priorityRank! <= 3;

  int? get effectiveEndMinutes {
    if (startMinutes == null) return null;
    final explicit = endMinutes;
    if (explicit != null && explicit > startMinutes!) return explicit;
    return (startMinutes! + durationMinutes).clamp(0, 24 * 60);
  }

  int get effectiveDurationMinutes {
    final end = effectiveEndMinutes;
    if (startMinutes == null || end == null || end <= startMinutes!) {
      return durationMinutes.clamp(5, 24 * 60);
    }
    return (end - startMinutes!).clamp(5, 24 * 60);
  }

  bool overlaps(PlannerTask other) {
    final start = startMinutes;
    final otherStart = other.startMinutes;
    final end = effectiveEndMinutes;
    final otherEnd = other.effectiveEndMinutes;
    if (start == null ||
        otherStart == null ||
        end == null ||
        otherEnd == null) {
      return false;
    }
    return start < otherEnd && otherStart < end;
  }

  PlannerTask copyWith({
    String? title,
    PlannerCategory? category,
    bool? done,
    int? startMinutes,
    bool clearStart = false,
    int? endMinutes,
    bool clearEnd = false,
    int? durationMinutes,
    String? note,
    bool? important,
    int? priority,
    PlannerEnergy? energy,
    int? priorityRank,
    bool clearPriority = false,
  }) => PlannerTask(
    id: id,
    title: title ?? this.title,
    category: category ?? this.category,
    done: done ?? this.done,
    createdAt: createdAt,
    startMinutes: clearStart ? null : (startMinutes ?? this.startMinutes),
    endMinutes: clearEnd ? null : (endMinutes ?? this.endMinutes),
    durationMinutes: durationMinutes ?? this.durationMinutes,
    note: note ?? this.note,
    important: important ?? this.important,
    priority: priority ?? this.priority,
    energy: energy ?? this.energy,
    priorityRank: clearPriority ? null : (priorityRank ?? this.priorityRank),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'category': category.name,
    'done': done,
    'createdAt': createdAt.toIso8601String(),
    'startMinutes': startMinutes,
    'endMinutes': endMinutes,
    'durationMinutes': durationMinutes,
    'note': note,
    'important': important,
    'priority': priority,
    'energy': energy.name,
    'priorityRank': priorityRank,
  };

  factory PlannerTask.fromJson(Map<String, dynamic> json) {
    final start = (json['startMinutes'] as num?)?.toInt();
    final rawEnd = (json['endMinutes'] as num?)?.toInt();
    final rawDuration = (json['durationMinutes'] as num?)?.toInt();
    final end = rawEnd != null && start != null && rawEnd > start
        ? rawEnd
        : null;
    final duration = rawDuration != null && rawDuration > 0
        ? rawDuration.clamp(5, 24 * 60)
        : (end != null && start != null ? end - start : 30);
    final rank = (json['priorityRank'] as num?)?.toInt();
    return PlannerTask(
      id: json['id'] as String,
      title: json['title'] as String? ?? '',
      category: PlannerCategory.values.firstWhere(
        (value) => value.name == json['category'],
        orElse: () => PlannerCategory.personal,
      ),
      done: json['done'] as bool? ?? false,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      startMinutes: start,
      endMinutes: end,
      durationMinutes: duration,
      note: json['note'] as String? ?? '',
      important: json['important'] as bool? ?? false,
      priority: ((json['priority'] as num?)?.toInt() ?? 10).clamp(1, 20),
      energy: PlannerEnergy.values.firstWhere(
        (value) => value.name == json['energy'],
        orElse: () => PlannerEnergy.medium,
      ),
      priorityRank: rank != null && rank >= 1 && rank <= 3 ? rank : null,
    );
  }
}

class PlannerDay {
  PlannerDay({this.intention = '', this.tasks = const [], DateTime? updatedAt})
    : updatedAt = updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);

  final String intention;
  final List<PlannerTask> tasks;
  final DateTime updatedAt;

  PlannerDay copyWith({
    String? intention,
    List<PlannerTask>? tasks,
    DateTime? updatedAt,
  }) => PlannerDay(
    intention: intention ?? this.intention,
    tasks: tasks ?? this.tasks,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, Object?> toJson() => {
    'intention': intention,
    'tasks': tasks.map((task) => task.toJson()).toList(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory PlannerDay.fromJson(Map<String, dynamic> json) => PlannerDay(
    intention: json['intention'] as String? ?? '',
    tasks: (json['tasks'] as List<Object?>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PlannerTask.fromJson)
        .toList(),
    updatedAt:
        DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
  );
}
