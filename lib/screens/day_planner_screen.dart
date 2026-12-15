import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_user_provider.dart';
import '../data/firestore_planner_repository.dart';
import '../models/planner_task.dart';
import '../services/day_planner_widget_service.dart';
import '../services/planner_notification_service.dart';
import '../services/planner_widget_sync_service.dart';
import '../theme/app_theme.dart';

const _violet = Color(0xFFAA96FF);
const _mint = Color(0xFF8EE6D1);
const _coral = Color(0xFFFFA991);
const _gold = Color(0xFFFFD978);
const _pink = Color(0xFFFFA7D2);
const _peach = Color(0xFFFFC58C);
const _sky = Color(0xFF91B7FF);

const double _slotHeight = 48;
const int _dayStartHour = 6;
const int _dayEndHour = 22;
const int _slotMinutes = 30;

int get _dayStartMinutes => _dayStartHour * 60;
int get _dayEndMinutes => _dayEndHour * 60;
int get _slotCount => ((_dayEndHour - _dayStartHour) * 60) ~/ _slotMinutes;

class DayPlannerScreen extends StatefulWidget {
  const DayPlannerScreen({super.key});

  @override
  State<DayPlannerScreen> createState() => _DayPlannerScreenState();
}

class _DayPlannerScreenState extends State<DayPlannerScreen>
    with WidgetsBindingObserver {
  late final FirestorePlannerRepository _repository;
  late final TextEditingController _intentionController;
  final GlobalKey _timelineKey = GlobalKey();
  late DateTime _selectedDate;
  PlannerDay _day = PlannerDay();
  bool _saving = false;
  bool _loading = true;
  String? _error;
  PlannerCategory? _filter;
  PlannerEnergy? _energyFilter;
  bool _groupByEnergy = false;
  bool _notificationsEnabled = false;
  Timer? _intentionDebounce;
  StreamSubscription<String>? _widgetSubscription;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthUserProvider>();
    _repository = FirestorePlannerRepository(
      userId: user.user.uid,
      email: user.email,
    );
    _selectedDate = DateUtils.dateOnly(DateTime.now());
    _intentionController = TextEditingController();
    _widgetSubscription = DayPlannerWidgetService.changes.listen((event) {
      if (event == 'changed') unawaited(_mergeWidgetChanges());
    });
    WidgetsBinding.instance.addObserver(this);
    unawaited(_bootstrap());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // The widget can be edited while the app sits in the background.
      unawaited(_mergeWidgetChanges());
    }
  }

  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      try {
        await PlannerNotificationService.instance.initialize();
        _notificationsEnabled =
            PlannerNotificationService.instance.isPermissionGranted;
      } catch (_) {
        // Reminders are optional; the planner must still open without them.
        _notificationsEnabled = false;
      }
      // Widget edits are the source of truth for their dates. Merge before
      // reading so Flutter does not push stale data back over them.
      await DayPlannerWidgetService.prepareForUser(_repository.userId);
      await PlannerWidgetSyncService.mergePending(_repository);
      await _refreshWidgetForToday();
      unawaited(_repository.retryPending());
      final day = await _readDay(_selectedDate);
      if (!mounted) return;
      _intentionController.text = day.intention;
      setState(() {
        _day = day;
        _loading = false;
      });
      if (_notificationsEnabled) await _scheduleReminders(day);
      unawaited(_maybePromptForNotifications());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Your planner could not be opened. $error';
        _loading = false;
      });
    }
  }

  Future<void> _maybePromptForNotifications() async {
    final service = PlannerNotificationService.instance;
    if (_notificationsEnabled) return;
    final prompted = await service.hasBeenPrompted();
    if (prompted || !mounted) return;
    final allow = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('Plan reminders?'),
        content: const Text(
          'Orbit can nudge you when a scheduled plan begins. Notifications are '
          'optional and stay on this device.',
          style: TextStyle(color: AppTheme.muted, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('NOT NOW'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('ALLOW REMINDERS'),
          ),
        ],
      ),
    );
    await service.markPrompted();
    if (allow == true) {
      await service.requestPermission();
      if (!mounted) return;
      setState(() => _notificationsEnabled = service.isPermissionGranted);
      if (_notificationsEnabled) await _scheduleReminders(_day);
    }
  }

  Future<PlannerDay> _readDay(DateTime date) async {
    var day = await _repository.loadLocal(date);
    final cloud = await _repository.loadNewerCloudCopy(date);
    if (cloud != null) day = cloud;
    return day;
  }

  Future<void> _refreshWidgetForToday() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final day = await _repository.loadLocal(today);
    await DayPlannerWidgetService.updateDay(today, day);
  }

  Future<void> _mergeWidgetChanges() async {
    final affected = await PlannerWidgetSyncService.mergePending(_repository);
    if (!mounted) return;
    final changedSelected = affected.any(
      (date) => DateUtils.isSameDay(date, _selectedDate),
    );
    if (changedSelected) {
      final previous = _day;
      final day = await _repository.loadLocal(_selectedDate);
      if (!mounted) return;
      setState(() {
        _day = day;
        _intentionController.text = day.intention;
      });
      if (_notificationsEnabled) {
        await _syncRemindersForDay(previous, day);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Planner updated from your widget.')),
      );
    }
  }

  Future<void> _loadDay() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final day = await _readDay(_selectedDate);
      if (!mounted) return;
      _intentionController.text = day.intention;
      setState(() {
        _day = day;
        _loading = false;
      });
      if (DateUtils.isSameDay(_selectedDate, DateTime.now())) {
        await DayPlannerWidgetService.updateDay(_selectedDate, day);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'This day could not be loaded. $error';
        _loading = false;
      });
    }
  }

  Future<void> _save({String? intention, List<PlannerTask>? tasks}) async {
    final previous = _day;
    final next = PlannerDay(
      intention: intention ?? _day.intention,
      tasks: _normalizePriorities(tasks ?? _day.tasks),
      updatedAt: DateTime.now(),
    );
    setState(() {
      _day = next;
      _saving = true;
    });
    try {
      await _repository.saveLocal(_selectedDate, next);
      await DayPlannerWidgetService.updateDay(_selectedDate, next);
      unawaited(_repository.sync(_selectedDate, next));
      await _syncRemindersForDay(previous, next);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('That change could not be saved: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  List<PlannerTask> _normalizePriorities(List<PlannerTask> tasks) {
    final used = <int>{};
    return tasks
        .map((task) {
          final rank = task.priorityRank;
          if (rank == null) return task;
          if (!used.add(rank)) return task.copyWith(clearPriority: true);
          return task;
        })
        .toList(growable: false);
  }

  Future<void> _syncRemindersForDay(
    PlannerDay previous,
    PlannerDay next,
  ) async {
    final service = PlannerNotificationService.instance;
    try {
      for (final task in previous.tasks) {
        await service.cancelTaskReminder(task, _selectedDate);
      }
      if (!service.isPermissionGranted) return;
      for (final task in next.tasks) {
        if (!task.done && task.startMinutes != null) {
          await service.scheduleTaskReminder(task, _selectedDate);
        }
      }
    } catch (_) {
      // A platform notification failure must never block saving the plan.
    }
  }

  Future<void> _scheduleReminders(PlannerDay day) async {
    try {
      for (final task in day.tasks) {
        if (!task.done && task.startMinutes != null) {
          await PlannerNotificationService.instance.scheduleTaskReminder(
            task,
            _selectedDate,
          );
        }
      }
    } catch (_) {
      // Reminders stay best-effort.
    }
  }

  void _onIntentionChanged(String value) {
    _intentionDebounce?.cancel();
    _intentionDebounce = Timer(const Duration(milliseconds: 450), () {
      _save(intention: value.trim());
    });
  }

  Future<void> _selectDate(DateTime date) async {
    _intentionDebounce?.cancel();
    if (_intentionController.text.trim() != _day.intention) {
      await _save(intention: _intentionController.text.trim());
    }
    if (!mounted) return;
    setState(() => _selectedDate = DateUtils.dateOnly(date));
    await _loadDay();
  }

  Future<void> _editTask([PlannerTask? task, int? initialStart]) async {
    final edited = await showModalBottomSheet<PlannerTask>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _TaskEditor(
        task: task,
        initialStartMinutes: initialStart,
        otherTasks: _day.tasks.where((item) => item.id != task?.id).toList(),
        date: _selectedDate,
        notificationsEnabled: _notificationsEnabled,
      ),
    );
    if (edited == null || !mounted) return;
    var tasks = [..._day.tasks];
    final index = tasks.indexWhere((item) => item.id == edited.id);
    if (index < 0) {
      tasks.add(edited);
    } else {
      tasks[index] = edited;
    }
    if (edited.priorityRank != null) {
      tasks = tasks
          .map(
            (item) =>
                item.id != edited.id && item.priorityRank == edited.priorityRank
                ? item.copyWith(clearPriority: true)
                : item,
          )
          .toList();
    }
    await _save(tasks: tasks);
  }

  Future<void> _deleteTask(PlannerTask task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('Remove this plan?'),
        content: Text(
          task.title,
          style: const TextStyle(color: AppTheme.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('KEEP IT'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: _coral),
            child: const Text('REMOVE'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await PlannerNotificationService.instance.cancelTaskReminder(
      task,
      _selectedDate,
    );
    await _save(tasks: _day.tasks.where((item) => item.id != task.id).toList());
  }

  Future<void> _toggleTask(PlannerTask task) async {
    await _save(
      tasks: _day.tasks
          .map(
            (item) =>
                item.id == task.id ? item.copyWith(done: !item.done) : item,
          )
          .toList(),
    );
  }

  Future<void> _moveTask(PlannerTask task, int startMinutes) async {
    final duration = task.effectiveDurationMinutes.clamp(
      5,
      _dayEndMinutes - _dayStartMinutes,
    );
    final latestStart = (_dayEndMinutes - duration).clamp(
      _dayStartMinutes,
      _dayEndMinutes,
    );
    final start = startMinutes.clamp(_dayStartMinutes, latestStart);
    if (task.startMinutes == start) return;
    final probe = task.copyWith(
      startMinutes: start,
      endMinutes: (start + duration).clamp(start, _dayEndMinutes),
    );
    final conflicts = _day.tasks
        .where((item) => item.id != task.id && item.overlaps(probe))
        .toList();
    if (conflicts.isNotEmpty) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: const Text('That time is already busy'),
          content: Text(
            'This overlaps ${conflicts.map((item) => item.title).join(', ')}. '
            'Move it anyway? Orbit never moves plans without asking.',
            style: const TextStyle(color: AppTheme.muted, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('KEEP CURRENT'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('MOVE ANYWAY'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
    }
    await _save(
      tasks: _day.tasks
          .map(
            (item) => item.id == task.id
                ? item.copyWith(
                    startMinutes: start,
                    endMinutes: (start + duration).clamp(start, _dayEndMinutes),
                  )
                : item,
          )
          .toList(),
    );
  }

  Future<void> _scheduleUnscheduled(PlannerTask task) async {
    final initial = TimeOfDay(
      hour: task.startMinutes == null
          ? (_dayStartMinutes + 9 * 60) ~/ 60 % 24
          : task.startMinutes! ~/ 60,
      minute: task.startMinutes == null ? 0 : task.startMinutes! % 60,
    );
    final time = await showTimePicker(context: context, initialTime: initial);
    if (time == null || !mounted) return;
    await _moveTask(task, time.hour * 60 + time.minute);
  }

  Future<void> _addToGap(_Gap gap) async {
    final unscheduled = _day.tasks
        .where((task) => task.startMinutes == null)
        .toList();
    if (unscheduled.isEmpty) {
      await _editTask(null, gap.start);
      return;
    }
    final chosen = await showModalBottomSheet<PlannerTask>(
      context: context,
      backgroundColor: AppTheme.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Fill ${_time(gap.start)} – ${_time(gap.end)}',
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Pick an unscheduled plan. You can still adjust it afterwards.',
                style: TextStyle(color: AppTheme.muted, fontSize: 11),
              ),
              const SizedBox(height: 12),
              ...unscheduled.map(
                (task) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _EnergyBadge(energy: task.energy, dense: true),
                  title: Text(
                    task.title,
                    style: const TextStyle(color: AppTheme.ink),
                  ),
                  subtitle: Text(
                    '${task.energy.label} energy · ${task.durationMinutes} min',
                    style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                  ),
                  onTap: () => Navigator.of(context).pop(task),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    await _moveTask(chosen, gap.start);
  }

  Future<void> _setPriority(PlannerTask task, int? rank) async {
    if (rank != null &&
        _day.tasks.any(
          (item) => item.id != task.id && item.priorityRank == rank,
        )) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: Text('Replace top priority $rank?'),
          content: const Text(
            'One plan already holds this priority today. Choosing this plan '
            'will release the other one, keeping your top three to three.',
            style: TextStyle(color: AppTheme.muted, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('REPLACE'),
            ),
          ],
        ),
      );
      if (replace != true || !mounted) return;
    }
    final tasks = _day.tasks.map((item) {
      if (item.id == task.id) {
        return item.copyWith(priorityRank: rank, clearPriority: rank == null);
      }
      if (rank != null && item.priorityRank == rank) {
        return item.copyWith(clearPriority: true);
      }
      return item;
    }).toList();
    await _save(tasks: tasks);
  }

  Future<void> _choosePriority(int rank) async {
    final current = _day.tasks
        .where((task) => task.priorityRank == rank)
        .firstOrNull;
    final candidates = _day.tasks
        .where((task) => !task.isPriority || task.priorityRank == rank)
        .toList();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Top priority $rank',
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Choose a focus for today. You can change it any time.',
                style: TextStyle(color: AppTheme.muted, fontSize: 11),
              ),
              const SizedBox(height: 10),
              if (current != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.remove_circle_outline,
                    color: _coral,
                  ),
                  title: const Text(
                    'Clear this priority',
                    style: TextStyle(color: AppTheme.ink),
                  ),
                  onTap: () {
                    Navigator.of(context).pop();
                    unawaited(_setPriority(current, null));
                  },
                ),
              if (candidates.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    'No other plans to choose yet. Add one first.',
                    style: TextStyle(color: AppTheme.muted),
                  ),
                ),
              ...candidates.map(
                (task) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _EnergyBadge(energy: task.energy, dense: true),
                  title: Text(
                    task.title,
                    style: const TextStyle(color: AppTheme.ink),
                  ),
                  subtitle: Text(
                    task.startMinutes == null
                        ? 'Unscheduled · ${task.durationMinutes} min'
                        : '${_time(task.startMinutes!)} · '
                              '${task.durationMinutes} min',
                    style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                  ),
                  onTap: () {
                    Navigator.of(context).pop();
                    unawaited(_setPriority(task, rank));
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<PlannerTask> get _timedTasks {
    final tasks =
        _visibleTasks.where((task) => task.startMinutes != null).toList()
          ..sort((a, b) => a.startMinutes!.compareTo(b.startMinutes!));
    return tasks;
  }

  List<PlannerTask> get _unscheduledTasks =>
      _visibleTasks.where((task) => task.startMinutes == null).toList();

  List<PlannerTask> get _visibleTasks => _day.tasks.where((task) {
    if (_filter != null && task.category != _filter) return false;
    if (_energyFilter != null && task.energy != _energyFilter) return false;
    return true;
  }).toList();

  List<PlannerTask> get _priorityTasks {
    final tasks = _day.tasks.where((task) => task.isPriority).toList()
      ..sort((a, b) => a.priorityRank!.compareTo(b.priorityRank!));
    return tasks;
  }

  List<_Gap> _gaps() {
    final gaps = <_Gap>[];
    var cursor = _dayStartMinutes;
    for (final task
        in (_day.tasks.where((t) => t.startMinutes != null).toList()
          ..sort((a, b) => a.startMinutes!.compareTo(b.startMinutes!)))) {
      final start = task.startMinutes!;
      final end = task.effectiveEndMinutes ?? start + task.durationMinutes;
      if (start - cursor >= 15) {
        gaps.add(_Gap(cursor, start.clamp(_dayStartMinutes, _dayEndMinutes)));
      }
      if (end > cursor) cursor = end;
    }
    if (_dayEndMinutes - cursor >= 15) {
      gaps.add(_Gap(cursor, _dayEndMinutes));
    }
    return gaps;
  }

  List<_OverlapPair> _overlaps() {
    final timed = _day.tasks.where((task) => task.startMinutes != null).toList()
      ..sort((a, b) => a.startMinutes!.compareTo(b.startMinutes!));
    final pairs = <_OverlapPair>[];
    for (var i = 0; i < timed.length; i++) {
      for (var j = i + 1; j < timed.length; j++) {
        if (timed[i].overlaps(timed[j])) {
          pairs.add(_OverlapPair(timed[i], timed[j]));
        }
      }
    }
    return pairs;
  }

  void _showOverlaps(List<_OverlapPair> overlaps) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('Overlapping plans'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: overlaps
              .map(
                (pair) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '• ${pair.a.title} and ${pair.b.title} share time.',
                    style: const TextStyle(color: AppTheme.muted, height: 1.4),
                  ),
                ),
              )
              .toList(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('GOT IT'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _intentionDebounce?.cancel();
    _widgetSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _intentionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final completed = _day.tasks.where((task) => task.done).length;
    final ratio = _day.tasks.isEmpty ? 0.0 : completed / _day.tasks.length;
    final overlaps = _overlaps();
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Day Planner',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Row(
                children: [
                  Icon(Icons.circle, size: 7, color: _saving ? _coral : _mint),
                  const SizedBox(width: 6),
                  Text(
                    _saving ? 'saving' : 'on device',
                    style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editTask(),
        backgroundColor: _violet,
        foregroundColor: const Color(0xFF171425),
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'Add a plan',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: _violet))
            : _error != null
            ? _ErrorState(message: _error!, onRetry: _bootstrap)
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                children: [
                  SizedBox(
                    height: 72,
                    child: _DateRail(
                      selectedDate: _selectedDate,
                      onSelect: _selectDate,
                    ),
                  ),
                  const SizedBox(height: 17),
                  _ProgressCard(
                    date: _selectedDate,
                    total: _day.tasks.length,
                    completed: completed,
                    ratio: ratio,
                  ),
                  const SizedBox(height: 15),
                  _IntentionCard(
                    controller: _intentionController,
                    onChanged: _onIntentionChanged,
                  ),
                  const SizedBox(height: 18),
                  _TopThreeCard(
                    priorities: _priorityTasks,
                    date: _selectedDate,
                    onChoose: _choosePriority,
                    onOpen: (task) => _editTask(task),
                    onClear: (task) => _setPriority(task, null),
                    onToggle: _toggleTask,
                  ),
                  const SizedBox(height: 24),
                  _SectionHeader(
                    title: 'Your timeline',
                    trailing: '${_day.tasks.length} planned',
                    action: IconButton(
                      tooltip: _groupByEnergy
                          ? 'Ungroup energy'
                          : 'Group unscheduled by energy',
                      onPressed: () =>
                          setState(() => _groupByEnergy = !_groupByEnergy),
                      icon: Icon(
                        _groupByEnergy
                            ? Icons.workspaces_rounded
                            : Icons.workspaces_outline,
                        size: 18,
                        color: _groupByEnergy ? _mint : AppTheme.muted,
                      ),
                    ),
                  ),
                  if (overlaps.isNotEmpty)
                    _OverlapBanner(
                      overlaps: overlaps,
                      onTap: () => _showOverlaps(overlaps),
                    ),
                  const SizedBox(height: 11),
                  _CategoryFilter(
                    selected: _filter,
                    onSelect: (value) => setState(() => _filter = value),
                  ),
                  const SizedBox(height: 8),
                  _EnergyFilter(
                    selected: _energyFilter,
                    onSelect: (value) => setState(() => _energyFilter = value),
                  ),
                  const SizedBox(height: 14),
                  if (_day.tasks.isEmpty)
                    _EmptyPlanner(onAdd: () => _editTask())
                  else
                    SizedBox(
                      height: _slotCount * _slotHeight + 26,
                      child: _TimelineView(
                        date: _selectedDate,
                        timelineKey: _timelineKey,
                        timedTasks: _timedTasks,
                        gaps: _gaps(),
                        overlaps: overlaps,
                        onEditTask: _editTask,
                        onToggleTask: _toggleTask,
                        onDeleteTask: _deleteTask,
                        onMoveTask: _moveTask,
                        onGapTap: _addToGap,
                      ),
                    ),
                  if (_unscheduledTasks.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _SectionHeader(
                      title: 'Unscheduled',
                      trailing: '${_unscheduledTasks.length} waiting',
                    ),
                    const SizedBox(height: 8),
                    if (_groupByEnergy)
                      for (final energy in PlannerEnergy.values)
                        ..._unscheduledTasks
                            .where((task) => task.energy == energy)
                            .map(
                              (task) => Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: _UnscheduledTaskTile(
                                  task: task,
                                  date: _selectedDate,
                                  energyHeader: true,
                                  onEdit: () => _editTask(task),
                                  onToggle: () => _toggleTask(task),
                                  onDelete: () => _deleteTask(task),
                                  onSchedule: () => _scheduleUnscheduled(task),
                                  onPriority: () => _setPriority(
                                    task,
                                    task.isPriority
                                        ? null
                                        : _nextPriorityRank(),
                                  ),
                                ),
                              ),
                            )
                    else
                      ..._unscheduledTasks.map(
                        (task) => Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: _UnscheduledTaskTile(
                            task: task,
                            date: _selectedDate,
                            onEdit: () => _editTask(task),
                            onToggle: () => _toggleTask(task),
                            onDelete: () => _deleteTask(task),
                            onSchedule: () => _scheduleUnscheduled(task),
                            onPriority: () => _setPriority(
                              task,
                              task.isPriority ? null : _nextPriorityRank(),
                            ),
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 18),
                  const _SoftFooter(),
                ],
              ),
      ),
    );
  }

  int? _nextPriorityRank() {
    final used = _priorityTasks.map((task) => task.priorityRank!).toSet();
    for (var rank = 1; rank <= 3; rank++) {
      if (!used.contains(rank)) return rank;
    }
    return null;
  }
}

class _Gap {
  const _Gap(this.start, this.end);
  final int start;
  final int end;
}

class _OverlapPair {
  const _OverlapPair(this.a, this.b);
  final PlannerTask a;
  final PlannerTask b;
}

class _TimelineView extends StatelessWidget {
  const _TimelineView({
    required this.date,
    required this.timelineKey,
    required this.timedTasks,
    required this.gaps,
    required this.overlaps,
    required this.onEditTask,
    required this.onToggleTask,
    required this.onDeleteTask,
    required this.onMoveTask,
    required this.onGapTap,
  });

  final DateTime date;
  final GlobalKey timelineKey;
  final List<PlannerTask> timedTasks;
  final List<_Gap> gaps;
  final List<_OverlapPair> overlaps;
  final ValueChanged<PlannerTask> onEditTask;
  final ValueChanged<PlannerTask> onToggleTask;
  final ValueChanged<PlannerTask> onDeleteTask;
  final void Function(PlannerTask task, int startMinutes) onMoveTask;
  final ValueChanged<_Gap> onGapTap;

  bool _isConflicted(PlannerTask task) =>
      overlaps.any((pair) => pair.a.id == task.id || pair.b.id == task.id);

  double _topFor(int minutes) =>
      ((minutes - _dayStartMinutes) / _slotMinutes) * _slotHeight;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 26,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = (constraints.maxWidth - 56).clamp(
                0.0,
                double.infinity,
              );
              return Stack(
                children: [
                  for (int hour = _dayStartHour; hour <= _dayEndHour; hour += 2)
                    Positioned(
                      left:
                          56 +
                          ((hour - _dayStartHour) /
                                  (_dayEndHour - _dayStartHour)) *
                              width -
                          8,
                      top: 7,
                      child: Text(
                        _tick(hour),
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        SizedBox(
          height: _slotCount * _slotHeight,
          child: Stack(
            key: timelineKey,
            children: [
              for (int i = 0; i < _slotCount; i++)
                Positioned(
                  top: i * _slotHeight,
                  left: 56,
                  right: 0,
                  child: Container(
                    height: _slotHeight,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: i % 2 == 0
                              ? AppTheme.line.withValues(alpha: .3)
                              : Colors.transparent,
                          width: 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ...gaps.map(
                (gap) => Positioned(
                  top: _topFor(gap.start),
                  left: 56,
                  right: 12,
                  child: GestureDetector(
                    onTap: () => onGapTap(gap),
                    child: _GapBlock(gap: gap),
                  ),
                ),
              ),
              ...timedTasks.map(
                (task) => _TaskBlock(
                  key: ValueKey('timeline-${task.id}'),
                  task: task,
                  date: date,
                  timelineKey: timelineKey,
                  conflicted: _isConflicted(task),
                  onEdit: () => onEditTask(task),
                  onToggle: () => onToggleTask(task),
                  onDelete: () => onDeleteTask(task),
                  onMove: (minutes) => onMoveTask(task, minutes),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TaskBlock extends StatelessWidget {
  const _TaskBlock({
    super.key,
    required this.task,
    required this.date,
    required this.timelineKey,
    required this.conflicted,
    required this.onEdit,
    required this.onToggle,
    required this.onDelete,
    required this.onMove,
  });

  final PlannerTask task;
  final DateTime date;
  final GlobalKey timelineKey;
  final bool conflicted;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onDelete;
  final ValueChanged<int> onMove;

  int get _start => task.startMinutes ?? _dayStartMinutes;
  int get _end => task.effectiveEndMinutes ?? _start + task.durationMinutes;

  double get _height => ((_end - _start) / _slotMinutes * _slotHeight)
      .clamp(_slotHeight * .78, _slotHeight * 8)
      .toDouble();

  @override
  Widget build(BuildContext context) {
    final top = ((_start - _dayStartMinutes) / _slotMinutes) * _slotHeight;
    final accent = _categoryColor(task.category);
    final body = _TaskBlockBody(
      task: task,
      date: date,
      accent: accent,
      height: _height,
      conflicted: conflicted,
      onEdit: onEdit,
      onToggle: onToggle,
      onDelete: onDelete,
    );
    return Positioned(
      top: top,
      left: 56,
      right: 12,
      child: LongPressDraggable<PlannerTask>(
        data: task,
        axis: Axis.vertical,
        feedback: Material(
          color: Colors.transparent,
          child: SizedBox(
            width: MediaQuery.sizeOf(context).width - 88,
            child: _TaskBlockBody(
              task: task,
              date: date,
              accent: accent,
              height: _height,
              conflicted: conflicted,
              isDragging: true,
              onEdit: onEdit,
              onToggle: onToggle,
              onDelete: onDelete,
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: .28, child: body),
        onDragEnd: (details) {
          final box =
              timelineKey.currentContext?.findRenderObject() as RenderBox?;
          if (box == null) return;
          final local = box.globalToLocal(details.offset);
          final slot = (local.dy / _slotHeight).round();
          final minutes = _dayStartMinutes + slot * _slotMinutes;
          onMove(
            (minutes - _start).abs() < _slotMinutes
                ? _start
                : minutes.clamp(
                    _dayStartMinutes,
                    _dayEndMinutes - task.effectiveDurationMinutes,
                  ),
          );
        },
        child: body,
      ),
    );
  }
}

class _TaskBlockBody extends StatelessWidget {
  const _TaskBlockBody({
    required this.task,
    required this.date,
    required this.accent,
    required this.height,
    required this.conflicted,
    required this.onEdit,
    required this.onToggle,
    required this.onDelete,
    this.isDragging = false,
  });

  final PlannerTask task;
  final DateTime date;
  final Color accent;
  final double height;
  final bool conflicted;
  final bool isDragging;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final overdue = _isOverdue(task, date);
    final borderColor = conflicted
        ? _coral
        : task.isPriority
        ? _gold
        : accent.withValues(alpha: .6);
    return GestureDetector(
      onTap: onEdit,
      child: Container(
        height: height,
        margin: const EdgeInsets.only(bottom: 3),
        padding: const EdgeInsets.fromLTRB(11, 5, 4, 5),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: isDragging ? .32 : .16),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor, width: conflicted ? 1.6 : 1.2),
          boxShadow: [
            if (!isDragging)
              BoxShadow(
                color: accent.withValues(alpha: .18),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (task.isPriority) ...[
                        const Icon(Icons.star_rounded, size: 12, color: _gold),
                        const SizedBox(width: 3),
                      ],
                      Expanded(
                        child: Text(
                          task.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: task.done
                                ? AppTheme.muted
                                : const Color(0xFF171425),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            decoration: task.done
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Text(
                        '${_time(task.startMinutes!)}'
                        ' – ${_time(task.effectiveEndMinutes ?? task.startMinutes! + 30)}',
                        style: TextStyle(
                          color: overdue ? _coral : AppTheme.muted,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (overdue) ...[
                        const SizedBox(width: 5),
                        const Text(
                          'OVERDUE',
                          style: TextStyle(
                            color: _coral,
                            fontSize: 7.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: .5,
                          ),
                        ),
                      ] else if (conflicted) ...[
                        const SizedBox(width: 5),
                        const Text(
                          'OVERLAP',
                          style: TextStyle(
                            color: _coral,
                            fontSize: 7.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: .5,
                          ),
                        ),
                      ],
                      const SizedBox(width: 6),
                      _EnergyBadge(energy: task.energy, dense: true),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onToggle,
              icon: Icon(
                task.done
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 18,
              ),
              color: task.done ? _mint : AppTheme.muted,
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              padding: EdgeInsets.zero,
              tooltip: task.done ? 'Mark pending' : 'Mark complete',
            ),
            PopupMenuButton<String>(
              tooltip: 'Plan options',
              padding: EdgeInsets.zero,
              icon: Icon(
                Icons.more_vert,
                size: 17,
                color: AppTheme.muted.withValues(alpha: .8),
              ),
              onSelected: (value) {
                switch (value) {
                  case 'edit':
                    onEdit();
                  case 'delete':
                    onDelete();
                  case 'toggle':
                    onToggle();
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(
                  value: 'toggle',
                  child: Text(task.done ? 'Mark pending' : 'Mark complete'),
                ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Text('Delete', style: TextStyle(color: _coral)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GapBlock extends StatelessWidget {
  const _GapBlock({required this.gap});
  final _Gap gap;

  @override
  Widget build(BuildContext context) {
    final height = ((gap.end - gap.start) / _slotMinutes * _slotHeight).clamp(
      20.0,
      double.infinity,
    );
    return Container(
      height: height,
      margin: const EdgeInsets.only(bottom: 2),
      decoration: BoxDecoration(
        color: _mint.withValues(alpha: .035),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: _mint.withValues(alpha: .16),
          style: BorderStyle.solid,
        ),
      ),
      child: height >= 34
          ? Center(
              child: Text(
                '+ ${_durationLabel(gap.end - gap.start)} free '
                '· ${_time(gap.start)} – ${_time(gap.end)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _mint.withValues(alpha: .72),
                  fontSize: 8.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          : null,
    );
  }
}

class _UnscheduledTaskTile extends StatelessWidget {
  const _UnscheduledTaskTile({
    required this.task,
    required this.date,
    required this.onEdit,
    required this.onToggle,
    required this.onDelete,
    required this.onSchedule,
    required this.onPriority,
    this.energyHeader = false,
  });

  final PlannerTask task;
  final DateTime date;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onDelete;
  final VoidCallback onSchedule;
  final VoidCallback onPriority;
  final bool energyHeader;

  @override
  Widget build(BuildContext context) {
    final accent = _categoryColor(task.category);
    final overdue = _isOverdue(task, date);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: task.isPriority
              ? _gold.withValues(alpha: .55)
              : AppTheme.line.withValues(alpha: .56),
        ),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: onToggle,
            customBorder: const CircleBorder(),
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: task.done ? _mint : Colors.transparent,
                border: Border.all(
                  color: task.done
                      ? _mint
                      : AppTheme.muted.withValues(alpha: .55),
                  width: 1.5,
                ),
              ),
              child: task.done
                  ? const Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: Color(0xFF171425),
                    )
                  : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: task.done ? AppTheme.muted : AppTheme.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    decoration: task.done ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _EnergyBadge(energy: task.energy, dense: true),
                    Text(
                      '${task.durationMinutes} min',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      task.category.label.toUpperCase(),
                      style: TextStyle(
                        color: accent,
                        fontSize: 8,
                        fontWeight: FontWeight.w900,
                        letterSpacing: .6,
                      ),
                    ),
                    if (overdue)
                      const Text(
                        'OVERDUE',
                        style: TextStyle(
                          color: _coral,
                          fontSize: 7.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: .5,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onPriority,
            tooltip: task.isPriority
                ? 'Remove from top three'
                : 'Add to top three',
            icon: Icon(
              task.isPriority ? Icons.star_rounded : Icons.star_outline_rounded,
              size: 18,
              color: task.isPriority ? _gold : AppTheme.muted,
            ),
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            padding: EdgeInsets.zero,
          ),
          IconButton(
            onPressed: onSchedule,
            tooltip: 'Put on the timeline',
            icon: const Icon(Icons.schedule_rounded, size: 17, color: _violet),
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            padding: EdgeInsets.zero,
          ),
          IconButton(
            onPressed: onDelete,
            tooltip: 'Delete plan',
            icon: const Icon(Icons.delete_outline, size: 17, color: _coral),
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            padding: EdgeInsets.zero,
          ),
        ],
      ),
    );
  }
}

class _TopThreeCard extends StatelessWidget {
  const _TopThreeCard({
    required this.priorities,
    required this.date,
    required this.onChoose,
    required this.onOpen,
    required this.onClear,
    required this.onToggle,
  });

  final List<PlannerTask> priorities;
  final DateTime date;
  final ValueChanged<int> onChoose;
  final ValueChanged<PlannerTask> onOpen;
  final ValueChanged<PlannerTask> onClear;
  final ValueChanged<PlannerTask> onToggle;

  PlannerTask? _forRank(int rank) {
    for (final task in priorities) {
      if (task.priorityRank == rank) return task;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF302653), Color(0xFF1B1B2B), Color(0xFF191B2A)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _gold.withValues(alpha: .28)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x303C2A76),
            blurRadius: 20,
            offset: Offset(0, 9),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.star_rounded, size: 15, color: _gold),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'TOP THREE',
                  style: TextStyle(
                    color: _gold,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              Text(
                '${priorities.length} / 3',
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          for (var rank = 1; rank <= 3; rank++)
            _PrioritySlot(
              rank: rank,
              task: _forRank(rank),
              date: date,
              onChoose: () => onChoose(rank),
              onOpen: (task) => onOpen(task),
              onClear: (task) => onClear(task),
              onToggle: (task) => onToggle(task),
            ),
        ],
      ),
    );
  }
}

class _PrioritySlot extends StatelessWidget {
  const _PrioritySlot({
    required this.rank,
    required this.task,
    required this.date,
    required this.onChoose,
    required this.onOpen,
    required this.onClear,
    required this.onToggle,
  });

  final int rank;
  final PlannerTask? task;
  final DateTime date;
  final VoidCallback onChoose;
  final ValueChanged<PlannerTask> onOpen;
  final ValueChanged<PlannerTask> onClear;
  final ValueChanged<PlannerTask> onToggle;

  Color get _rankColor => switch (rank) {
    1 => _gold,
    2 => _violet,
    _ => _mint,
  };

  @override
  Widget build(BuildContext context) {
    final current = task;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: current == null ? onChoose : () => onOpen(current),
        child: Container(
          padding: const EdgeInsets.fromLTRB(9, 7, 5, 7),
          decoration: BoxDecoration(
            color: current == null
                ? Colors.white.withValues(alpha: .035)
                : _rankColor.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: current == null
                  ? AppTheme.line.withValues(alpha: .5)
                  : _rankColor.withValues(alpha: .42),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: _rankColor.withValues(
                    alpha: current == null ? .16 : .95,
                  ),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  '$rank',
                  style: TextStyle(
                    color: current == null
                        ? _rankColor
                        : const Color(0xFF171425),
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: current == null
                    ? Text(
                        'Choose your #$rank focus',
                        style: TextStyle(
                          color: _rankColor.withValues(alpha: .85),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  current.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: current.done
                                        ? AppTheme.muted
                                        : const Color(0xFFF4F0FF),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    decoration: current.done
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                              if (_isOverdue(current, date))
                                const Padding(
                                  padding: EdgeInsets.only(left: 4),
                                  child: Text(
                                    'OVERDUE',
                                    style: TextStyle(
                                      color: _coral,
                                      fontSize: 7,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            current.startMinutes == null
                                ? 'Unscheduled · ${current.energy.label} energy'
                                : '${_time(current.startMinutes!)} · '
                                      '${current.energy.label} energy',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
              ),
              if (current != null)
                IconButton(
                  onPressed: () => onToggle(current),
                  tooltip: current.done ? 'Mark pending' : 'Mark complete',
                  icon: Icon(
                    current.done
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 17,
                  ),
                  color: current.done ? _mint : AppTheme.muted,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  padding: EdgeInsets.zero,
                ),
              IconButton(
                onPressed: current == null ? onChoose : () => onClear(current),
                tooltip: current == null ? 'Choose focus' : 'Clear priority',
                icon: Icon(
                  current == null ? Icons.add_rounded : Icons.close_rounded,
                  size: 17,
                ),
                color: current == null ? _rankColor : AppTheme.muted,
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EnergyBadge extends StatelessWidget {
  const _EnergyBadge({required this.energy, this.dense = false});
  final PlannerEnergy energy;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final color = _energyColor(energy);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 5 : 8,
        vertical: dense ? 1 : 3,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: .4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.bolt_rounded, size: dense ? 9 : 12, color: color),
          if (!dense) const SizedBox(width: 3),
          Text(
            dense ? energy.shortLabel : energy.label,
            style: TextStyle(
              color: color,
              fontSize: dense ? 7.5 : 9.5,
              fontWeight: FontWeight.w900,
              letterSpacing: dense ? .3 : .2,
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlapBanner extends StatelessWidget {
  const _OverlapBanner({required this.overlaps, required this.onTap});
  final List<_OverlapPair> overlaps;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: _coral.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _coral.withValues(alpha: .42)),
        ),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, size: 15, color: _coral),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                '${overlaps.length} overlapping '
                '${overlaps.length == 1 ? 'pair' : 'pairs'} — tap to review. '
                'Nothing moves on its own.',
                style: const TextStyle(
                  color: _coral,
                  fontSize: 9.5,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _DateRail extends StatelessWidget {
  const _DateRail({required this.selectedDate, required this.onSelect});
  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    return SizedBox(
      height: 72,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: 15,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final date = today.add(Duration(days: index - 7));
          final selected = DateUtils.isSameDay(date, selectedDate);
          final isToday = DateUtils.isSameDay(date, today);
          return InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => onSelect(date),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 52,
              decoration: BoxDecoration(
                color: selected ? _violet : AppTheme.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: selected
                      ? _violet
                      : AppTheme.line.withValues(alpha: .65),
                ),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: _violet.withValues(alpha: .2),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ]
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _weekday(date),
                    style: TextStyle(
                      color: selected
                          ? const Color(0xFF28213D)
                          : AppTheme.muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${date.day}',
                    style: TextStyle(
                      color: selected ? const Color(0xFF171425) : AppTheme.ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  if (isToday)
                    Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: selected ? const Color(0xFF171425) : _mint,
                        shape: BoxShape.circle,
                      ),
                    )
                  else
                    const SizedBox(height: 4),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _weekday(DateTime date) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[date.weekday - 1];
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.date,
    required this.total,
    required this.completed,
    required this.ratio,
  });

  final DateTime date;
  final int total;
  final int completed;
  final double ratio;

  @override
  Widget build(BuildContext context) {
    final safeRatio = ratio.clamp(0.0, 1.0).toDouble();
    final percent = (safeRatio * 100).round();
    return Container(
      height: 145,
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 15),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF302653), Color(0xFF1B1B2B), Color(0xFF191B2A)],
        ),
        borderRadius: BorderRadius.circular(27),
        border: Border.all(color: _violet.withValues(alpha: .24)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x303C2A76),
            blurRadius: 23,
            offset: Offset(0, 11),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_dateLabel(date)}${_weekdayFull(date.weekday)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFC7B8FF),
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
                const Spacer(),
                Text(
                  total == 0 ? 'A clear page' : '$completed of $total done',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 20,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.4,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  total == 0
                      ? 'Add a plan when you are ready.'
                      : '$percent% of today is in orbit.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 10,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          SizedBox(
            width: 62,
            height: 62,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: safeRatio,
                    strokeWidth: 6,
                    strokeCap: StrokeCap.round,
                    backgroundColor: Colors.white.withValues(alpha: .08),
                    valueColor: const AlwaysStoppedAnimation<Color>(_violet),
                  ),
                ),
                Text(
                  '$percent%',
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _dateLabel(DateTime date) {
    final today = DateUtils.dateOnly(DateTime.now());
    if (DateUtils.isSameDay(date, today)) return 'TODAY · ';
    if (DateUtils.isSameDay(date, today.add(const Duration(days: 1)))) {
      return 'TOMORROW · ';
    }
    return '';
  }
}

String _weekdayFull(int day) => const [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
][day - 1];

class _IntentionCard extends StatelessWidget {
  const _IntentionCard({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(15, 13, 15, 12),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(21),
      border: Border.all(color: AppTheme.line.withValues(alpha: .65)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: _violet.withValues(alpha: .13),
            borderRadius: BorderRadius.circular(11),
          ),
          child: const Icon(Icons.wb_sunny_outlined, size: 17, color: _violet),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'A little intention',
                style: TextStyle(
                  color: AppTheme.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              TextField(
                controller: controller,
                onChanged: onChanged,
                maxLength: 100,
                maxLines: 2,
                minLines: 1,
                style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                decoration: const InputDecoration(
                  hintText: 'What would make today feel good?',
                  counterText: '',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.only(top: 5),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.trailing,
    this.action,
  });
  final String title;
  final String trailing;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            color: AppTheme.ink,
            fontSize: 20,
            fontWeight: FontWeight.w800,
            letterSpacing: -.4,
          ),
        ),
      ),
      Text(
        trailing.toUpperCase(),
        style: const TextStyle(
          color: AppTheme.muted,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
      ?action,
    ],
  );
}

class _CategoryFilter extends StatelessWidget {
  const _CategoryFilter({required this.selected, required this.onSelect});
  final PlannerCategory? selected;
  final ValueChanged<PlannerCategory?> onSelect;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 32,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        _FilterPill(
          label: 'All',
          selected: selected == null,
          onTap: () => onSelect(null),
        ),
        ...PlannerCategory.values.map(
          (category) => Padding(
            padding: const EdgeInsets.only(left: 7),
            child: _FilterPill(
              label: category.label,
              selected: selected == category,
              onTap: () => onSelect(selected == category ? null : category),
            ),
          ),
        ),
      ],
    ),
  );
}

class _EnergyFilter extends StatelessWidget {
  const _EnergyFilter({required this.selected, required this.onSelect});
  final PlannerEnergy? selected;
  final ValueChanged<PlannerEnergy?> onSelect;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 32,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        _FilterPill(
          label: 'Any energy',
          selected: selected == null,
          onTap: () => onSelect(null),
        ),
        ...PlannerEnergy.values.map(
          (energy) => Padding(
            padding: const EdgeInsets.only(left: 7),
            child: _FilterPill(
              label: energy.label,
              selected: selected == energy,
              color: _energyColor(energy),
              onTap: () => onSelect(selected == energy ? null : energy),
            ),
          ),
        ),
      ],
    ),
  );
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.color = _violet,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(18),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: selected ? color.withValues(alpha: .18) : AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: selected
              ? color.withValues(alpha: .55)
              : AppTheme.line.withValues(alpha: .55),
        ),
      ),
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            color: selected ? color : AppTheme.muted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

class _EmptyPlanner extends StatelessWidget {
  const _EmptyPlanner({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppTheme.line.withValues(alpha: .6)),
    ),
    child: Column(
      children: [
        Icon(Icons.auto_awesome_rounded, color: _violet.withValues(alpha: .8)),
        const SizedBox(height: 10),
        const Text(
          'Nothing planned yet',
          style: TextStyle(
            color: AppTheme.ink,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Add a plan, give it a time, and Orbit will show your free space '
          'and keep your top three priorities close.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppTheme.muted, fontSize: 10.5, height: 1.45),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add_rounded, size: 17),
          label: const Text('ADD A PLAN'),
        ),
      ],
    ),
  );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, color: _coral, size: 34),
          const SizedBox(height: 12),
          const Text(
            'Planner unavailable',
            style: TextStyle(
              color: AppTheme.ink,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.muted, height: 1.5),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('TRY AGAIN')),
        ],
      ),
    ),
  );
}

class _SoftFooter extends StatelessWidget {
  const _SoftFooter();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.spa_outlined, color: _mint.withValues(alpha: .7), size: 15),
        const SizedBox(width: 7),
        const Text(
          'Leave space for the unexpected.',
          style: TextStyle(color: AppTheme.muted, fontSize: 10),
        ),
      ],
    ),
  );
}

class _TaskEditor extends StatefulWidget {
  const _TaskEditor({
    this.task,
    required this.otherTasks,
    required this.date,
    this.initialStartMinutes,
    this.notificationsEnabled = false,
  });

  final PlannerTask? task;
  final int? initialStartMinutes;
  final List<PlannerTask> otherTasks;
  final DateTime date;
  final bool notificationsEnabled;

  @override
  State<_TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<_TaskEditor> {
  late final TextEditingController _title;
  late final TextEditingController _note;
  late PlannerCategory _category;
  late PlannerEnergy _energy;
  int? _startMinutes;
  int _duration = 30;
  bool _important = false;
  int? _priorityRank;

  static const _durations = [15, 30, 45, 60, 90, 120];

  @override
  void initState() {
    super.initState();
    final task = widget.task;
    _title = TextEditingController(text: task?.title ?? '');
    _note = TextEditingController(text: task?.note ?? '');
    _category = task?.category ?? PlannerCategory.focus;
    _energy = task?.energy ?? PlannerEnergy.medium;
    _startMinutes = task?.startMinutes ?? widget.initialStartMinutes;
    _duration = task?.durationMinutes ?? 30;
    _important = task?.important ?? false;
    _priorityRank = task?.priorityRank;
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final initial = _startMinutes == null
        ? TimeOfDay.fromDateTime(DateTime.now().add(const Duration(hours: 1)))
        : TimeOfDay(hour: _startMinutes! ~/ 60, minute: _startMinutes! % 60);
    final time = await showTimePicker(context: context, initialTime: initial);
    if (time != null) {
      setState(() => _startMinutes = time.hour * 60 + time.minute);
    }
  }

  PlannerTask _buildTask() {
    final start = _startMinutes;
    return PlannerTask(
      id: widget.task?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      title: _title.text.trim(),
      category: _category,
      done: widget.task?.done ?? false,
      createdAt: widget.task?.createdAt ?? DateTime.now(),
      startMinutes: start,
      endMinutes: start == null
          ? null
          : (start + _duration).clamp(start + 5, 24 * 60),
      durationMinutes: _duration,
      note: _note.text.trim(),
      important: _important,
      priority: widget.task?.priority ?? 10,
      energy: _energy,
      priorityRank: _priorityRank,
    );
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    final task = _buildTask();
    final conflicts = widget.otherTasks
        .where((other) => other.overlaps(task))
        .toList();
    if (conflicts.isNotEmpty) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: const Text('This overlaps another plan'),
          content: Text(
            '${conflicts.map((item) => item.title).join(', ')} already '
            'occupies that time. Save anyway?',
            style: const TextStyle(color: AppTheme.muted, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('EDIT TIMES'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('SAVE ANYWAY'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }
    Navigator.pop(context, task);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 25),
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 37,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.line,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 21),
              Text(
                widget.task == null ? 'Add to your day' : 'Shape this plan',
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 17),
              TextField(
                controller: _title,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'What do you want to do?',
                  hintText: 'A small, doable step',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 14),
              const _EditorLabel('Energy'),
              const SizedBox(height: 7),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: PlannerEnergy.values
                    .map(
                      (energy) => ChoiceChip(
                        avatar: Icon(
                          Icons.bolt_rounded,
                          size: 14,
                          color: _energyColor(energy),
                        ),
                        label: Text(energy.label),
                        selected: _energy == energy,
                        onSelected: (_) => setState(() => _energy = energy),
                        selectedColor: _energyColor(
                          energy,
                        ).withValues(alpha: .2),
                        backgroundColor: AppTheme.surfaceRaised,
                        labelStyle: TextStyle(
                          color: _energy == energy
                              ? _energyColor(energy)
                              : AppTheme.muted,
                          fontSize: 11,
                        ),
                        side: BorderSide(
                          color: _energy == energy
                              ? _energyColor(energy).withValues(alpha: .6)
                              : AppTheme.line,
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 5),
              Text(
                _energy.description,
                style: const TextStyle(color: AppTheme.muted, fontSize: 9.5),
              ),
              const SizedBox(height: 15),
              const _EditorLabel('Find its orbit'),
              const SizedBox(height: 9),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: PlannerCategory.values
                    .map(
                      (category) => ChoiceChip(
                        label: Text(category.label),
                        selected: _category == category,
                        onSelected: (_) => setState(() => _category = category),
                        selectedColor: _violet.withValues(alpha: .23),
                        backgroundColor: AppTheme.surfaceRaised,
                        labelStyle: TextStyle(
                          color: _category == category
                              ? const Color(0xFFD8CEFF)
                              : AppTheme.muted,
                          fontSize: 11,
                        ),
                        side: BorderSide(
                          color: _category == category
                              ? _violet.withValues(alpha: .6)
                              : AppTheme.line,
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 15),
              const _EditorLabel('Time and duration'),
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickTime,
                    icon: const Icon(Icons.schedule_rounded, size: 17),
                    label: Text(
                      _startMinutes == null
                          ? 'Add a time'
                          : _time(_startMinutes!),
                    ),
                  ),
                  if (_startMinutes != null)
                    IconButton(
                      onPressed: () => setState(() => _startMinutes = null),
                      icon: const Icon(Icons.close_rounded, size: 17),
                      tooltip: 'Remove time',
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _durations
                    .map(
                      (minutes) => ChoiceChip(
                        label: Text(_durationLabel(minutes)),
                        selected: _duration == minutes,
                        onSelected: (_) => setState(() => _duration = minutes),
                        selectedColor: _mint.withValues(alpha: .18),
                        backgroundColor: AppTheme.surfaceRaised,
                        labelStyle: TextStyle(
                          color: _duration == minutes ? _mint : AppTheme.muted,
                          fontSize: 10,
                        ),
                        side: BorderSide(
                          color: _duration == minutes
                              ? _mint.withValues(alpha: .55)
                              : AppTheme.line,
                        ),
                      ),
                    )
                    .toList(),
              ),
              if (_startMinutes == null)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Unscheduled plans stay in your waiting list until you '
                    'place them on the timeline.',
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontSize: 9.5,
                      height: 1.4,
                    ),
                  ),
                ),
              const SizedBox(height: 15),
              const _EditorLabel('Top three'),
              const SizedBox(height: 7),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  ChoiceChip(
                    label: const Text('Not a priority'),
                    selected: _priorityRank == null,
                    onSelected: (_) => setState(() => _priorityRank = null),
                    selectedColor: _violet.withValues(alpha: .18),
                    backgroundColor: AppTheme.surfaceRaised,
                    labelStyle: TextStyle(
                      color: _priorityRank == null
                          ? const Color(0xFFD8CEFF)
                          : AppTheme.muted,
                      fontSize: 10.5,
                    ),
                    side: BorderSide(
                      color: _priorityRank == null
                          ? _violet.withValues(alpha: .5)
                          : AppTheme.line,
                    ),
                  ),
                  for (var rank = 1; rank <= 3; rank++)
                    ChoiceChip(
                      avatar: const Icon(
                        Icons.star_rounded,
                        size: 14,
                        color: _gold,
                      ),
                      label: Text('Priority $rank'),
                      selected: _priorityRank == rank,
                      onSelected: (_) => setState(() => _priorityRank = rank),
                      selectedColor: _gold.withValues(alpha: .17),
                      backgroundColor: AppTheme.surfaceRaised,
                      labelStyle: TextStyle(
                        color: _priorityRank == rank ? _gold : AppTheme.muted,
                        fontSize: 10.5,
                      ),
                      side: BorderSide(
                        color: _priorityRank == rank
                            ? _gold.withValues(alpha: .55)
                            : AppTheme.line,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 15),
              TextField(
                controller: _note,
                maxLines: 2,
                maxLength: 180,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'A note to future you (optional)',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () => setState(() => _important = !_important),
                    icon: Icon(
                      _important
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      color: _important ? _gold : AppTheme.muted,
                    ),
                    label: Text(_important ? 'Focus' : 'Mark focus'),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Icon(
                        widget.notificationsEnabled
                            ? Icons.notifications_active_outlined
                            : Icons.notifications_off_outlined,
                        size: 14,
                        color: AppTheme.muted,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        widget.notificationsEnabled
                            ? 'Reminder at start'
                            : 'Reminders off',
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 9.5,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: _violet,
                    foregroundColor: const Color(0xFF171425),
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                  child: Text(
                    widget.task == null ? 'Add to my day' : 'Save changes',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _EditorLabel extends StatelessWidget {
  const _EditorLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      color: AppTheme.muted,
      fontSize: 11,
      fontWeight: FontWeight.w700,
    ),
  );
}

String _time(int minutes) {
  final hour = minutes ~/ 60;
  final minute = minutes % 60;
  final suffix = hour >= 12 ? 'PM' : 'AM';
  final hour12 = hour % 12 == 0 ? 12 : hour % 12;
  return '$hour12:${minute.toString().padLeft(2, '0')} $suffix';
}

String _tick(int hour) {
  final hour12 = hour % 12 == 0 ? 12 : hour % 12;
  return '$hour12${hour < 12 ? 'a' : 'p'}';
}

String _durationLabel(int minutes) {
  if (minutes < 60) return '$minutes min';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '${hours}h' : '${hours}h ${rest}m';
}

Color _energyColor(PlannerEnergy energy) => switch (energy) {
  PlannerEnergy.low => _sky,
  PlannerEnergy.medium => _mint,
  PlannerEnergy.high => _coral,
};

Color _categoryColor(PlannerCategory category) => switch (category) {
  PlannerCategory.focus => _violet,
  PlannerCategory.personal => _pink,
  PlannerCategory.health => _mint,
  PlannerCategory.errands => _peach,
  PlannerCategory.rest => _sky,
};

bool _isOverdue(PlannerTask task, DateTime date) {
  if (task.done) return false;
  final today = DateUtils.dateOnly(DateTime.now());
  final day = DateUtils.dateOnly(date);
  if (day.isBefore(today)) return true;
  if (!DateUtils.isSameDay(day, today)) return false;
  final end = task.effectiveEndMinutes;
  if (end == null) return false;
  final now = DateTime.now();
  return now.hour * 60 + now.minute > end;
}
