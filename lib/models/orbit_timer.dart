import 'dart:convert';

import 'package:flutter/material.dart';

int _int(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

double _double(dynamic value, [double fallback = 0]) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? fallback;
}

String _string(dynamic value, [String fallback = '']) =>
    value is String ? value : (value?.toString() ?? fallback);

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

class TimerCategory {
  const TimerCategory({
    required this.id,
    required this.name,
    required this.accent,
    this.builtIn = false,
  });

  final String id;
  final String name;
  final Color accent;
  final bool builtIn;

  factory TimerCategory.fromJson(Map<String, dynamic> json) => TimerCategory(
    id: _string(json['id']),
    name: _string(json['name'], 'Custom'),
    accent: Color(_int(json['accent'], 0xFFC7B8FF)),
    builtIn: json['builtIn'] == true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'accent': accent.toARGB32(),
    'builtIn': builtIn,
  };
}

class TimerPreset {
  const TimerPreset({
    required this.id,
    required this.name,
    required this.seconds,
    this.description = '',
    this.emoji = '⏱',
    this.categoryId = 'c_custom',
    this.accent = const Color(0xFFC7B8FF),
    this.favourite = false,
    this.sound = true,
    this.vibrate = true,
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  final String id;
  final String name;
  final int seconds;
  final String description;
  final String emoji;
  final String categoryId;
  final Color accent;
  final bool favourite;
  final bool sound;
  final bool vibrate;
  final int createdAt;
  final int updatedAt;

  factory TimerPreset.fromJson(Map<String, dynamic> json) => TimerPreset(
    id: _string(json['id']),
    name: _string(json['name'], 'Timer'),
    seconds: _int(json['seconds'], 300),
    description: _string(json['description']),
    emoji: _string(json['emoji'], '⏱'),
    categoryId: _string(json['categoryId'], 'c_custom'),
    accent: Color(_int(json['accent'], 0xFFC7B8FF)),
    favourite: json['favourite'] == true,
    sound: json['sound'] != false,
    vibrate: json['vibrate'] != false,
    createdAt: _int(json['createdAt']),
    updatedAt: _int(json['updatedAt']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'seconds': seconds,
    'description': description,
    'emoji': emoji,
    'categoryId': categoryId,
    'accent': accent.toARGB32(),
    'favourite': favourite,
    'sound': sound,
    'vibrate': vibrate,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  TimerPreset copyWith({
    String? name,
    int? seconds,
    String? description,
    String? emoji,
    String? categoryId,
    Color? accent,
    bool? favourite,
    bool? sound,
    bool? vibrate,
  }) => TimerPreset(
    id: id,
    name: name ?? this.name,
    seconds: seconds ?? this.seconds,
    description: description ?? this.description,
    emoji: emoji ?? this.emoji,
    categoryId: categoryId ?? this.categoryId,
    accent: accent ?? this.accent,
    favourite: favourite ?? this.favourite,
    sound: sound ?? this.sound,
    vibrate: vibrate ?? this.vibrate,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

class TimerStage {
  const TimerStage({
    required this.id,
    required this.name,
    required this.seconds,
    this.instructions = '',
  });

  final String id;
  final String name;
  final int seconds;
  final String instructions;

  factory TimerStage.fromJson(Map<String, dynamic> json) => TimerStage(
    id: _string(json['id']),
    name: _string(json['name'], 'Stage'),
    seconds: _int(json['seconds'], 60),
    instructions: _string(json['instructions']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'seconds': seconds,
    'instructions': instructions,
  };

  TimerStage copyWith({String? name, int? seconds, String? instructions}) =>
      TimerStage(
        id: id,
        name: name ?? this.name,
        seconds: seconds ?? this.seconds,
        instructions: instructions ?? this.instructions,
      );
}

class TimerQueue {
  const TimerQueue({
    required this.id,
    required this.name,
    required this.stages,
    this.autoAdvance = true,
    this.favourite = false,
    this.accent = const Color(0xFFFFC58C),
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  final String id;
  final String name;
  final List<TimerStage> stages;
  final bool autoAdvance;
  final bool favourite;
  final Color accent;
  final int createdAt;
  final int updatedAt;

  int get totalSeconds => stages.fold(0, (sum, stage) => sum + stage.seconds);

  factory TimerQueue.fromJson(Map<String, dynamic> json) => TimerQueue(
    id: _string(json['id']),
    name: _string(json['name'], 'Routine'),
    stages: (json['stages'] as List<dynamic>? ?? const [])
        .map((entry) => TimerStage.fromJson(_map(entry)))
        .toList(),
    autoAdvance: json['autoAdvance'] != false,
    favourite: json['favourite'] == true,
    accent: Color(_int(json['accent'], 0xFFFFC58C)),
    createdAt: _int(json['createdAt']),
    updatedAt: _int(json['updatedAt']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'stages': stages.map((stage) => stage.toJson()).toList(),
    'autoAdvance': autoAdvance,
    'favourite': favourite,
    'accent': accent.toARGB32(),
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  TimerQueue copyWith({
    String? name,
    List<TimerStage>? stages,
    bool? autoAdvance,
    bool? favourite,
  }) => TimerQueue(
    id: id,
    name: name ?? this.name,
    stages: stages ?? this.stages,
    autoAdvance: autoAdvance ?? this.autoAdvance,
    favourite: favourite ?? this.favourite,
    accent: accent,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

class TimerSession {
  const TimerSession({
    required this.id,
    required this.name,
    required this.state,
    required this.configuredSeconds,
    required this.remainingSeconds,
    required this.progress,
    this.presetId = '',
    this.queueId = '',
    this.emoji = '⏱',
    this.categoryId = '',
    this.accent = const Color(0xFFC7B8FF),
    this.instructions = '',
    this.startedAtWall = 0,
    this.endAtWall = 0,
    this.completedAtWall = 0,
    this.notifyId = 0,
    this.widgetId = 0,
    this.stageIndex = 0,
    this.stageCount = 0,
    this.queueName = '',
    this.queueWaiting = false,
    this.autoAdvance = false,
    this.sound = true,
    this.vibrate = true,
  });

  final String id;
  final String name;
  final String state;
  final int configuredSeconds;
  final int remainingSeconds;
  final double progress;
  final String presetId;
  final String queueId;
  final String emoji;
  final String categoryId;
  final Color accent;
  final String instructions;
  final int startedAtWall;
  final int endAtWall;
  final int completedAtWall;
  final int notifyId;
  final int widgetId;
  final int stageIndex;
  final int stageCount;
  final String queueName;
  final bool queueWaiting;
  final bool autoAdvance;
  final bool sound;
  final bool vibrate;

  bool get isRunning => state == 'RUNNING';
  bool get isPaused => state == 'PAUSED';
  bool get isCompleted => state == 'COMPLETED';
  bool get isStopped => state == 'STOPPED';
  bool get isActive => isRunning || isPaused;
  bool get isQueue => queueId.isNotEmpty;

  factory TimerSession.fromJson(Map<String, dynamic> json) => TimerSession(
    id: _string(json['id']),
    name: _string(json['name'], 'Timer'),
    state: _string(json['state'], 'PAUSED'),
    configuredSeconds: _int(json['configuredSeconds'], 60),
    remainingSeconds: _int(json['remainingSeconds'], 60),
    progress: _double(json['progress']).clamp(0.0, 1.0),
    presetId: _string(json['presetId']),
    queueId: _string(json['queueId']),
    emoji: _string(json['emoji'], '⏱'),
    categoryId: _string(json['categoryId']),
    accent: Color(_int(json['accent'], 0xFFC7B8FF)),
    instructions: _string(json['instructions']),
    startedAtWall: _int(json['startedAtWall']),
    endAtWall: _int(json['endAtWall']),
    completedAtWall: _int(json['completedAtWall']),
    notifyId: _int(json['notifyId']),
    widgetId: _int(json['widgetId']),
    stageIndex: _int(json['stageIndex']),
    stageCount: _int(json['stageCount']),
    queueName: _string(json['queueName']),
    queueWaiting: json['queueWaiting'] == true,
    autoAdvance: json['autoAdvance'] == true,
    sound: json['sound'] != false,
    vibrate: json['vibrate'] != false,
  );

  /// Display-only remaining seconds. The engine remains authoritative; this
  /// derives a smooth countdown from the persisted end anchor for the UI.
  int displayRemaining(DateTime now) {
    if (!isRunning || endAtWall <= 0) return remainingSeconds;
    final ms = endAtWall - now.millisecondsSinceEpoch;
    if (ms <= 0) return 0;
    return (ms / 1000).ceil();
  }

  double displayProgress(DateTime now) {
    final configured = configuredSeconds <= 0 ? 1 : configuredSeconds;
    final remaining = displayRemaining(now);
    return ((configured - remaining) / configured).clamp(0.0, 1.0);
  }
}

class TimerHistoryEntry {
  const TimerHistoryEntry({
    required this.id,
    required this.name,
    required this.status,
    required this.configuredSeconds,
    required this.endedAtWall,
    this.emoji = '⏱',
    this.accent = const Color(0xFFC7B8FF),
    this.presetId = '',
    this.queueId = '',
    this.queueName = '',
    this.instructions = '',
    this.sound = true,
    this.vibrate = true,
  });

  final String id;
  final String name;
  final String status;
  final int configuredSeconds;
  final int endedAtWall;
  final String emoji;
  final Color accent;
  final String presetId;
  final String queueId;
  final String queueName;
  final String instructions;
  final bool sound;
  final bool vibrate;

  factory TimerHistoryEntry.fromJson(Map<String, dynamic> json) =>
      TimerHistoryEntry(
        id: _string(json['archivedId'], _string(json['id'])),
        name: _string(json['name'], 'Timer'),
        status: _string(json['status'], 'COMPLETED'),
        configuredSeconds: _int(json['configuredSeconds'], 0),
        endedAtWall: _int(json['endedAtWall'], _int(json['completedAtWall'])),
        emoji: _string(json['emoji'], '⏱'),
        accent: Color(_int(json['accent'], 0xFFC7B8FF)),
        presetId: _string(json['presetId']),
        queueId: _string(json['queueId']),
        queueName: _string(json['queueName']),
        instructions: _string(json['instructions']),
        sound: json['sound'] != false,
        vibrate: json['vibrate'] != false,
      );
}

class TimerState {
  const TimerState({
    this.categories = const [],
    this.presets = const [],
    this.queues = const [],
    this.sessions = const [],
    this.history = const [],
  });

  final List<TimerCategory> categories;
  final List<TimerPreset> presets;
  final List<TimerQueue> queues;
  final List<TimerSession> sessions;
  final List<TimerHistoryEntry> history;

  static const empty = TimerState();

  List<TimerSession> get active =>
      sessions.where((session) => session.isActive).toList();

  List<TimerSession> get finished =>
      sessions.where((session) => !session.isActive).toList();

  TimerPreset? preset(String id) {
    for (final item in presets) {
      if (item.id == id) return item;
    }
    return null;
  }

  TimerQueue? queue(String id) {
    for (final item in queues) {
      if (item.id == id) return item;
    }
    return null;
  }

  TimerCategory? category(String id) {
    for (final item in categories) {
      if (item.id == id) return item;
    }
    return null;
  }

  TimerSession? session(String id) {
    for (final item in sessions) {
      if (item.id == id) return item;
    }
    return null;
  }

  factory TimerState.fromJson(Map<String, dynamic> json) => TimerState(
    categories: (json['categories'] as List<dynamic>? ?? const [])
        .map((entry) => TimerCategory.fromJson(_map(entry)))
        .toList(),
    presets: (json['presets'] as List<dynamic>? ?? const [])
        .map((entry) => TimerPreset.fromJson(_map(entry)))
        .toList(),
    queues: (json['queues'] as List<dynamic>? ?? const [])
        .map((entry) => TimerQueue.fromJson(_map(entry)))
        .toList(),
    sessions: (json['sessions'] as List<dynamic>? ?? const [])
        .map((entry) => TimerSession.fromJson(_map(entry)))
        .toList(),
    history: (json['history'] as List<dynamic>? ?? const [])
        .map((entry) => TimerHistoryEntry.fromJson(_map(entry)))
        .toList(),
  );

  factory TimerState.fromJsonString(String source) {
    if (source.trim().isEmpty) return empty;
    final decoded = jsonDecode(source);
    if (decoded is! Map) return empty;
    return TimerState.fromJson(Map<String, dynamic>.from(decoded));
  }
}
