import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_user_provider.dart';
import '../data/firestore_period_repository.dart';
import '../models/period_tracker.dart';
import '../services/drive_backup_service.dart';
import '../services/google_drive_service.dart';
import '../services/period_notification_service.dart';
import '../services/period_prediction_service.dart';
import '../theme/app_theme.dart';

const Color _rose = Color(0xFFE98BB1);
const Color _roseSoft = Color(0xFF703D58);
const Color _mint = Color(0xFF8EE6D1);
const Color _gold = Color(0xFFFFD978);
const Color _violet = Color(0xFFAA96FF);
const Color _coral = Color(0xFFFFA991);
const Color _sky = Color(0xFF91B7FF);

class PeriodTrackerScreen extends StatefulWidget {
  const PeriodTrackerScreen({super.key});

  @override
  State<PeriodTrackerScreen> createState() => _PeriodTrackerScreenState();
}

class _PeriodTrackerScreenState extends State<PeriodTrackerScreen>
    with WidgetsBindingObserver {
  late final FirestorePeriodRepository _repository;
  late final TextEditingController _notesController;
  late final TextEditingController _medicationController;
  late final TextEditingController _customSymptomController;

  PeriodData _data = PeriodData.empty();
  late PeriodPrediction _prediction;
  bool _loading = true;
  bool _saving = false;
  bool _restoring = false;
  String? _error;
  String? _settingsMessage;
  int _section = 0;
  late DateTime _selectedDay;
  late DateTime _month;
  final Map<String, int> _draftSymptoms = {};
  String _draftMood = '';
  PeriodFlow _draftFlow = PeriodFlow.none;
  bool _logDirty = false;
  bool _notificationsEnabled = false;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthUserProvider>().user;
    _repository = FirestorePeriodRepository(
      userId: user.uid,
      email: user.email ?? '',
    );
    _notesController = TextEditingController();
    _medicationController = TextEditingController();
    _customSymptomController = TextEditingController();
    _selectedDay = periodDateOnly(DateTime.now());
    _month = DateTime(_selectedDay.year, _selectedDay.month);
    _prediction = PeriodPredictionService.compute(
      cycles: const [],
      settings: PeriodSettings.defaults(),
    );
    WidgetsBinding.instance.addObserver(this);
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notesController.dispose();
    _medicationController.dispose();
    _customSymptomController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_repository.retryPending());
  }

  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      try {
        await PeriodNotificationService.instance.initialize(_repository.userId);
        _notificationsEnabled =
            PeriodNotificationService.instance.isPermissionGranted;
      } catch (_) {
        _notificationsEnabled = false;
      }
      final data = await _repository.load();
      if (!mounted) return;
      _data = data;
      _prediction = PeriodPredictionService.compute(
        cycles: data.cycles,
        settings: data.settings,
      );
      _loadEditorFor(_selectedDay);
      setState(() => _loading = false);
      unawaited(_repository.retryPending());
      unawaited(_rescheduleReminders());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Period Tracker could not be opened. $error';
        _loading = false;
      });
    }
  }

  Future<void> _reload() async {
    final data = await _repository.load();
    if (!mounted) return;
    setState(() {
      _data = data;
      _prediction = PeriodPredictionService.compute(
        cycles: data.cycles,
        settings: data.settings,
      );
    });
    _loadEditorFor(_selectedDay);
    unawaited(_rescheduleReminders());
  }

  void _recalculate() {
    _prediction = PeriodPredictionService.compute(
      cycles: _data.cycles,
      settings: _data.settings,
    );
  }

  Future<void> _rescheduleReminders() async {
    final settings = _data.settings;
    final anyReminder =
        settings.expectedPeriodReminder ||
        settings.cycleStartReminder ||
        settings.dailyLogReminder ||
        settings.customReminders.any((item) => item.enabled);
    if (!anyReminder) {
      try {
        await PeriodNotificationService.instance.cancelScheduled();
      } catch (_) {
        // Removing stale reminders is best effort.
      }
      return;
    }
    try {
      await PeriodNotificationService.instance.reschedule(
        settings: settings,
        prediction: _prediction,
      );
    } catch (_) {
      // Reminders are optional and must never block the main feature.
    }
  }

  Future<bool> _ensureNotificationPermission() async {
    final service = PeriodNotificationService.instance;
    if (service.isPermissionGranted) return true;
    final granted = await service.requestPermission();
    if (!mounted) return granted;
    setState(() => _notificationsEnabled = granted);
    if (!granted) {
      _showMessage(
        'Notifications are disabled for Orbit. Enable them in Android settings '
        'to use reminders.',
      );
    }
    return granted;
  }

  void _loadEditorFor(DateTime day) {
    final log = _data.logs[periodDateKey(day)];
    _draftSymptoms
      ..clear()
      ..addAll(log?.symptoms ?? const {});
    _draftFlow = log?.flow ?? PeriodFlow.none;
    _draftMood = log?.mood ?? '';
    _notesController.text = log?.notes ?? '';
    _medicationController.text = log?.medication ?? '';
    _logDirty = false;
  }

  Future<void> _selectDay(DateTime day) async {
    if (_logDirty) await _saveLog(quiet: true);
    if (!mounted) return;
    setState(() {
      _selectedDay = periodDateOnly(day);
      _month = DateTime(_selectedDay.year, _selectedDay.month);
    });
    _loadEditorFor(_selectedDay);
  }

  Future<void> _goToSection(int index) async {
    if (index == _section) return;
    if (_section == 2 && _logDirty) await _saveLog(quiet: true);
    if (!mounted) return;
    if (index == 2) _loadEditorFor(_selectedDay);
    setState(() => _section = index);
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _saveLog({bool quiet = false}) async {
    final dateKey = periodDateKey(_selectedDay);
    final log = PeriodDayLog(
      date: _selectedDay,
      flow: _draftFlow,
      symptoms: Map<String, int>.from(_draftSymptoms),
      mood: _draftMood,
      medication: _medicationController.text.trim(),
      notes: _notesController.text.trim(),
      updatedAt: DateTime.now(),
    );
    setState(() => _saving = true);
    try {
      if (log.isEmpty) {
        if (_data.logs.containsKey(dateKey)) {
          await _repository.deleteLog(dateKey);
          if (!mounted) return;
          setState(() {
            _data = _data.copyWith(logs: {..._data.logs}..remove(dateKey));
          });
        }
      } else {
        await _repository.saveLog(log);
        if (!mounted) return;
        setState(() {
          _data = _data.copyWith(logs: {..._data.logs, dateKey: log});
        });
      }
      _logDirty = false;
      if (!quiet) _showMessage('Daily log saved on this device.');
    } catch (error) {
      _showMessage('The daily log could not be saved. $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clearLog() async {
    final dateKey = periodDateKey(_selectedDay);
    if (!_data.logs.containsKey(dateKey)) {
      _draftSymptoms.clear();
      _draftFlow = PeriodFlow.none;
      _draftMood = '';
      _notesController.clear();
      _medicationController.clear();
      setState(() => _logDirty = false);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('Clear this day?'),
        content: const Text(
          'The symptoms, mood and notes for this date will be removed from '
          'this device and your private synced copy.',
          style: TextStyle(color: AppTheme.muted, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('KEEP'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('CLEAR'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _repository.deleteLog(dateKey);
    if (!mounted) return;
    setState(() {
      _data = _data.copyWith(logs: {..._data.logs}..remove(dateKey));
    });
    _loadEditorFor(_selectedDay);
    setState(() {});
    _showMessage('Daily log cleared.');
  }

  Future<void> _recordStart(DateTime day) async {
    final today = periodDateOnly(DateTime.now());
    for (final cycle in _data.cycles) {
      if (cycle.contains(day, today)) {
        _showMessage('This day is already inside a recorded period.');
        return;
      }
    }
    final start = periodDateOnly(day);
    final cycle = PeriodCycle(
      id: periodDateKey(start),
      startDate: start,
      // For a past date, start with a one-day record so an unfinished entry
      // cannot silently mark every day up to today. Today's record stays open.
      endDate: periodSameDay(start, today) ? null : start,
      updatedAt: DateTime.now(),
    );
    await _saveCycle(cycle);
    if (!mounted) return;
    _showMessage(
      periodSameDay(start, today)
          ? 'Period started today. Tap End period when it finishes.'
          : 'Period start recorded. Add the end date when you are ready.',
    );
  }

  Future<void> _recordEnd(DateTime day) async {
    final today = periodDateOnly(DateTime.now());
    PeriodCycle? target;
    for (final cycle in _data.cycles) {
      if (cycle.startDate.isAfter(day)) continue;
      if (target == null || cycle.startDate.isAfter(target.startDate)) {
        target = cycle;
      }
    }
    if (target == null) {
      _showMessage('Record the period start first, then choose its last day.');
      return;
    }
    final end = periodDateOnly(day);
    if (end.isBefore(target.startDate)) {
      _showMessage('The end date cannot be before the start date.');
      return;
    }
    final updated = target.copyWith(endDate: end, updatedAt: DateTime.now());
    for (final cycle in _data.cycles) {
      if (cycle.id == target.id) continue;
      if (cycle.overlaps(updated, today)) {
        _showMessage(
          'That end date would overlap another recorded period. Edit the '
          'neighbouring record first.',
        );
        return;
      }
    }
    await _saveCycle(updated);
    if (!mounted) return;
    _showMessage('Period end recorded.');
  }

  Future<void> _saveCycle(PeriodCycle cycle, {String? replacingId}) async {
    final today = periodDateOnly(DateTime.now());
    if (cycle.startDate.isAfter(today)) {
      _showMessage(
        'Future period starts are estimates. Record the start on or after '
        'that day.',
      );
      return;
    }
    if (cycle.endDate != null &&
        periodDateOnly(cycle.endDate!).isBefore(cycle.startDate)) {
      _showMessage('The end date cannot be before the start date.');
      return;
    }
    for (final other in _data.cycles) {
      if (other.id == cycle.id || other.id == replacingId) continue;
      if (other.overlaps(cycle, today)) {
        _showMessage(
          'This period would overlap ${periodShortDate(other.startDate)}'
          '${other.endDate == null ? ' (ongoing)' : ''}. Edit that record first.',
        );
        return;
      }
    }
    setState(() => _saving = true);
    try {
      await _repository.saveCycle(cycle);
      if (replacingId != null && replacingId != cycle.id) {
        await _repository.deleteCycle(replacingId);
      }
      if (!mounted) return;
      final cycles = [
        ..._data.cycles.where(
          (item) => item.id != cycle.id && item.id != replacingId,
        ),
        cycle,
      ]..sort((a, b) => a.startDate.compareTo(b.startDate));
      setState(() {
        _data = _data.copyWith(cycles: cycles);
        _recalculate();
      });
      unawaited(_rescheduleReminders());
    } catch (error) {
      _showMessage('The period record could not be saved. $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteCycle(PeriodCycle cycle) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('Delete this period record?'),
        content: Text(
          '${periodShortDate(cycle.startDate)}'
          '${cycle.endDate == null ? ' · ongoing' : ' to ${periodShortDate(cycle.endDate!)}'}'
          ' will be removed. Daily symptom logs are kept.',
          style: const TextStyle(color: AppTheme.muted, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('KEEP'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _repository.deleteCycle(cycle.id);
    if (!mounted) return;
    setState(() {
      _data = _data.copyWith(
        cycles: _data.cycles
            .where((item) => item.id != cycle.id)
            .toList(growable: false),
      );
      _recalculate();
    });
    unawaited(_rescheduleReminders());
    _showMessage('Period record deleted.');
  }

  Future<void> _editCycle(PeriodCycle cycle) async {
    final result = await _showCycleEditor(cycle);
    if (result == null) return;
    await _saveCycle(result, replacingId: cycle.id);
  }

  Future<PeriodCycle?> _showCycleEditor(PeriodCycle cycle) async {
    var start = cycle.startDate;
    DateTime? end = cycle.endDate;
    var note = cycle.note;
    final today = periodDateOnly(DateTime.now());
    return showDialog<PeriodCycle>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: const Text('Edit period record'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _DialogDateRow(
                  label: 'Start date',
                  value: periodShortDate(start),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: start.isAfter(today) ? today : start,
                      firstDate: DateTime(2000),
                      lastDate: today,
                    );
                    if (picked != null) setDialogState(() => start = picked);
                  },
                ),
                const SizedBox(height: 10),
                _DialogDateRow(
                  label: 'End date',
                  value: end == null ? 'Ongoing' : periodShortDate(end!),
                  onTap: () async {
                    final initialEnd = (end ?? start).isAfter(today)
                        ? today
                        : (end ?? start);
                    final firstEnd = start.isAfter(today) ? today : start;
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: initialEnd,
                      firstDate: firstEnd,
                      lastDate: today,
                    );
                    if (picked != null) setDialogState(() => end = picked);
                  },
                ),
                if (end != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setDialogState(() => end = null),
                      child: const Text('MARK AS ONGOING'),
                    ),
                  ),
                const SizedBox(height: 8),
                TextFormField(
                  initialValue: note,
                  maxLength: 160,
                  decoration: const InputDecoration(
                    labelText: 'Private note (optional)',
                  ),
                  onChanged: (value) => note = value,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              onPressed: (end != null && end!.isBefore(start))
                  ? null
                  : () {
                      Navigator.of(context).pop(
                        PeriodCycle(
                          id: periodDateKey(start),
                          startDate: periodDateOnly(start),
                          endDate: end == null ? null : periodDateOnly(end!),
                          note: note.trim(),
                          updatedAt: DateTime.now(),
                        ),
                      );
                    },
              child: const Text('SAVE'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openDayDetails(DateTime day) async {
    await _selectDay(day);
    if (!mounted) return;
    final state = _stateFor(day);
    final log = _data.logs[periodDateKey(day)];
    final today = periodDateOnly(DateTime.now());
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${periodShortDate(day)} · ${day.year}',
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _dayPhaseLabel(state, day),
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 11,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    if (state.recorded) _Tag('Recorded period', _rose),
                    if (state.predictedPeriod) _Tag('Estimated period', _rose),
                    if (state.fertile) _Tag('Estimated fertile window', _mint),
                    if (state.ovulation) _Tag('Estimated ovulation', _gold),
                    if (state.hasLog) _Tag('Daily log saved', _violet),
                  ],
                ),
                if (log != null) ...[
                  const SizedBox(height: 14),
                  _DayLogSummary(log: log),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          _goToSection(2);
                        },
                        icon: const Icon(Icons.edit_note_rounded, size: 18),
                        label: Text(log == null ? 'LOG THIS DAY' : 'EDIT LOG'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (state.recorded)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _recordEnd(day);
                      },
                      icon: const Icon(Icons.flag_rounded, size: 18),
                      label: const Text('END PERIOD HERE'),
                    ),
                  )
                else if (day.isAfter(today))
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'Future dates are estimates and cannot be recorded.',
                      style: TextStyle(color: AppTheme.muted, fontSize: 10.5),
                    ),
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _recordStart(day);
                      },
                      icon: const Icon(Icons.water_drop_rounded, size: 18),
                      label: const Text('START PERIOD HERE'),
                    ),
                  ),
                if (state.recorded) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        final cycle = state.cycle;
                        if (cycle != null) _editCycle(cycle);
                      },
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: const Text('EDIT THIS PERIOD RANGE'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _dayPhaseLabel(_DayState state, DateTime day) {
    if (state.recorded) {
      final cycle = state.cycle;
      if (cycle != null) {
        final index = periodDayDifference(cycle.startDate, day) + 1;
        final total = cycle.endDate == null
            ? null
            : periodDayDifference(cycle.startDate, cycle.endDate!) + 1;
        return 'Recorded period day $index${total == null ? ' · ongoing' : ' of $total'}.';
      }
    }
    if (state.predictedPeriod) {
      return 'Estimated period day. Predictions are not exact dates.';
    }
    if (state.ovulation) {
      return 'Estimated ovulation day. This is not contraception or medical advice.';
    }
    if (state.fertile) {
      return 'Estimated fertile window. Estimates only, not contraception.';
    }
    final dayNumber = _prediction.currentCycleDay;
    if (dayNumber != null && state.cycleDay != null) {
      return 'Estimated cycle day ${state.cycleDay}.';
    }
    return 'No cycle record for this day. Add a log or record a period range.';
  }

  _DayState _stateFor(DateTime day) {
    final today = periodDateOnly(DateTime.now());
    final target = periodDateOnly(day);
    PeriodCycle? recorded;
    for (final cycle in _data.cycles) {
      if (cycle.contains(target, today)) {
        recorded = cycle;
        break;
      }
    }
    var predictedPeriod = false;
    var fertile = false;
    var ovulation = false;
    for (final prediction in _prediction.predictions) {
      if (prediction.isPeriodDay(target)) predictedPeriod = true;
      if (prediction.isFertileDay(target)) fertile = true;
      if (prediction.isOvulationDay(target)) ovulation = true;
    }
    int? cycleDay;
    final start = _prediction.currentCycleStart;
    if (start != null && !target.isBefore(start)) {
      cycleDay = periodDayDifference(start, target) + 1;
    }
    return _DayState(
      recorded: recorded != null,
      predictedPeriod: predictedPeriod,
      fertile: fertile && recorded == null,
      ovulation: ovulation && recorded == null,
      cycleDay: cycleDay,
      cycle: recorded,
      hasLog: _data.logs.containsKey(periodDateKey(day)),
    );
  }

  Future<void> _updateSettings(
    PeriodSettings next, {
    bool askPermission = false,
  }) async {
    if (askPermission) {
      final granted = await _ensureNotificationPermission();
      if (!granted) return;
    }
    setState(() => _saving = true);
    try {
      await _repository.saveSettings(next);
      if (!mounted) return;
      setState(() {
        _data = _data.copyWith(settings: next);
        _recalculate();
      });
      unawaited(_rescheduleReminders());
    } catch (error) {
      _showMessage('Settings could not be saved. $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<TimeOfDay?> _pickTime(int hour, int minute) async {
    return showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hour, minute: minute),
    );
  }

  Future<void> _addCustomReminder() async {
    if (_data.settings.customReminders.length >= 20) {
      _showMessage('You can keep up to 20 custom reminders.');
      return;
    }
    final reminder = await _showReminderEditor();
    if (reminder == null) return;
    await _updateSettings(
      _data.settings.copyWith(
        customReminders: [..._data.settings.customReminders, reminder],
      ),
      askPermission: true,
    );
  }

  Future<void> _editCustomReminder(PeriodReminder reminder) async {
    final updated = await _showReminderEditor(existing: reminder);
    if (updated == null) return;
    final list = _data.settings.customReminders
        .map((item) => item.id == reminder.id ? updated : item)
        .toList(growable: false);
    await _updateSettings(
      _data.settings.copyWith(customReminders: list),
      askPermission: updated.enabled,
    );
  }

  Future<void> _deleteCustomReminder(PeriodReminder reminder) async {
    final list = _data.settings.customReminders
        .where((item) => item.id != reminder.id)
        .toList(growable: false);
    await _updateSettings(_data.settings.copyWith(customReminders: list));
  }

  Future<PeriodReminder?> _showReminderEditor({
    PeriodReminder? existing,
  }) async {
    final labelController = TextEditingController(text: existing?.label ?? '');
    var hour = existing?.hour ?? 9;
    var minute = existing?.minute ?? 0;
    final result = await showDialog<PeriodReminder>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: Text(
            existing == null ? 'Add a custom reminder' : 'Edit reminder',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: labelController,
                maxLength: 40,
                decoration: const InputDecoration(
                  labelText: 'Reminder label',
                  hintText: 'For example: refill supplies',
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule_rounded, color: _violet),
                title: const Text('Reminder time'),
                subtitle: Text(
                  '${hour.toString().padLeft(2, '0')}:'
                  '${minute.toString().padLeft(2, '0')} · daily',
                  style: const TextStyle(color: AppTheme.muted),
                ),
                onTap: () async {
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(hour: hour, minute: minute),
                  );
                  if (picked != null) {
                    setDialogState(() {
                      hour = picked.hour;
                      minute = picked.minute;
                    });
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              onPressed: () {
                final label = labelController.text.trim();
                if (label.isEmpty) return;
                Navigator.of(context).pop(
                  PeriodReminder(
                    id:
                        existing?.id ??
                        DateTime.now().microsecondsSinceEpoch.toString(),
                    label: label,
                    hour: hour,
                    minute: minute,
                    enabled: existing?.enabled ?? true,
                  ),
                );
              },
              child: const Text('SAVE'),
            ),
          ],
        ),
      ),
    );
    labelController.dispose();
    return result;
  }

  Future<void> _restoreFromDrive() async {
    if (_restoring) return;
    final user = context.read<AuthUserProvider>().user;
    setState(() {
      _restoring = true;
      _settingsMessage = null;
    });
    try {
      final summary = await DriveBackupService().restorePeriodTracker(
        user: user,
      );
      if (!mounted) return;
      await _reload();
      if (!mounted) return;
      setState(() => _settingsMessage = summary.message);
    } on GoogleDriveAuthException catch (error) {
      if (mounted) setState(() => _settingsMessage = error.message);
    } on GoogleDriveException catch (error) {
      if (mounted) setState(() => _settingsMessage = error.message);
    } catch (error) {
      if (mounted) {
        setState(() => _settingsMessage = 'Restore could not finish. $error');
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  void _addCustomSymptom() {
    final label = _customSymptomController.text.trim();
    if (label.isEmpty) return;
    if (_draftSymptoms.length >= 40) {
      _showMessage('You can track up to 40 symptoms on a day.');
      return;
    }
    final key = label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    if (key.isEmpty) return;
    setState(() {
      _draftSymptoms[key] = 1;
      _logDirty = true;
      _customSymptomController.clear();
    });
  }

  // ---------------------------------------------------------------------------
  // Sections
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Period Tracker',
          style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -.4),
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 14),
            child: Center(
              child: Tooltip(
                message:
                    'Private health data stays on this device and your '
                    'own synced account.',
                child: Icon(
                  Icons.lock_outline_rounded,
                  size: 18,
                  color: AppTheme.muted,
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _section,
        height: 68,
        backgroundColor: const Color(0xFF151721),
        indicatorColor: _rose.withValues(alpha: .18),
        onDestinationSelected: (index) => unawaited(_goToSection(index)),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today_rounded, color: _rose),
            label: 'Overview',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month_rounded, color: _rose),
            label: 'Calendar',
          ),
          NavigationDestination(
            icon: Icon(Icons.favorite_border_rounded),
            selectedIcon: Icon(Icons.favorite_rounded, color: _rose),
            label: 'Symptoms',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights_rounded, color: _rose),
            label: 'Insights',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune_rounded, color: _rose),
            label: 'Settings',
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: _rose))
            : _error != null
            ? _ErrorState(message: _error!, onRetry: _bootstrap)
            : IndexedStack(
                index: _section,
                children: [
                  _overviewSection(),
                  _calendarSection(),
                  _symptomsSection(),
                  _insightsSection(),
                  _settingsSection(),
                ],
              ),
      ),
    );
  }

  Widget _overviewSection() {
    final prediction = _prediction;
    final today = periodDateOnly(DateTime.now());
    final todayState = _stateFor(today);
    final todayLog = _data.logs[periodDateKey(today)];
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
      children: [
        _HeroCard(
          prediction: prediction,
          today: today,
          todayState: todayState,
          onLogToday: () {
            setState(() => _selectedDay = today);
            _loadEditorFor(today);
            _goToSection(2);
          },
          onStartPeriod: () => _recordStart(today),
          onEndPeriod: () => _recordEnd(today),
        ),
        const SizedBox(height: 14),
        if (_data.cycles.isEmpty)
          _EmptyCard(
            icon: Icons.water_drop_outlined,
            title: 'Start with one period',
            message:
                'Record the first day of your period to begin cycle estimates. '
                'Orbit uses your own history and the default settings below.',
            action: 'RECORD PERIOD START',
            onAction: () => _recordStart(today),
          )
        else
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  label: 'Average cycle',
                  value: '${prediction.averageCycleLength}',
                  unit: 'days',
                  color: _violet,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatTile(
                  label: 'Average period',
                  value: '${prediction.averagePeriodDuration}',
                  unit: 'days',
                  color: _rose,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatTile(
                  label: 'Regularity',
                  value: prediction.regularityLabel,
                  unit: 'from your history',
                  color: _mint,
                  compactValue: true,
                ),
              ),
            ],
          ),
        const SizedBox(height: 14),
        _InfoCard(
          title: 'Coming up',
          rows: [
            _InfoRowData(
              icon: Icons.water_drop_rounded,
              color: _rose,
              label: 'Next period estimate',
              value: prediction.nextPeriodLabel,
            ),
            _InfoRowData(
              icon: Icons.egg_alt_rounded,
              color: _gold,
              label: 'Estimated ovulation',
              value: prediction.currentOvulation == null
                  ? 'Not enough data yet'
                  : periodShortDate(prediction.currentOvulation!),
            ),
            _InfoRowData(
              icon: Icons.spa_rounded,
              color: _mint,
              label: 'Estimated fertile window',
              value: prediction.currentFertileStart == null
                  ? 'Not enough data yet'
                  : '${periodShortDate(prediction.currentFertileStart!)} – '
                        '${periodShortDate(prediction.currentFertileEnd!)}',
            ),
          ],
        ),
        const SizedBox(height: 14),
        _InfoCard(
          title: 'Today',
          rows: [
            _InfoRowData(
              icon: Icons.today_rounded,
              color: _sky,
              label: 'Cycle day',
              value: prediction.currentCycleDay == null
                  ? 'No cycle recorded'
                  : 'Day ${prediction.currentCycleDay}',
            ),
            _InfoRowData(
              icon: Icons.favorite_rounded,
              color: _violet,
              label: 'Daily log',
              value: todayLog == null || todayLog.isEmpty
                  ? 'Not logged yet'
                  : 'Saved · ${todayLog.flow.label.toLowerCase()} flow',
            ),
          ],
        ),
        const SizedBox(height: 14),
        _PrivacyNote(
          text:
              'Predictions are estimates built from the dates you record. '
              'They are not contraception, pregnancy prevention, medical advice '
              'or a diagnosis. Health data is kept private to your account and '
              'is never placed in Firebase Storage or application logs.',
        ),
      ],
    );
  }

  Widget _calendarSection() {
    final today = periodDateOnly(DateTime.now());
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => setState(
                () => _month = DateTime(_month.year, _month.month - 1),
              ),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Center(
                child: Text(
                  periodMonthLabel(_month),
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: () => setState(
                () => _month = DateTime(_month.year, _month.month + 1),
              ),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => setState(() {
              _month = DateTime(today.year, today.month);
              _selectedDay = today;
              _loadEditorFor(today);
            }),
            child: const Text('THIS MONTH'),
          ),
        ),
        _CalendarCard(
          month: _month,
          selected: _selectedDay,
          today: today,
          stateFor: _stateFor,
          predictedStarts: _prediction.predictions
              .map((item) => item.periodStart)
              .toSet(),
          onSelect: (day) => unawaited(_openDayDetails(day)),
        ),
        const SizedBox(height: 14),
        const _Legend(),
        const SizedBox(height: 12),
        _InfoCard(
          title: 'How to read this month',
          rows: const [
            _InfoRowData(
              icon: Icons.water_drop_rounded,
              color: _rose,
              label: 'Recorded period',
              value: 'Dates you saved yourself.',
            ),
            _InfoRowData(
              icon: Icons.event_repeat_rounded,
              color: _rose,
              label: 'Estimated period',
              value: 'Google-free on-device estimate, never an exact date.',
            ),
            _InfoRowData(
              icon: Icons.spa_rounded,
              color: _mint,
              label: 'Estimated fertile window',
              value: 'An estimate only. Not contraception or medical advice.',
            ),
          ],
        ),
      ],
    );
  }

  Widget _symptomsSection() {
    final dateKey = periodDateKey(_selectedDay);
    final customKeys = _draftSymptoms.keys
        .where((key) => !periodKnownSymptoms.containsKey(key))
        .toList(growable: false);
    final today = periodDateOnly(DateTime.now());
    final dayState = _stateFor(_selectedDay);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
      children: [
        _DateNavigator(
          date: _selectedDay,
          onPrevious: () => unawaited(
            _changeEditorDay(_selectedDay.subtract(const Duration(days: 1))),
          ),
          onNext: () => unawaited(
            _changeEditorDay(_selectedDay.add(const Duration(days: 1))),
          ),
          onPick: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _selectedDay,
              firstDate: DateTime(2000),
              lastDate: today.add(const Duration(days: 365)),
            );
            if (picked != null) {
              await _changeEditorDay(picked);
            }
          },
        ),
        const SizedBox(height: 12),
        _InfoCard(
          title: 'Day summary',
          rows: [
            _InfoRowData(
              icon: Icons.circle_rounded,
              color: dayState.recorded
                  ? _rose
                  : dayState.predictedPeriod
                  ? _roseSoft
                  : _sky,
              label: 'Cycle',
              value: _dayPhaseLabel(dayState, _selectedDay),
            ),
            _InfoRowData(
              icon: Icons.edit_note_rounded,
              color: _violet,
              label: 'Entry',
              value: _data.logs.containsKey(dateKey)
                  ? 'Saved on this device and your private copy'
                  : 'Not saved yet',
            ),
          ],
        ),
        const SizedBox(height: 14),
        _SectionLabel('FLOW'),
        _FlowSelector(
          value: _draftFlow,
          onChanged: (value) => setState(() {
            _draftFlow = value;
            _logDirty = true;
          }),
        ),
        const SizedBox(height: 16),
        _SectionLabel('MOOD'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: periodKnownMoods.entries
              .map((entry) {
                final selected = _draftMood == entry.key;
                return ChoiceChip(
                  label: Text(entry.value),
                  selected: selected,
                  selectedColor: _violet.withValues(alpha: .30),
                  backgroundColor: AppTheme.surface,
                  side: BorderSide(color: selected ? _violet : AppTheme.line),
                  labelStyle: TextStyle(
                    color: selected ? AppTheme.ink : AppTheme.muted,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    fontSize: 12,
                  ),
                  onSelected: (value) => setState(() {
                    _draftMood = value ? entry.key : '';
                    _logDirty = true;
                  }),
                );
              })
              .toList(growable: false),
        ),
        const SizedBox(height: 16),
        _SectionLabel('SYMPTOMS'),
        const Text(
          'Tap a level: 1 mild, 2 moderate, 3 severe. Tap the active level to clear.',
          style: TextStyle(color: AppTheme.muted, fontSize: 10.5, height: 1.4),
        ),
        const SizedBox(height: 8),
        _SymptomCard(
          symptomKey: periodKnownSymptoms.keys.toList(growable: false),
          labels: periodKnownSymptoms,
          values: _draftSymptoms,
          onChanged: (key, value) => setState(() {
            if (value <= 0) {
              _draftSymptoms.remove(key);
            } else {
              _draftSymptoms[key] = value;
            }
            _logDirty = true;
          }),
        ),
        if (customKeys.isNotEmpty) ...[
          const SizedBox(height: 10),
          _SymptomCard(
            symptomKey: customKeys,
            labels: const {},
            values: _draftSymptoms,
            onChanged: (key, value) => setState(() {
              if (value <= 0) {
                _draftSymptoms.remove(key);
              } else {
                _draftSymptoms[key] = value;
              }
              _logDirty = true;
            }),
            onRemove: (key) => setState(() {
              _draftSymptoms.remove(key);
              _logDirty = true;
            }),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _customSymptomController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Add another symptom',
                  isDense: true,
                ),
                onChanged: (_) => setState(() => _logDirty = true),
                onSubmitted: (_) => _addCustomSymptom(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              onPressed: _addCustomSymptom,
              icon: const Icon(Icons.add_rounded),
              tooltip: 'Add custom symptom',
            ),
          ],
        ),
        const SizedBox(height: 16),
        _SectionLabel('MEDICATION OR PAIN RELIEF'),
        TextField(
          controller: _medicationController,
          maxLines: 2,
          maxLength: 240,
          decoration: const InputDecoration(
            hintText: 'Optional notes about medication or pain relief',
          ),
          onChanged: (_) => setState(() => _logDirty = true),
        ),
        const SizedBox(height: 4),
        _SectionLabel('OBSERVATIONS'),
        TextField(
          controller: _notesController,
          maxLines: 4,
          maxLength: 1000,
          decoration: const InputDecoration(
            hintText: 'Anything else you want to remember about this day',
          ),
          onChanged: (_) => setState(() => _logDirty = true),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _saving ? null : () => _saveLog(),
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_rounded, size: 18),
                label: const Text('SAVE DAILY LOG'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: _saving ? null : _clearLog,
              child: const Text('CLEAR'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (dayState.recorded)
          OutlinedButton.icon(
            onPressed: () => _recordEnd(_selectedDay),
            icon: const Icon(Icons.flag_rounded, size: 18),
            label: const Text('END PERIOD ON THIS DAY'),
          )
        else if (!_selectedDay.isAfter(today))
          OutlinedButton.icon(
            onPressed: () => _recordStart(_selectedDay),
            icon: const Icon(Icons.water_drop_rounded, size: 18),
            label: const Text('START PERIOD ON THIS DAY'),
          ),
        const SizedBox(height: 10),
        const Text(
          'Health entries are never written to application logs, Firebase '
          'Storage or external analytics. They stay in your private account '
          'and local storage.',
          style: TextStyle(color: AppTheme.muted, fontSize: 10, height: 1.5),
        ),
      ],
    );
  }

  Future<void> _changeEditorDay(DateTime day) async {
    if (_logDirty) await _saveLog(quiet: true);
    if (!mounted) return;
    setState(() {
      _selectedDay = periodDateOnly(day);
    });
    _loadEditorFor(_selectedDay);
    setState(() {});
  }

  Widget _insightsSection() {
    final logs = _data.logs.values.toList(growable: false);
    final symptoms = PeriodPredictionService.topSymptoms(logs);
    final moods = PeriodPredictionService.topMoods(logs);
    final cycles = _prediction.history;
    final completed = cycles
        .where((item) => item.cycleLength != null)
        .toList(growable: false);
    final maxCycle = completed.isEmpty
        ? 1
        : completed
              .map((item) => item.cycleLength ?? 1)
              .reduce((a, b) => a > b ? a : b);
    final recent = completed.length > 8
        ? completed.sublist(completed.length - 8)
        : completed;
    final maxSymptom = symptoms.isEmpty ? 1 : symptoms.first.value;
    final maxMood = moods.isEmpty ? 1 : moods.first.value;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
      children: [
        const _IntroHeader(
          title: 'Patterns in your own data',
          subtitle:
              'Simple summaries of what you recorded. These are not medical '
              'findings or diagnoses.',
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _StatTile(
                label: 'Average cycle',
                value: '${_prediction.averageCycleLength}',
                unit: 'days',
                color: _violet,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatTile(
                label: 'Average period',
                value: '${_prediction.averagePeriodDuration}',
                unit: 'days',
                color: _rose,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _StatTile(
                label: 'Shortest cycle',
                value: _prediction.shortestCycle?.toString() ?? '—',
                unit: 'days',
                color: _mint,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatTile(
                label: 'Longest cycle',
                value: _prediction.longestCycle?.toString() ?? '—',
                unit: 'days',
                color: _gold,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatTile(
                label: 'Regularity',
                value: _prediction.regularityLabel,
                unit: 'descriptive only',
                color: _sky,
                compactValue: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _SectionLabel('CYCLE HISTORY'),
        if (recent.isEmpty)
          const _EmptyCard(
            icon: Icons.insights_outlined,
            title: 'No cycle history yet',
            message:
                'Record at least two period start dates to see cycle lengths '
                'over time.',
          )
        else
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 130,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: recent
                        .map((entry) {
                          final length = entry.cycleLength ?? 0;
                          final height =
                              28 + (length / maxCycle).clamp(0.0, 1.0) * 68;
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(
                                    '$length',
                                    style: const TextStyle(
                                      color: AppTheme.ink,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Container(
                                    height: height,
                                    decoration: BoxDecoration(
                                      color: _violet.withValues(alpha: .55),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    periodShortDate(entry.cycle.startDate),
                                    maxLines: 1,
                                    overflow: TextOverflow.clip,
                                    style: const TextStyle(
                                      color: AppTheme.muted,
                                      fontSize: 8,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        })
                        .toList(growable: false),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Bars show the number of days between recorded period starts. '
                  'A missing bar means the next start is not recorded yet.',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 10,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        _SectionLabel('RECORDED PERIODS'),
        if (_data.cycles.isEmpty)
          const _EmptyCard(
            icon: Icons.event_note_outlined,
            title: 'No periods recorded',
            message: 'Record your first period start to build this list.',
          )
        else
          ..._data.cycles.reversed.map(
            (cycle) => _CycleTile(
              cycle: cycle,
              onEdit: () => _editCycle(cycle),
              onDelete: () => _deleteCycle(cycle),
            ),
          ),
        const SizedBox(height: 18),
        _SectionLabel('SYMPTOM FREQUENCY'),
        if (symptoms.isEmpty)
          const _EmptyCard(
            icon: Icons.favorite_border_rounded,
            title: 'No symptom entries yet',
            message: 'Add symptoms from the Symptoms tab to see simple counts.',
          )
        else
          _Card(
            child: Column(
              children: symptoms
                  .map(
                    (entry) => _BarRow(
                      label: periodSymptomLabel(entry.key),
                      value: entry.value,
                      max: maxSymptom,
                      color: _coral,
                      suffix: 'day${entry.value == 1 ? '' : 's'}',
                    ),
                  )
                  .toList(growable: false),
            ),
          ),
        const SizedBox(height: 18),
        _SectionLabel('MOOD PATTERNS'),
        if (moods.isEmpty)
          const _EmptyCard(
            icon: Icons.mood_outlined,
            title: 'No moods recorded yet',
            message: 'Pick a mood in the daily log to see patterns here.',
          )
        else
          _Card(
            child: Column(
              children: moods
                  .map(
                    (entry) => _BarRow(
                      label: periodMoodLabel(entry.key),
                      value: entry.value,
                      max: maxMood,
                      color: _violet,
                      suffix: 'day${entry.value == 1 ? '' : 's'}',
                    ),
                  )
                  .toList(growable: false),
            ),
          ),
        const SizedBox(height: 18),
        _SectionLabel('MOOD BY RECENT CYCLE'),
        _MoodByCycleCard(cycles: _data.cycles, logs: logs),
        const SizedBox(height: 16),
        _PrivacyNote(
          text:
              'These summaries describe your recorded entries only. Orbit does '
              'not diagnose conditions, interpret symptoms as medical findings, '
              'or send this data to analytics services.',
        ),
      ],
    );
  }

  Widget _settingsSection() {
    final settings = _data.settings;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
      children: [
        const _IntroHeader(
          title: 'Your tracker, your rules',
          subtitle:
              'Cycle defaults, reminders and privacy controls for Period '
              'Tracker.',
        ),
        const SizedBox(height: 16),
        _SectionLabel('CYCLE ESTIMATES'),
        _Card(
          child: Column(
            children: [
              _SettingStepper(
                label: 'Default cycle length',
                helper:
                    'Used when there is not enough recorded history. Adapts '
                    'automatically as you add periods.',
                value: settings.cycleLength,
                min: 20,
                max: 45,
                unit: 'days',
                onChanged: (value) =>
                    _updateSettings(settings.copyWith(cycleLength: value)),
              ),
              const Divider(color: AppTheme.line, height: 22),
              _SettingStepper(
                label: 'Default period duration',
                helper: 'Used when a period has no recorded end date yet.',
                value: settings.periodLength,
                min: 1,
                max: 12,
                unit: 'days',
                onChanged: (value) =>
                    _updateSettings(settings.copyWith(periodLength: value)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SectionLabel('REMINDERS'),
        _ReminderTile(
          title: 'Expected upcoming period',
          subtitle: settings.expectedPeriodReminder
              ? (settings.expectedDaysBefore == 0
                    ? 'On the estimated start · '
                          '${_timeLabel(settings.expectedHour, settings.expectedMinute)}'
                    : '${settings.expectedDaysBefore} day'
                          '${settings.expectedDaysBefore == 1 ? '' : 's'} before · '
                          '${_timeLabel(settings.expectedHour, settings.expectedMinute)}')
              : 'Get a heads-up before the estimated start.',
          value: settings.expectedPeriodReminder,
          onChanged: (value) => _updateSettings(
            settings.copyWith(expectedPeriodReminder: value),
            askPermission: value,
          ),
        ),
        if (settings.expectedPeriodReminder)
          _Card(
            child: Column(
              children: [
                _SettingStepper(
                  label: 'Days before',
                  helper: 'Choose how early the reminder should arrive.',
                  value: settings.expectedDaysBefore,
                  min: 0,
                  max: 7,
                  unit: 'days',
                  onChanged: (value) => _updateSettings(
                    settings.copyWith(expectedDaysBefore: value),
                  ),
                ),
                const Divider(color: AppTheme.line, height: 20),
                _TimeTile(
                  label: 'Reminder time',
                  hour: settings.expectedHour,
                  minute: settings.expectedMinute,
                  onTap: () async {
                    final picked = await _pickTime(
                      settings.expectedHour,
                      settings.expectedMinute,
                    );
                    if (picked != null) {
                      await _updateSettings(
                        settings.copyWith(
                          expectedHour: picked.hour,
                          expectedMinute: picked.minute,
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        _ReminderTile(
          title: 'Expected cycle start',
          subtitle: settings.cycleStartReminder
              ? 'On the estimated start · '
                    '${_timeLabel(settings.cycleStartHour, settings.cycleStartMinute)}'
              : 'A reminder on the estimated first day.',
          value: settings.cycleStartReminder,
          onChanged: (value) => _updateSettings(
            settings.copyWith(cycleStartReminder: value),
            askPermission: value,
          ),
        ),
        if (settings.cycleStartReminder)
          _Card(
            child: _TimeTile(
              label: 'Reminder time',
              hour: settings.cycleStartHour,
              minute: settings.cycleStartMinute,
              onTap: () async {
                final picked = await _pickTime(
                  settings.cycleStartHour,
                  settings.cycleStartMinute,
                );
                if (picked != null) {
                  await _updateSettings(
                    settings.copyWith(
                      cycleStartHour: picked.hour,
                      cycleStartMinute: picked.minute,
                    ),
                  );
                }
              },
            ),
          ),
        _ReminderTile(
          title: 'Daily symptom logging',
          subtitle: settings.dailyLogReminder
              ? 'Daily at ${_timeLabel(settings.dailyLogHour, settings.dailyLogMinute)}'
              : 'An optional nudge to check in.',
          value: settings.dailyLogReminder,
          onChanged: (value) => _updateSettings(
            settings.copyWith(dailyLogReminder: value),
            askPermission: value,
          ),
        ),
        if (settings.dailyLogReminder)
          _Card(
            child: _TimeTile(
              label: 'Reminder time',
              hour: settings.dailyLogHour,
              minute: settings.dailyLogMinute,
              onTap: () async {
                final picked = await _pickTime(
                  settings.dailyLogHour,
                  settings.dailyLogMinute,
                );
                if (picked != null) {
                  await _updateSettings(
                    settings.copyWith(
                      dailyLogHour: picked.hour,
                      dailyLogMinute: picked.minute,
                    ),
                  );
                }
              },
            ),
          ),
        const SizedBox(height: 10),
        _SectionLabel('CUSTOM REMINDERS'),
        if (settings.customReminders.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'No custom reminders yet.',
              style: TextStyle(color: AppTheme.muted, fontSize: 11),
            ),
          )
        else
          ...settings.customReminders.map(
            (reminder) => _CustomReminderTile(
              reminder: reminder,
              onToggle: (value) => _updateSettings(
                settings.copyWith(
                  customReminders: settings.customReminders
                      .map(
                        (item) => item.id == reminder.id
                            ? item.copyWith(enabled: value)
                            : item,
                      )
                      .toList(growable: false),
                ),
                askPermission: value,
              ),
              onEdit: () => _editCustomReminder(reminder),
              onDelete: () => _deleteCustomReminder(reminder),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _addCustomReminder,
            icon: const Icon(Icons.add_alarm_rounded, size: 18),
            label: const Text('ADD CUSTOM REMINDER'),
          ),
        ),
        const SizedBox(height: 10),
        _ReminderTile(
          title: 'Detailed lock-screen text',
          subtitle: settings.detailedNotifications
              ? 'Reminders may show period or symptom wording on the lock screen.'
              : 'Private by default: lock-screen text stays generic.',
          value: settings.detailedNotifications,
          onChanged: (value) =>
              _updateSettings(settings.copyWith(detailedNotifications: value)),
        ),
        const SizedBox(height: 18),
        _SectionLabel('PRIVACY'),
        _PrivacyNote(
          text:
              'Period Tracker records are scoped to your signed-in account. '
              'They are stored locally and synced only to your own Firestore '
              'records. They are never uploaded to Firebase Storage, written to '
              'application logs, shared publicly or sent to analytics. Drive '
              'backups use your own Google account and are never deleted here.',
        ),
        const SizedBox(height: 18),
        _SectionLabel('DRIVE RESTORE'),
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Restore from your active Google Drive backup',
                style: TextStyle(
                  color: AppTheme.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Reads the Period Tracker folder in your active backup version '
                'and merges records by date. Existing records are kept and '
                'nothing is duplicated.',
                style: TextStyle(
                  color: AppTheme.muted,
                  fontSize: 10.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _restoring ? null : _restoreFromDrive,
                  icon: _restoring
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_download_rounded, size: 18),
                  label: Text(
                    _restoring ? 'RESTORING…' : 'RESTORE FROM GOOGLE DRIVE',
                  ),
                ),
              ),
              if (_settingsMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _settingsMessage!,
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 10.5,
                    height: 1.5,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SectionLabel('NOTIFICATIONS'),
        _Card(
          child: Row(
            children: [
              Icon(
                _notificationsEnabled
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_off_rounded,
                color: _notificationsEnabled ? _mint : AppTheme.muted,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _notificationsEnabled
                      ? 'Notifications are allowed for Orbit. Lock-screen text '
                            'is generic unless you enable detailed text above.'
                      : 'Notifications are blocked. Android settings must allow '
                            'Orbit notifications before reminders can work.',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 10.5,
                    height: 1.5,
                  ),
                ),
              ),
              if (!_notificationsEnabled)
                TextButton(
                  onPressed: () => _ensureNotificationPermission(),
                  child: const Text('ALLOW'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  static String _timeLabel(int hour, int minute) {
    final period = hour >= 12 ? 'PM' : 'AM';
    final display = hour % 12 == 0 ? 12 : hour % 12;
    return '$display:${minute.toString().padLeft(2, '0')} $period';
  }
}

// ---------------------------------------------------------------------------
// Private components
// ---------------------------------------------------------------------------

class _DayState {
  const _DayState({
    required this.recorded,
    required this.predictedPeriod,
    required this.fertile,
    required this.ovulation,
    required this.cycleDay,
    required this.cycle,
    required this.hasLog,
  });

  final bool recorded;
  final bool predictedPeriod;
  final bool fertile;
  final bool ovulation;
  final int? cycleDay;
  final PeriodCycle? cycle;
  final bool hasLog;
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.prediction,
    required this.today,
    required this.todayState,
    required this.onLogToday,
    required this.onStartPeriod,
    required this.onEndPeriod,
  });

  final PeriodPrediction prediction;
  final DateTime today;
  final _DayState todayState;
  final VoidCallback onLogToday;
  final VoidCallback onStartPeriod;
  final VoidCallback onEndPeriod;

  @override
  Widget build(BuildContext context) {
    final cycleDay = prediction.currentCycleDay;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF432C46), Color(0xFF221D31)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _rose.withValues(alpha: .24)),
        boxShadow: [
          BoxShadow(
            color: _rose.withValues(alpha: .12),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            cycleDay == null ? 'NO CYCLE YET' : 'CYCLE DAY',
            style: TextStyle(
              color: _rose.withValues(alpha: .85),
              fontSize: 9,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.6,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            cycleDay == null ? 'Ready when you are' : '$cycleDay',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 42,
              height: 1,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.2,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            prediction.nextPeriodLabel,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              height: 1.5,
            ),
          ),
          if (prediction.isLate) ...[
            const SizedBox(height: 4),
            const Text(
              'Cycles can vary. This is an estimate, not a medical finding.',
              style: TextStyle(
                color: Colors.white54,
                fontSize: 10,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _HeroAction(
                  icon: Icons.favorite_rounded,
                  label: 'LOG TODAY',
                  onTap: onLogToday,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _HeroAction(
                  icon: todayState.recorded
                      ? Icons.flag_rounded
                      : Icons.water_drop_rounded,
                  label: todayState.recorded ? 'END PERIOD' : 'PERIOD START',
                  onTap: todayState.recorded ? onEndPeriod : onStartPeriod,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroAction extends StatelessWidget {
  const _HeroAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white.withValues(alpha: .08),
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white, size: 16),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .9,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CalendarCard extends StatelessWidget {
  const _CalendarCard({
    required this.month,
    required this.selected,
    required this.today,
    required this.stateFor,
    required this.predictedStarts,
    required this.onSelect,
  });

  final DateTime month;
  final DateTime selected;
  final DateTime today;
  final _DayState Function(DateTime) stateFor;
  final Set<DateTime> predictedStarts;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final leading = first.weekday % 7; // Sunday-start grid.
    final cells = <DateTime?>[
      for (var index = 0; index < leading; index++) null,
      for (var day = 1; day <= daysInMonth; day++)
        DateTime(month.year, month.month, day),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.line),
      ),
      child: Column(
        children: [
          Row(
            children: const ['S', 'M', 'T', 'W', 'T', 'F', 'S']
                .map(
                  (label) => Expanded(
                    child: Center(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                )
                .toList(growable: false),
          ),
          const SizedBox(height: 6),
          for (var row = 0; row < cells.length ~/ 7; row++)
            Row(
              children: [
                for (var column = 0; column < 7; column++)
                  Expanded(
                    child: _CalendarCell(
                      day: cells[row * 7 + column],
                      selected:
                          cells[row * 7 + column] != null &&
                          periodSameDay(cells[row * 7 + column]!, selected),
                      today:
                          cells[row * 7 + column] != null &&
                          periodSameDay(cells[row * 7 + column]!, today),
                      state: cells[row * 7 + column] == null
                          ? null
                          : stateFor(cells[row * 7 + column]!),
                      predictedStart:
                          cells[row * 7 + column] != null &&
                          predictedStarts.any(
                            (start) =>
                                periodSameDay(start, cells[row * 7 + column]!),
                          ),
                      onTap: cells[row * 7 + column] == null
                          ? null
                          : () => onSelect(cells[row * 7 + column]!),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _CalendarCell extends StatelessWidget {
  const _CalendarCell({
    required this.day,
    required this.selected,
    required this.today,
    required this.state,
    required this.predictedStart,
    required this.onTap,
  });

  final DateTime? day;
  final bool selected;
  final bool today;
  final _DayState? state;
  final bool predictedStart;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (day == null) return const SizedBox(height: 42);
    final value = state;
    Color background = Colors.transparent;
    Color border = Colors.transparent;
    Color text = AppTheme.ink;
    if (value != null) {
      if (value.recorded) {
        background = _rose.withValues(alpha: .62);
        text = Colors.white;
      } else if (value.predictedPeriod) {
        background = _rose.withValues(alpha: .10);
        border = _rose.withValues(alpha: .45);
      } else if (value.fertile) {
        background = _mint.withValues(alpha: .10);
      } else if (value.ovulation) {
        background = _gold.withValues(alpha: .12);
      }
      if (value.ovulation && !value.recorded) {
        border = _gold.withValues(alpha: .55);
      }
    }
    if (selected) border = _violet;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: onTap,
          child: Container(
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: selected ? _violet : border,
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text(
                  '${day!.day}',
                  style: TextStyle(
                    color: text,
                    fontSize: 11,
                    fontWeight: predictedStart || today || selected
                        ? FontWeight.w800
                        : FontWeight.w500,
                  ),
                ),
                if (today && !value!.recorded)
                  Positioned(
                    bottom: 3,
                    child: Container(
                      width: 3,
                      height: 3,
                      decoration: const BoxDecoration(
                        color: _sky,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                if (value != null && value.hasLog)
                  Positioned(
                    top: 3,
                    right: 4,
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: const BoxDecoration(
                        color: _violet,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                if (value != null && value.ovulation && !value.recorded)
                  Positioned(
                    bottom: 2,
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: const BoxDecoration(
                        color: _gold,
                        shape: BoxShape.circle,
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
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 14,
    runSpacing: 8,
    children: const [
      _LegendItem(color: _rose, label: 'Recorded period'),
      _LegendItem(color: _roseSoft, label: 'Estimated period'),
      _LegendItem(color: _mint, label: 'Fertile estimate'),
      _LegendItem(color: _gold, label: 'Ovulation estimate'),
      _LegendItem(color: _violet, label: 'Daily log saved'),
    ],
  );
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: color.withValues(alpha: .75),
          shape: BoxShape.circle,
        ),
      ),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 9.5)),
    ],
  );
}

class _FlowSelector extends StatelessWidget {
  const _FlowSelector({required this.value, required this.onChanged});

  final PeriodFlow value;
  final ValueChanged<PeriodFlow> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: PeriodFlow.values
        .map((flow) {
          final selected = value == flow;
          return ChoiceChip(
            label: Text(flow.label),
            selected: selected,
            selectedColor: _rose.withValues(alpha: .28),
            backgroundColor: AppTheme.surface,
            side: BorderSide(color: selected ? _rose : AppTheme.line),
            labelStyle: TextStyle(
              color: selected ? AppTheme.ink : AppTheme.muted,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              fontSize: 12,
            ),
            onSelected: (_) => onChanged(flow),
          );
        })
        .toList(growable: false),
  );
}

class _SymptomCard extends StatelessWidget {
  const _SymptomCard({
    required this.symptomKey,
    required this.labels,
    required this.values,
    required this.onChanged,
    this.onRemove,
  });

  final List<String> symptomKey;
  final Map<String, String> labels;
  final Map<String, int> values;
  final void Function(String key, int value) onChanged;
  final ValueChanged<String>? onRemove;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppTheme.line),
    ),
    child: Column(
      children: symptomKey
          .map((key) {
            final value = values[key] ?? 0;
            return Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      labels[key] ?? periodSymptomLabel(key),
                      style: const TextStyle(
                        color: AppTheme.ink,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _IntensityPicker(
                    value: value,
                    onChanged: (next) => onChanged(key, next),
                  ),
                  if (onRemove != null)
                    IconButton(
                      onPressed: () => onRemove!(key),
                      icon: const Icon(Icons.close_rounded, size: 16),
                      color: AppTheme.muted,
                      tooltip: 'Remove custom symptom',
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            );
          })
          .toList(growable: false),
    ),
  );
}

class _IntensityPicker extends StatelessWidget {
  const _IntensityPicker({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (index) {
        final level = index + 1;
        final active = value >= level;
        return InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => onChanged(value == level ? 0 : level),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
            child: Container(
              width: 17,
              height: 17,
              decoration: BoxDecoration(
                color: active
                    ? _coral.withValues(alpha: .75)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: active ? _coral : AppTheme.line),
              ),
              child: active
                  ? const Icon(
                      Icons.check_rounded,
                      size: 12,
                      color: Colors.white,
                    )
                  : null,
            ),
          ),
        );
      }),
    );
  }
}

class _DateNavigator extends StatelessWidget {
  const _DateNavigator({
    required this.date,
    required this.onPrevious,
    required this.onNext,
    required this.onPick,
  });

  final DateTime date;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppTheme.line),
    ),
    child: Row(
      children: [
        IconButton(
          onPressed: onPrevious,
          icon: const Icon(Icons.chevron_left_rounded),
          tooltip: 'Previous day',
        ),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onPick,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                children: [
                  Text(
                    '${periodShortDate(date)} · ${date.year}',
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'TAP TO CHOOSE A DATE',
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontSize: 8,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: onNext,
          icon: const Icon(Icons.chevron_right_rounded),
          tooltip: 'Next day',
        ),
      ],
    ),
  );
}

class _DayLogSummary extends StatelessWidget {
  const _DayLogSummary({required this.log});

  final PeriodDayLog log;

  @override
  Widget build(BuildContext context) {
    final symptoms = log.symptomLabels;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surfaceRaised,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (log.flow != PeriodFlow.none)
            Text(
              '${log.flow.label} flow',
              style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (log.mood.isNotEmpty)
            Text(
              'Mood: ${periodMoodLabel(log.mood)}',
              style: const TextStyle(color: AppTheme.muted, fontSize: 10.5),
            ),
          if (symptoms.isNotEmpty)
            Text(
              'Symptoms: ${symptoms.join(', ')}',
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 10.5,
                height: 1.4,
              ),
            ),
          if (log.medication.isNotEmpty)
            Text(
              'Medication: ${log.medication}',
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 10.5,
                height: 1.4,
              ),
            ),
          if (log.notes.isNotEmpty)
            Text(
              'Notes: ${log.notes}',
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 10.5,
                height: 1.4,
              ),
            ),
        ],
      ),
    );
  }
}

class _CycleTile extends StatelessWidget {
  const _CycleTile({
    required this.cycle,
    required this.onEdit,
    required this.onDelete,
  });

  final PeriodCycle cycle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final today = periodDateOnly(DateTime.now());
    final duration = cycle.durationDays(today);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.line),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _rose.withValues(alpha: .16),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(Icons.water_drop_rounded, color: _rose, size: 18),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cycle.endDate == null
                      ? '${periodShortDate(cycle.startDate)} · ongoing'
                      : '${periodShortDate(cycle.startDate)} – '
                            '${periodShortDate(cycle.endDate!)}',
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$duration day${duration == 1 ? '' : 's'}'
                  '${cycle.note.isEmpty ? '' : ' · ${cycle.note}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 17),
            color: AppTheme.muted,
            tooltip: 'Edit period',
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline_rounded, size: 17),
            color: AppTheme.muted,
            tooltip: 'Delete period',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

class _ReminderTile extends StatelessWidget {
  const _ReminderTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppTheme.line),
    ),
    child: SwitchListTile(
      value: value,
      onChanged: onChanged,
      activeThumbColor: _violet,
      title: Text(
        title,
        style: const TextStyle(
          color: AppTheme.ink,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(
          color: AppTheme.muted,
          fontSize: 10.5,
          height: 1.4,
        ),
      ),
    ),
  );
}

class _CustomReminderTile extends StatelessWidget {
  const _CustomReminderTile({
    required this.reminder,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final PeriodReminder reminder;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppTheme.line),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                reminder.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '${PeriodTrackerScreenStateHelpers.timeLabel(reminder.hour, reminder.minute)} · daily',
                style: const TextStyle(color: AppTheme.muted, fontSize: 10),
              ),
            ],
          ),
        ),
        Switch(
          value: reminder.enabled,
          onChanged: onToggle,
          activeThumbColor: _violet,
        ),
        IconButton(
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined, size: 17),
          color: AppTheme.muted,
          visualDensity: VisualDensity.compact,
        ),
        IconButton(
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline_rounded, size: 17),
          color: AppTheme.muted,
          visualDensity: VisualDensity.compact,
        ),
      ],
    ),
  );
}

class _SettingStepper extends StatelessWidget {
  const _SettingStepper({
    required this.label,
    required this.helper,
    required this.value,
    required this.min,
    required this.max,
    required this.unit,
    required this.onChanged,
  });

  final String label;
  final String helper;
  final int value;
  final int min;
  final int max;
  final String unit;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            onPressed: value > min ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
            color: _violet,
            visualDensity: VisualDensity.compact,
          ),
          SizedBox(
            width: 70,
            child: Text(
              '$value $unit',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          IconButton(
            onPressed: value < max ? () => onChanged(value + 1) : null,
            icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
            color: _violet,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
      Text(
        helper,
        style: const TextStyle(
          color: AppTheme.muted,
          fontSize: 10,
          height: 1.4,
        ),
      ),
    ],
  );
}

class _TimeTile extends StatelessWidget {
  const _TimeTile({
    required this.label,
    required this.hour,
    required this.minute,
    required this.onTap,
  });

  final String label;
  final int hour;
  final int minute;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
    leading: const Icon(Icons.schedule_rounded, color: _violet, size: 20),
    title: Text(
      label,
      style: const TextStyle(
        color: AppTheme.ink,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    ),
    subtitle: Text(
      PeriodTrackerScreenStateHelpers.timeLabel(hour, minute),
      style: const TextStyle(color: AppTheme.muted, fontSize: 10.5),
    ),
    trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
    onTap: onTap,
  );
}

class _IntroHeader extends StatelessWidget {
  const _IntroHeader({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(
          color: AppTheme.ink,
          fontSize: 21,
          height: 1.15,
          fontWeight: FontWeight.w800,
          letterSpacing: -.5,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        subtitle,
        style: const TextStyle(
          color: AppTheme.muted,
          fontSize: 11.5,
          height: 1.45,
        ),
      ),
    ],
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppTheme.line),
    ),
    child: child,
  );
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.rows});

  final String title;
  final List<_InfoRowData> rows;

  @override
  Widget build(BuildContext context) => _Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppTheme.ink,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        ...rows.map(
          (row) => Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(row.icon, color: row.color, size: 17),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.label,
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: .4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        row.value,
                        style: const TextStyle(
                          color: AppTheme.ink,
                          fontSize: 11.5,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _InfoRowData {
  const _InfoRowData({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.unit,
    required this.color,
    this.compactValue = false,
  });

  final String label;
  final String value;
  final String unit;
  final Color color;
  final bool compactValue;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppTheme.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppTheme.muted,
            fontSize: 9,
            fontWeight: FontWeight.w700,
            letterSpacing: .3,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: compactValue ? 13 : 24,
            height: 1,
            fontWeight: FontWeight.w800,
            letterSpacing: -.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          unit,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppTheme.muted, fontSize: 8.5),
        ),
      ],
    ),
  );
}

class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.label,
    required this.value,
    required this.max,
    required this.color,
    required this.suffix,
  });

  final String label;
  final int value;
  final int max;
  final Color color;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final ratio = max == 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 108,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppTheme.ink, fontSize: 10.5),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 6,
                backgroundColor: AppTheme.surfaceRaised,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 48,
            child: Text(
              '$value $suffix',
              textAlign: TextAlign.right,
              style: const TextStyle(color: AppTheme.muted, fontSize: 9.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _MoodByCycleCard extends StatelessWidget {
  const _MoodByCycleCard({required this.cycles, required this.logs});

  final List<PeriodCycle> cycles;
  final List<PeriodDayLog> logs;

  @override
  Widget build(BuildContext context) {
    final recent = cycles.length > 3
        ? cycles.sublist(cycles.length - 3)
        : cycles;
    if (recent.isEmpty || logs.isEmpty) {
      return const _EmptyCard(
        icon: Icons.mood_outlined,
        title: 'No cycle moods yet',
        message: 'Mood summaries appear once a cycle and mood logs exist.',
      );
    }
    final today = periodDateOnly(DateTime.now());
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: recent
            .map((cycle) {
              final end = cycle.endDate ?? today;
              final counts = <String, int>{};
              for (final log in logs) {
                if (log.mood.isEmpty) continue;
                if (log.date.isBefore(cycle.startDate) ||
                    log.date.isAfter(end)) {
                  continue;
                }
                counts[log.mood] = (counts[log.mood] ?? 0) + 1;
              }
              final entries = counts.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value));
              final top = entries.isEmpty
                  ? 'No moods logged'
                  : periodMoodLabel(entries.first.key);
              return Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Row(
                  children: [
                    SizedBox(
                      width: 84,
                      child: Text(
                        periodShortDate(cycle.startDate),
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 10,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        top,
                        style: const TextStyle(
                          color: AppTheme.ink,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      entries.isEmpty ? '' : '${entries.first.value} days',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 9.5,
                      ),
                    ),
                  ],
                ),
              );
            })
            .toList(growable: false),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .16),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withValues(alpha: .4)),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: color,
        fontSize: 9,
        fontWeight: FontWeight.w800,
        letterSpacing: .3,
      ),
    ),
  );
}

class _DialogDateRow extends StatelessWidget {
  const _DialogDateRow({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.muted, fontSize: 11),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: AppTheme.ink,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 4),
          const Icon(
            Icons.calendar_today_rounded,
            color: AppTheme.muted,
            size: 15,
          ),
        ],
      ),
    ),
  );
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: const Color(0xFF151721),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFF292B3B)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.lock_outline_rounded, color: _mint, size: 18),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 10,
              height: 1.5,
            ),
          ),
        ),
      ],
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 8, top: 2),
    child: Text(
      label,
      style: const TextStyle(
        color: AppTheme.muted,
        fontSize: 9,
        fontWeight: FontWeight.w900,
        letterSpacing: 1.4,
      ),
    ),
  );
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppTheme.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: _rose, size: 22),
        const SizedBox(height: 10),
        Text(
          title,
          style: const TextStyle(
            color: AppTheme.ink,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          message,
          style: const TextStyle(
            color: AppTheme.muted,
            fontSize: 10.5,
            height: 1.5,
          ),
        ),
        if (action != null && onAction != null) ...[
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: onAction,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(action!),
          ),
        ],
      ],
    ),
  );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline_rounded, color: _coral, size: 40),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 12,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(onPressed: onRetry, child: const Text('TRY AGAIN')),
        ],
      ),
    ),
  );
}

/// Small helper kept outside the screen state so private widgets can format
/// times without copying the label logic.
class PeriodTrackerScreenStateHelpers {
  const PeriodTrackerScreenStateHelpers._();

  static String timeLabel(int hour, int minute) {
    final period = hour >= 12 ? 'PM' : 'AM';
    final display = hour % 12 == 0 ? 12 : hour % 12;
    return '$display:${minute.toString().padLeft(2, '0')} $period';
  }
}
