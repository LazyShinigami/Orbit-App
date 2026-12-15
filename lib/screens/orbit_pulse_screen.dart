import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_user_provider.dart';
import '../data/firestore_pulse_repository.dart';
import '../models/orbit_pulse.dart';
import '../services/drive_backup_service.dart';
import '../services/pulse_calculations_service.dart';
import '../services/pulse_notification_service.dart';
import '../services/pulse_widget_service.dart';
import '../services/pulse_widget_sync_service.dart';
import '../theme/app_theme.dart';
import 'orbit_pulse_editors.dart';

const Color _violet = Color(0xFFAA96FF);
const Color _mint = Color(0xFF8EE6D1);
const Color _gold = Color(0xFFFFD978);
const Color _coral = Color(0xFFFFA991);
const Color _sky = Color(0xFF91B7FF);

class OrbitPulseScreen extends StatefulWidget {
  const OrbitPulseScreen({super.key});

  @override
  State<OrbitPulseScreen> createState() => _OrbitPulseScreenState();
}

class _OrbitPulseScreenState extends State<OrbitPulseScreen>
    with WidgetsBindingObserver {
  late final FirestorePulseRepository _repository;
  PulseData _data = PulseData.empty();
  bool _loading = true;
  bool _busy = false;
  bool _showArchivedHabits = false;
  bool _showCompletedGoals = false;
  bool _notificationsEnabled = false;
  String? _error;
  int _section = 0;
  late DateTime _month;
  StreamSubscription<String>? _widgetSubscription;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthUserProvider>().user;
    _repository = FirestorePulseRepository(
      userId: user.uid,
      email: user.email ?? '',
    );
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    WidgetsBinding.instance.addObserver(this);
    _widgetSubscription = PulseWidgetService.changes.listen((event) {
      if (event == 'changed') unawaited(_mergeWidgetChanges());
    });
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _widgetSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_resumeFromBackground());
  }

  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      try {
        await PulseNotificationService.instance.initialize(_repository.userId);
        _notificationsEnabled =
            PulseNotificationService.instance.isPermissionGranted;
      } catch (_) {
        _notificationsEnabled = false;
      }
      await PulseWidgetService.prepareForUser(_repository.userId);
      await PulseWidgetSyncService.mergePending(_repository);
      final data = await _repository.load();
      if (!mounted) return;
      _data = data;
      setState(() => _loading = false);
      await _repository.retryPending();
      await _syncSideEffects();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Orbit Pulse could not be opened. $error';
        _loading = false;
      });
    }
  }

  Future<void> _resumeFromBackground() async {
    try {
      await PulseWidgetSyncService.mergePending(_repository);
      await _repository.retryPending();
      final data = await _repository.load();
      if (!mounted) return;
      setState(() => _data = data);
      await _syncSideEffects();
    } catch (_) {
      // A background refresh failure leaves the last local state visible.
    }
  }

  Future<void> _mergeWidgetChanges() async {
    try {
      await PulseWidgetSyncService.mergePending(_repository);
    } catch (_) {
      // The pending queue remains for the next app resume.
    }
    await _reloadLocal();
  }

  Future<void> _reloadLocal() async {
    try {
      final data = await _repository.loadLocal();
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = null;
      });
      await _syncSideEffects();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Pulse data could not be refreshed. $error');
    }
  }

  Future<void> _reloadCloud() async {
    try {
      final data = await _repository.load();
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = null;
      });
      await _syncSideEffects();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Pulse data could not be refreshed. $error');
    }
  }

  Future<void> _syncSideEffects() async {
    try {
      await PulseWidgetService.updateToday(_data);
    } catch (_) {
      // The widget is optional.
    }
    try {
      if (_data.settings.remindersEnabled) {
        await PulseNotificationService.instance.reschedule(_data);
      } else {
        await PulseNotificationService.instance.cancelScheduled();
      }
      _notificationsEnabled =
          PulseNotificationService.instance.isPermissionGranted;
    } catch (_) {
      // Reminders never block the main feature.
    }
  }

  Future<void> _setHabitState(
    PulseHabit habit,
    DateTime date,
    PulseLogState? state,
  ) async {
    final day = pulseDateOnly(date);
    final key = pulseLogKey(habit.id, day);
    final existing = _data.logs[key];
    final next = existing?.state == state ? null : state;
    try {
      setState(() => _busy = true);
      if (next == null) {
        await _repository.deleteLog(key);
      } else {
        await _repository.saveLog(
          PulseHabitLog(
            habitId: habit.id,
            date: day,
            state: next,
            updatedAt: DateTime.now(),
          ),
        );
      }
      await _repository.retryPending();
      await _reloadLocal();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editHabit([PulseHabit? habit]) async {
    final result = await showPulseHabitEditor(
      context,
      initial: habit,
      goals: _data.goals,
    );
    if (result == null) return;
    try {
      setState(() => _busy = true);
      await _repository.saveHabit(result);
      await _repository.retryPending();
      await _reloadLocal();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleHabitArchive(PulseHabit habit) async {
    final archived = !habit.archived;
    try {
      setState(() => _busy = true);
      await _repository.saveHabit(
        habit.copyWith(archived: archived, updatedAt: DateTime.now()),
      );
      await _repository.retryPending();
      await _reloadLocal();
      _showMessage(archived ? 'Habit archived.' : 'Habit restored.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteHabit(PulseHabit habit) async {
    final confirmed = await _confirm(
      title: 'Delete ${habit.name}?',
      message:
          'The habit will be removed from Orbit Pulse. Existing check-ins '
          'remain stored locally and in your backup.',
      action: 'Delete habit',
    );
    if (!confirmed) return;
    try {
      setState(() => _busy = true);
      await _repository.deleteHabit(habit.id);
      await _repository.retryPending();
      await _reloadLocal();
      _showMessage('Habit deleted.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editGoal([PulseGoal? goal]) async {
    final result = await showPulseGoalEditor(context, initial: goal);
    if (result == null) return;
    try {
      setState(() => _busy = true);
      await _repository.saveGoal(result);
      await _repository.retryPending();
      await _reloadLocal();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateGoalProgress(PulseGoal goal) async {
    final value = await showPulseProgressDialog(context, goal: goal);
    if (value == null) return;
    try {
      setState(() => _busy = true);
      await _repository.saveGoal(
        goal.copyWith(current: value, updatedAt: DateTime.now()),
      );
      await _repository.retryPending();
      await _reloadLocal();
      final refreshed = _data.goalById(goal.id);
      if (refreshed != null && refreshed.complete) {
        _showMessage('Goal complete. A little orbit well travelled.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleGoalArchive(PulseGoal goal) async {
    final archived = !goal.archived;
    try {
      setState(() => _busy = true);
      await _repository.saveGoal(
        goal.copyWith(archived: archived, updatedAt: DateTime.now()),
      );
      await _repository.retryPending();
      await _reloadLocal();
      _showMessage(archived ? 'Goal archived.' : 'Goal restored.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteGoal(PulseGoal goal) async {
    final confirmed = await _confirm(
      title: 'Delete ${goal.title}?',
      message:
          'The goal will be removed. Linked habits stay independent and keep '
          'their own history.',
      action: 'Delete goal',
    );
    if (!confirmed) return;
    try {
      setState(() => _busy = true);
      await _repository.deleteGoal(goal.id);
      await _repository.retryPending();
      await _reloadLocal();
      _showMessage('Goal deleted.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestNotificationPermission() async {
    try {
      final granted = await PulseNotificationService.instance
          .requestPermission();
      if (!mounted) return;
      setState(() => _notificationsEnabled = granted);
      if (granted) {
        await PulseNotificationService.instance.markPrompted();
        await _syncSideEffects();
      } else {
        _showMessage(
          'Notifications are disabled for Orbit. Enable them in Android '
          'settings to use Pulse reminders.',
        );
      }
    } catch (error) {
      _showMessage('Notification permission could not be requested. $error');
    }
  }

  Future<void> _toggleReminders(bool enabled) async {
    final settings = _data.settings.copyWith(
      remindersEnabled: enabled,
      updatedAt: DateTime.now(),
    );
    try {
      setState(() => _busy = true);
      await _repository.saveSettings(settings);
      if (!mounted) return;
      setState(
        () => _data = PulseData(
          habits: _data.habits,
          goals: _data.goals,
          logs: _data.logs,
          settings: settings,
        ),
      );
      await _syncSideEffects();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleQuietHours(bool enabled) async {
    final settings = _data.settings.copyWith(
      quietHoursEnabled: enabled,
      updatedAt: DateTime.now(),
    );
    try {
      await _repository.saveSettings(settings);
      await _reloadLocal();
    } catch (error) {
      _showMessage('Quiet hours could not be saved. $error');
    }
  }

  Future<void> _pickQuietTime({required bool start}) async {
    final current = start
        ? _data.settings.quietStartMinute
        : _data.settings.quietEndMinute;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (picked == null) return;
    final minute = picked.hour * 60 + picked.minute;
    final settings = _data.settings.copyWith(
      quietStartMinute: start ? minute : _data.settings.quietStartMinute,
      quietEndMinute: start ? _data.settings.quietEndMinute : minute,
      updatedAt: DateTime.now(),
    );
    try {
      await _repository.saveSettings(settings);
      await _reloadLocal();
    } catch (error) {
      _showMessage('Quiet hours could not be saved. $error');
    }
  }

  Future<void> _restoreFromDrive() async {
    final user = context.read<AuthUserProvider>().user;
    final confirmed = await _confirm(
      title: 'Restore Orbit Pulse?',
      message:
          'Merge the latest Orbit Pulse folder from your active Google Drive '
          'backup. Records are matched by id and date, so restoring twice '
          'does not create duplicates.',
      action: 'Restore',
    );
    if (!confirmed) return;
    try {
      setState(() => _busy = true);
      final summary = await DriveBackupService().restoreOrbitPulse(user: user);
      await _repository.retryPending();
      await _reloadLocal();
      final records = summary.totalRecords;
      _showMessage(
        records == 0
            ? 'Orbit Pulse backup had no newer records.'
            : 'Restored $records Orbit Pulse records.',
      );
    } catch (error) {
      _showMessage('Orbit Pulse restore failed. $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openDay(DateTime date) async {
    final day = pulseDateOnly(date);
    if (day.isAfter(pulseDateOnly(DateTime.now()))) {
      _showMessage('Future days open when they arrive.');
      return;
    }
    var selected = day;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final summary = PulseCalculations.summaryFor(_data, selected);
          final habits = _data.habitsScheduledOn(selected);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          pulseShortDate(selected),
                          style: const TextStyle(
                            color: AppTheme.ink,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Previous day',
                        onPressed: () => setSheetState(
                          () => selected = selected.subtract(
                            const Duration(days: 1),
                          ),
                        ),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      IconButton(
                        tooltip: 'Next day',
                        onPressed:
                            selected.isBefore(pulseDateOnly(DateTime.now()))
                            ? () => setSheetState(
                                () => selected = selected.add(
                                  const Duration(days: 1),
                                ),
                              )
                            : null,
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    summary.scheduled == 0
                        ? 'No habits were scheduled for this day.'
                        : '${summary.done} of ${summary.scheduled} complete · '
                              '${summary.partial} partial · '
                              '${summary.skipped} skipped',
                    style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 14),
                  if (habits.isEmpty)
                    const Text(
                      'A quiet, unscheduled day.',
                      style: TextStyle(color: AppTheme.muted),
                    )
                  else
                    for (final habit in habits)
                      _habitStateRow(
                        habit,
                        selected,
                        compact: true,
                        onChanged: (state) async {
                          await _setHabitState(habit, selected, state);
                          if (!mounted) return;
                          setSheetState(() {});
                        },
                      ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: _coral),
            child: Text(action),
          ),
        ],
      ),
    );
    return result == true;
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.track_changes_rounded, color: _violet, size: 20),
            SizedBox(width: 9),
            Text('Orbit Pulse', style: TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _busy ? null : _reloadCloud,
            icon: const Icon(Icons.refresh_rounded, size: 20),
          ),
        ],
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      floatingActionButton: _section == 1 || _section == 2
          ? FloatingActionButton.extended(
              backgroundColor: _violet,
              foregroundColor: const Color(0xFF171425),
              onPressed: _busy
                  ? null
                  : () => _section == 1 ? _editHabit() : _editGoal(),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: Text(_section == 1 ? 'New habit' : 'New goal'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _violet))
          : Column(
              children: [
                _sectionBar(),
                if (_error != null) _errorBanner(),
                Expanded(child: _sectionBody()),
              ],
            ),
    );
  }

  Widget _sectionBar() {
    const labels = ['Overview', 'Habits', 'Goals', 'Settings'];
    const icons = [
      Icons.space_dashboard_rounded,
      Icons.checklist_rounded,
      Icons.flag_rounded,
      Icons.tune_rounded,
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppTheme.line)),
      ),
      child: Row(
        children: [
          for (var index = 0; index < labels.length; index++)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: index == 3 ? 0 : 5),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _section = index),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: _section == index
                          ? _violet.withValues(alpha: .16)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _section == index
                            ? _violet.withValues(alpha: .4)
                            : AppTheme.line,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          icons[index],
                          size: 17,
                          color: _section == index ? _violet : AppTheme.muted,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          labels[index],
                          style: TextStyle(
                            color: _section == index
                                ? AppTheme.ink
                                : AppTheme.muted,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _errorBanner() => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
    color: _coral.withValues(alpha: .12),
    child: Text(
      _error!,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: _coral, fontSize: 11),
    ),
  );

  Widget _sectionBody() {
    final child = switch (_section) {
      0 => _overviewSection(),
      1 => _habitsSection(),
      2 => _goalsSection(),
      _ => _settingsSection(),
    };
    return RefreshIndicator(
      color: _violet,
      onRefresh: _reloadCloud,
      child: child,
    );
  }

  Widget _overviewSection() {
    final today = pulseDateOnly(DateTime.now());
    final summary = PulseCalculations.summaryFor(_data, today);
    final streak = PulseCalculations.activeStreak(_data, today: today);
    final week = PulseCalculations.weekSummary(_data, today: today);
    final todaysHabits = _data.habitsScheduledOn(today);
    final activeGoals = _data.activeGoals;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 110),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Today · ${pulseShortDate(today)}',
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.5,
                ),
              ),
            ),
            Text(
              '${summary.done}/${summary.scheduled}',
              style: const TextStyle(
                color: _mint,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Small repeats. Quiet momentum.',
          style: TextStyle(color: AppTheme.muted, fontSize: 12),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF2E2750), Color(0xFF202238)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _violet.withValues(alpha: .25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'TODAY’S RHYTHM',
                          style: TextStyle(
                            color: Color(0xFFC7B8FF),
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          summary.scheduled == 0
                              ? 'A fresh page.'
                              : '${summary.done} of ${summary.scheduled} complete',
                          style: const TextStyle(
                            color: AppTheme.ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: _gold.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _gold.withValues(alpha: .25)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '$streak',
                          style: const TextStyle(
                            color: _gold,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const Text(
                          'STREAK',
                          style: TextStyle(
                            color: _gold,
                            fontSize: 7,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .8,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  minHeight: 7,
                  value: summary.scheduled == 0 ? 0 : summary.ratio,
                  backgroundColor: const Color(0xFF3D3955),
                  color: _violet,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                summary.scheduled == 0
                    ? 'Add a habit and let today find its rhythm.'
                    : summary.done >= summary.scheduled
                    ? 'Every scheduled habit is complete. Beautifully steady.'
                    : '${summary.unlogged} still open · '
                          '${summary.partial} partial · ${summary.skipped} skipped',
                style: const TextStyle(
                  color: Color(0xFFB7B2C9),
                  fontSize: 11,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _weekStrip(week),
        const SizedBox(height: 22),
        _sectionHeader(
          'TODAY’S HABITS',
          action: 'Manage',
          onAction: () => setState(() => _section = 1),
        ),
        if (todaysHabits.isEmpty)
          _emptyCard(
            icon: Icons.checklist_rounded,
            title: 'Nothing scheduled today',
            message:
                'Create a habit or enjoy the open space. Unscheduled days are '
                'never counted as misses.',
            action: 'Create a habit',
            onAction: _editHabit,
          )
        else
          for (final habit in todaysHabits)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _habitStateRow(
                habit,
                today,
                onChanged: (state) => _setHabitState(habit, today, state),
              ),
            ),
        const SizedBox(height: 18),
        _sectionHeader(
          'GOALS IN MOTION',
          action: 'All goals',
          onAction: () => setState(() => _section = 2),
        ),
        if (activeGoals.isEmpty)
          _emptyCard(
            icon: Icons.flag_rounded,
            title: 'Give something a horizon',
            message: 'A measurable goal makes progress visible without noise.',
            action: 'Create a goal',
            onAction: _editGoal,
          )
        else
          for (final goal in activeGoals.take(2))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _goalMiniCard(goal),
            ),
        const SizedBox(height: 18),
        _calendarCard(),
      ],
    );
  }

  Widget _weekStrip(PulseWeekSummary week) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 11),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'LAST 7 DAYS',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              Text(
                week.scheduled == 0 ? '—' : '${(week.ratio * 100).round()}%',
                style: const TextStyle(
                  color: _mint,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              for (final day in week.days)
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        pulseWeekdayShort(day.date.weekday).substring(0, 1),
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        height: 26,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: day.scheduled == 0
                              ? AppTheme.surfaceRaised
                              : _violet.withValues(
                                  alpha: .12 + day.ratio * .55,
                                ),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: day.isComplete
                                ? _mint.withValues(alpha: .55)
                                : Colors.transparent,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${day.date.day}',
                          style: TextStyle(
                            color: day.isComplete ? _mint : AppTheme.ink,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${week.done} completed of ${week.scheduled} scheduled · '
            '${week.partial} partial · ${week.skipped} skipped',
            style: const TextStyle(color: AppTheme.muted, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _habitsSection() {
    final habits = _showArchivedHabits
        ? _data.habits.where((habit) => habit.archived).toList()
        : _data.activeHabits;
    habits.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 110),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Habits',
                style: TextStyle(
                  color: AppTheme.ink,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            ChoiceChip(
              label: Text(_showArchivedHabits ? 'Archived' : 'Active'),
              selected: _showArchivedHabits,
              onSelected: (value) =>
                  setState(() => _showArchivedHabits = value),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          _showArchivedHabits
              ? 'Archived habits keep their history and stop being scheduled.'
              : 'Daily, selected weekdays, or a flexible weekly target.',
          style: const TextStyle(color: AppTheme.muted, fontSize: 11),
        ),
        const SizedBox(height: 16),
        if (habits.isEmpty)
          _emptyCard(
            icon: _showArchivedHabits
                ? Icons.inventory_2_outlined
                : Icons.checklist_rounded,
            title: _showArchivedHabits
                ? 'Nothing archived'
                : 'Your first habit starts small',
            message: _showArchivedHabits
                ? 'Habits you archive will wait here without losing their logs.'
                : 'Choose what repeats, when it counts, and how you want to be reminded.',
            action: _showArchivedHabits ? null : 'Create a habit',
            onAction: _showArchivedHabits ? null : _editHabit,
          )
        else
          for (final habit in habits)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _habitCard(habit),
            ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _editHabit(),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add another habit'),
        ),
      ],
    );
  }

  Widget _habitCard(PulseHabit habit) {
    final today = pulseDateOnly(DateTime.now());
    final current = PulseCalculations.currentStreak(_data, habit, today: today);
    final longest = PulseCalculations.longestStreak(_data, habit, today: today);
    final rate = PulseCalculations.completionRate(_data, habit, today: today);
    final linkedGoal = habit.goalId == null
        ? null
        : _data.goalById(habit.goalId!);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: habit.accent.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  habit.frequency == PulseHabitFrequency.timesPerWeek
                      ? Icons.loop_rounded
                      : Icons.repeat_rounded,
                  color: habit.accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      habit.name,
                      style: const TextStyle(
                        color: AppTheme.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${habit.detail} · started ${pulseShortDate(habit.startDate)}',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded, size: 19),
                color: AppTheme.surfaceRaised,
                onSelected: (value) {
                  switch (value) {
                    case 'edit':
                      _editHabit(habit);
                    case 'archive':
                      _toggleHabitArchive(habit);
                    case 'delete':
                      _deleteHabit(habit);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(
                    value: 'archive',
                    child: Text(habit.archived ? 'Restore' : 'Archive'),
                  ),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          if (habit.description.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              habit.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFC4C0D2),
                fontSize: 11,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _statPill('$current day streak', _gold),
              _statPill('best $longest', _violet),
              _statPill('${(rate * 100).round()}% consistency', _mint),
              if (habit.frequency == PulseHabitFrequency.timesPerWeek)
                _statPill(
                  '${PulseCalculations.weeklyDoneCount(_data, habit, today: today)}'
                  ' / ${habit.timesPerWeek} this week',
                  _sky,
                ),
              if (habit.target != null)
                _statPill(
                  'target ${_number(habit.target!)}'
                  '${habit.unit.trim().isEmpty ? '' : ' ${habit.unit}'}',
                  _coral,
                ),
              if (linkedGoal != null)
                _statPill('goal · ${linkedGoal.title}', _violet),
            ],
          ),
          if (habit.reminderMinutes.isNotEmpty) ...[
            const SizedBox(height: 7),
            Row(
              children: [
                const Icon(
                  Icons.notifications_none_rounded,
                  size: 13,
                  color: AppTheme.muted,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    habit.reminderMinutes.map(pulseClockLabel).join(' · '),
                    style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _goalsSection() {
    final active = _data.activeGoals.where((goal) => !goal.complete).toList();
    final complete = _data.activeGoals.where((goal) => goal.complete).toList();
    final archived = _data.goals.where((goal) => goal.archived).toList();
    active.sort((a, b) => _goalSort(a, b));
    complete.sort((a, b) => _goalSort(a, b));
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 110),
      children: [
        const Text(
          'Goals',
          style: TextStyle(
            color: AppTheme.ink,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        const Text(
          'Measurable, manual progress. No fake momentum.',
          style: TextStyle(color: AppTheme.muted, fontSize: 11),
        ),
        const SizedBox(height: 16),
        if (active.isEmpty && complete.isEmpty)
          _emptyCard(
            icon: Icons.flag_rounded,
            title: 'No goals yet',
            message:
                'Set a target, add a unit, and update progress in your own time. '
                'Link habits to keep the context close.',
            action: 'Create a goal',
            onAction: _editGoal,
          )
        else ...[
          for (final goal in active)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _goalCard(goal),
            ),
          if (complete.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'COMPLETED',
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(
                    () => _showCompletedGoals = !_showCompletedGoals,
                  ),
                  child: Text(
                    _showCompletedGoals ? 'Hide' : 'Show ${complete.length}',
                  ),
                ),
              ],
            ),
            if (_showCompletedGoals)
              for (final goal in complete)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _goalCard(goal),
                ),
          ],
          if (archived.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text(
              'ARCHIVED',
              style: TextStyle(
                color: AppTheme.muted,
                fontSize: 9,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.1,
              ),
            ),
            const SizedBox(height: 8),
            for (final goal in archived)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _goalCard(goal),
              ),
          ],
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _editGoal(),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add another goal'),
        ),
      ],
    );
  }

  int _goalSort(PulseGoal a, PulseGoal b) {
    final aDate = a.deadline;
    final bDate = b.deadline;
    if (aDate != null && bDate != null) return aDate.compareTo(bDate);
    if (aDate != null) return -1;
    if (bDate != null) return 1;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }

  Widget _goalCard(PulseGoal goal) {
    final linked = _data.habits
        .where((habit) => habit.goalId == goal.id)
        .toList(growable: false);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: goal.complete ? _mint.withValues(alpha: .35) : AppTheme.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  goal.title,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded, size: 19),
                color: AppTheme.surfaceRaised,
                onSelected: (value) {
                  switch (value) {
                    case 'edit':
                      _editGoal(goal);
                    case 'archive':
                      _toggleGoalArchive(goal);
                    case 'delete':
                      _deleteGoal(goal);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(
                    value: 'archive',
                    child: Text(goal.archived ? 'Restore' : 'Archive'),
                  ),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          if (goal.description.trim().isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              goal.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 11,
                height: 1.35,
              ),
            ),
          ],
          if (goal.deadline != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.event_rounded, size: 13, color: _sky),
                const SizedBox(width: 5),
                Text(
                  'Due ${pulseShortDate(goal.deadline!)}',
                  style: const TextStyle(color: _sky, fontSize: 10),
                ),
              ],
            ),
          ],
          const SizedBox(height: 11),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              minHeight: 7,
              value: goal.progress,
              backgroundColor: AppTheme.surfaceRaised,
              color: goal.complete ? _mint : _gold,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  goal.progressLabel,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                ),
              ),
              Text(
                '${goal.progressPercent}%',
                style: TextStyle(
                  color: goal.complete ? _mint : _gold,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          if (goal.milestones.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final milestone in goal.milestones)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: goal.milestoneReached(milestone)
                          ? _mint.withValues(alpha: .12)
                          : AppTheme.surfaceRaised,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          goal.milestoneReached(milestone)
                              ? Icons.check_rounded
                              : Icons.circle_outlined,
                          size: 10,
                          color: goal.milestoneReached(milestone)
                              ? _mint
                              : AppTheme.muted,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '$milestone%',
                          style: TextStyle(
                            color: goal.milestoneReached(milestone)
                                ? _mint
                                : AppTheme.muted,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          if (linked.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Linked habits · ${linked.map((habit) => habit.name).join(', ')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: _violet, fontSize: 10),
            ),
          ],
          const SizedBox(height: 11),
          Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: goal.archived || _busy
                    ? null
                    : () => _updateGoalProgress(goal),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Update progress'),
              ),
              const SizedBox(width: 7),
              if (goal.complete)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(
                    Icons.check_circle_rounded,
                    color: _mint,
                    size: 18,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _goalMiniCard(PulseGoal goal) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  goal.title,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              Text(
                '${goal.progressPercent}%',
                style: const TextStyle(
                  color: _gold,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              minHeight: 5,
              value: goal.progress,
              backgroundColor: AppTheme.surfaceRaised,
              color: _gold,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            goal.progressLabel,
            style: const TextStyle(color: AppTheme.muted, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _calendarCard() {
    final days = PulseCalculations.monthSummary(_data, _month);
    final firstWeekday = DateTime(_month.year, _month.month, 1).weekday;
    final blanks = firstWeekday - 1;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Previous month',
                onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month - 1),
                ),
                icon: const Icon(Icons.chevron_left_rounded, size: 19),
              ),
              Expanded(
                child: Text(
                  pulseMonthLabel(_month),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Next month',
                onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month + 1),
                ),
                icon: const Icon(Icons.chevron_right_rounded, size: 19),
              ),
            ],
          ),
          Row(
            children: [
              for (final label in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontSize: 8,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 1.05,
            children: [
              for (var index = 0; index < blanks; index++)
                const SizedBox.shrink(),
              for (final day in days) _calendarCell(day),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: _mint.withValues(alpha: .65),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 5),
              const Expanded(
                child: Text(
                  'Scheduled days · unscheduled days stay neutral',
                  style: TextStyle(color: AppTheme.muted, fontSize: 9),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _calendarCell(PulseDaySummary day) {
    final today = pulseDateOnly(DateTime.now());
    final isToday = pulseSameDay(day.date, today);
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: () => _openDay(day.date),
      child: Container(
        decoration: BoxDecoration(
          color: day.scheduled == 0
              ? Colors.transparent
              : _violet.withValues(alpha: .10 + day.ratio * .55),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: isToday
                ? _mint
                : day.isComplete
                ? _mint.withValues(alpha: .35)
                : Colors.transparent,
          ),
        ),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${day.date.day}',
              style: TextStyle(
                color: day.isComplete ? _mint : AppTheme.ink,
                fontSize: 9,
                fontWeight: isToday ? FontWeight.w900 : FontWeight.w600,
              ),
            ),
            if (day.done > 0)
              Container(
                width: 3,
                height: 3,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(
                  color: day.isComplete ? _mint : _violet,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _settingsSection() {
    final settings = _data.settings;
    final habitCount = _data.habits.length;
    final goalCount = _data.goals.length;
    final logCount = _data.logs.length;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 110),
      children: [
        const Text(
          'Pulse settings',
          style: TextStyle(
            color: AppTheme.ink,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        const Text(
          'Reminders, quiet hours, widgets and backup.',
          style: TextStyle(color: AppTheme.muted, fontSize: 11),
        ),
        const SizedBox(height: 16),
        _settingsCard(
          icon: Icons.notifications_active_outlined,
          title: 'Reminders',
          subtitle: _notificationsEnabled
              ? 'Notification permission is on.'
              : 'Notification permission is off.',
          children: [
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Habit and goal reminders'),
              subtitle: const Text(
                'Schedules each saved reminder · multiple times per item',
              ),
              value: settings.remindersEnabled,
              activeThumbColor: _violet,
              onChanged: _busy ? null : _toggleReminders,
            ),
            if (!_notificationsEnabled)
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  onPressed: _requestNotificationPermission,
                  icon: const Icon(Icons.notifications_rounded, size: 17),
                  label: const Text('Allow notifications'),
                ),
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Reminders are scheduled for the next 14 days and rescheduled '
                  'when the app opens or a reminder changes.',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 10,
                    height: 1.4,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        _settingsCard(
          icon: Icons.nightlight_round,
          title: 'Quiet hours',
          subtitle: settings.quietHoursEnabled
              ? '${pulseClockLabel(settings.quietStartMinute)} to '
                    '${pulseClockLabel(settings.quietEndMinute)}'
              : 'Off · reminders use their exact times',
          children: [
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Protect quiet hours'),
              subtitle: const Text(
                'A reminder inside this window shifts to the end of it.',
              ),
              value: settings.quietHoursEnabled,
              activeThumbColor: _mint,
              onChanged: _busy ? null : _toggleQuietHours,
            ),
            if (settings.quietHoursEnabled) ...[
              const Divider(color: AppTheme.line, height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.bedtime_outlined, size: 19),
                title: const Text('Quiet from'),
                trailing: Text(
                  pulseClockLabel(settings.quietStartMinute),
                  style: const TextStyle(
                    color: _mint,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onTap: () => _pickQuietTime(start: true),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.wb_sunny_outlined, size: 19),
                title: const Text('Until'),
                trailing: Text(
                  pulseClockLabel(settings.quietEndMinute),
                  style: const TextStyle(
                    color: _mint,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onTap: () => _pickQuietTime(start: false),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        _settingsCard(
          icon: Icons.widgets_outlined,
          title: 'Home-screen widget',
          subtitle: 'Interactive, resizable, and independent of the app',
          children: [
            const Text(
              'Add Orbit Pulse from your launcher’s widget picker. Resize it '
              'freely: the compact view shows two habits, while wider and taller '
              'instances show up to four. Check and skip actions update locally '
              'first, then sync to Firestore when Orbit next opens.',
              style: TextStyle(
                color: AppTheme.muted,
                fontSize: 11,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                const Icon(Icons.sync_rounded, size: 15, color: _violet),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'Widget sync is active for this account.',
                    style: const TextStyle(color: _violet, fontSize: 10),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        _settingsCard(
          icon: Icons.backup_outlined,
          title: 'Backup and restore',
          subtitle: 'Orbit Pulse folder · Google Drive',
          children: [
            Text(
              '$habitCount habits · $goalCount goals · $logCount check-ins '
              'stored on this device and synced to your account.',
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 11,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _restoreFromDrive,
                icon: const Icon(Icons.restore_rounded, size: 17),
                label: const Text('Restore from Drive'),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Back up all from the home menu includes Orbit Pulse with no '
              'duplicate records. Restores merge by id and date.',
              style: TextStyle(color: AppTheme.muted, fontSize: 10),
            ),
          ],
        ),
        const SizedBox(height: 18),
        const Text(
          'Orbit Pulse keeps unscheduled days neutral. A missed scheduled day '
          'breaks a streak; an unscheduled day never does.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppTheme.muted, fontSize: 10, height: 1.4),
        ),
      ],
    );
  }

  Widget _settingsCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 13),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: _violet.withValues(alpha: .11),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: _violet, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: AppTheme.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _habitStateRow(
    PulseHabit habit,
    DateTime date, {
    required Future<void> Function(PulseLogState? state) onChanged,
    bool compact = false,
  }) {
    final state = _data.stateFor(habit.id, date);
    final accent = habit.accent;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 5, 9),
      decoration: BoxDecoration(
        color: compact ? AppTheme.surfaceRaised : AppTheme.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: state == PulseLogState.done
              ? _mint.withValues(alpha: .3)
              : AppTheme.line,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              state == PulseLogState.done
                  ? Icons.check_rounded
                  : state == PulseLogState.partial
                  ? Icons.contrast_rounded
                  : state == PulseLogState.skipped
                  ? Icons.remove_rounded
                  : Icons.circle_outlined,
              color: pulseStateColor(state) == AppTheme.muted
                  ? accent
                  : pulseStateColor(state),
              size: 18,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: InkWell(
              onTap: compact ? null : () => _editHabit(habit),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    habit.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    state == null
                        ? '${habit.detail} · not logged'
                        : '${habit.detail} · ${state.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: pulseStateColor(state),
                      fontSize: 9,
                    ),
                  ),
                ],
              ),
            ),
          ),
          _stateButton(
            icon: Icons.check_rounded,
            color: _mint,
            selected: state == PulseLogState.done,
            tooltip: 'Mark done',
            onTap: () => onChanged(PulseLogState.done),
          ),
          _stateButton(
            icon: Icons.contrast_rounded,
            color: _gold,
            selected: state == PulseLogState.partial,
            tooltip: 'Mark partial',
            onTap: () => onChanged(PulseLogState.partial),
          ),
          _stateButton(
            icon: Icons.remove_rounded,
            color: _coral,
            selected: state == PulseLogState.skipped,
            tooltip: 'Mark skipped',
            onTap: () => onChanged(PulseLogState.skipped),
          ),
        ],
      ),
    );
  }

  Widget _stateButton({
    required IconData icon,
    required Color color,
    required bool selected,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 31, minHeight: 31),
      padding: EdgeInsets.zero,
      onPressed: _busy ? null : onTap,
      icon: Icon(
        icon,
        size: 17,
        color: selected ? color : AppTheme.muted.withValues(alpha: .65),
      ),
      style: IconButton.styleFrom(
        backgroundColor: selected ? color.withValues(alpha: .12) : null,
      ),
    );
  }

  Widget _sectionHeader(
    String title, {
    String? action,
    VoidCallback? onAction,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 9,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
              ),
            ),
          ),
          if (action != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(action, style: const TextStyle(fontSize: 10)),
            ),
        ],
      ),
    );
  }

  Widget _emptyCard({
    required IconData icon,
    required String title,
    required String message,
    String? action,
    VoidCallback? onAction,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: _violet, size: 23),
          const SizedBox(height: 8),
          Text(
            title,
            style: const TextStyle(
              color: AppTheme.ink,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 11,
              height: 1.4,
            ),
          ),
          if (action != null && onAction != null) ...[
            const SizedBox(height: 10),
            OutlinedButton(onPressed: onAction, child: Text(action)),
          ],
        ],
      ),
    );
  }

  Widget _statPill(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 8, fontWeight: FontWeight.w700),
    ),
  );
}

String _number(double value) {
  if (value == value.roundToDouble()) return value.round().toString();
  return value.toStringAsFixed(1);
}
