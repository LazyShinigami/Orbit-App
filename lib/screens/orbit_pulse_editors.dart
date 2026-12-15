import 'package:flutter/material.dart';

import '../models/orbit_pulse.dart';
import '../theme/app_theme.dart';

const Color _pulseViolet = Color(0xFFAA96FF);
const Color _pulseMint = Color(0xFF8EE6D1);
const Color _pulseGold = Color(0xFFFFD978);
const Color _pulseCoral = Color(0xFFFFA991);

Future<PulseHabit?> showPulseHabitEditor(
  BuildContext context, {
  PulseHabit? initial,
  required List<PulseGoal> goals,
}) {
  return showDialog<PulseHabit>(
    context: context,
    builder: (_) => _HabitEditorDialog(initial: initial, goals: goals),
  );
}

Future<PulseGoal?> showPulseGoalEditor(
  BuildContext context, {
  PulseGoal? initial,
}) {
  return showDialog<PulseGoal>(
    context: context,
    builder: (_) => _GoalEditorDialog(initial: initial),
  );
}

Future<double?> showPulseProgressDialog(
  BuildContext context, {
  required PulseGoal goal,
}) {
  return showDialog<double>(
    context: context,
    builder: (_) => _ProgressDialog(goal: goal),
  );
}

class _HabitEditorDialog extends StatefulWidget {
  const _HabitEditorDialog({this.initial, required this.goals});

  final PulseHabit? initial;
  final List<PulseGoal> goals;

  @override
  State<_HabitEditorDialog> createState() => _HabitEditorDialogState();
}

class _HabitEditorDialogState extends State<_HabitEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _target;
  late final TextEditingController _unit;
  late final TextEditingController _timesPerWeek;
  late PulseHabitFrequency _frequency;
  late Set<int> _weekdays;
  late DateTime _startDate;
  late List<int> _reminders;
  String? _goalId;

  @override
  void initState() {
    super.initState();
    final habit = widget.initial;
    _name = TextEditingController(text: habit?.name ?? '');
    _description = TextEditingController(text: habit?.description ?? '');
    _target = TextEditingController(
      text: habit?.target == null ? '' : _number(habit!.target!),
    );
    _unit = TextEditingController(text: habit?.unit ?? '');
    _timesPerWeek = TextEditingController(text: '${habit?.timesPerWeek ?? 3}');
    _frequency = habit?.frequency ?? PulseHabitFrequency.daily;
    _weekdays = {
      ...(habit?.weekdays ?? const [1, 2, 3, 4, 5, 6, 7]),
    };
    _startDate = habit?.startDate ?? pulseDateOnly(DateTime.now());
    _reminders = [...(habit?.reminderMinutes ?? const <int>[])];
    _goalId = habit?.goalId;
    final goalExists = widget.goals.any((goal) => goal.id == _goalId);
    if (!goalExists) _goalId = null;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _target.dispose();
    _unit.dispose();
    _timesPerWeek.dispose();
    super.dispose();
  }

  Future<void> _pickStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (picked != null) {
      setState(() => _startDate = pulseDateOnly(picked));
    }
  }

  Future<void> _addReminder() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 8, minute: 0),
    );
    if (picked == null) return;
    final minute = picked.hour * 60 + picked.minute;
    setState(() => _reminders = {..._reminders, minute}.toList()..sort());
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      _message('Give this habit a name first.');
      return;
    }
    final targetText = _target.text.trim();
    final target = targetText.isEmpty ? null : double.tryParse(targetText);
    if (targetText.isNotEmpty && (target == null || target <= 0)) {
      _message('The optional target must be a positive number.');
      return;
    }
    var days = _weekdays.toList()..sort();
    if (_frequency == PulseHabitFrequency.selectedDays && days.isEmpty) {
      days = const [1, 2, 3, 4, 5];
    }
    final times = int.tryParse(_timesPerWeek.text.trim()) ?? 3;
    final now = DateTime.now();
    final habit = PulseHabit(
      id: widget.initial?.id ?? pulseNewId('ph_'),
      name: name,
      description: _description.text.trim(),
      frequency: _frequency,
      weekdays: days,
      timesPerWeek: times.clamp(1, 7),
      startDate: _startDate,
      target: target,
      unit: _unit.text.trim(),
      goalId: _goalId,
      reminderMinutes: _reminders.toSet().toList()..sort(),
      archived: widget.initial?.archived ?? false,
      createdAt: widget.initial?.createdAt ?? now,
      updatedAt: now,
    );
    Navigator.pop(context, habit);
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text(widget.initial == null ? 'New habit' : 'Edit habit'),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      content: SizedBox(
        width: 430,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: inset + 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Habit name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _description,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<PulseHabitFrequency>(
                initialValue: _frequency,
                dropdownColor: AppTheme.surfaceRaised,
                decoration: const InputDecoration(labelText: 'Frequency'),
                items: PulseHabitFrequency.values
                    .map(
                      (frequency) => DropdownMenuItem(
                        value: frequency,
                        child: Text(frequency.label),
                      ),
                    )
                    .toList(growable: false),
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _frequency = value);
                },
              ),
              if (_frequency == PulseHabitFrequency.selectedDays) ...[
                const SizedBox(height: 12),
                const Text(
                  'Which days?',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var day = 1; day <= 7; day++)
                      FilterChip(
                        selected: _weekdays.contains(day),
                        label: Text(pulseWeekdayShort(day)),
                        onSelected: (selected) {
                          setState(() {
                            if (selected) {
                              _weekdays.add(day);
                            } else {
                              _weekdays.remove(day);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ],
              if (_frequency == PulseHabitFrequency.timesPerWeek) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _timesPerWeek,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Target sessions per week',
                    helperText:
                        'Any day counts. Unscheduled days are not missed.',
                  ),
                ),
              ],
              const SizedBox(height: 10),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _pickStartDate,
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Start date'),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.calendar_month_rounded,
                        size: 18,
                        color: _pulseViolet,
                      ),
                      const SizedBox(width: 8),
                      Text(pulseShortDate(_startDate)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _target,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Target (optional)',
                        hintText: 'e.g. 20',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _unit,
                      decoration: const InputDecoration(
                        labelText: 'Unit',
                        hintText: 'pages',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                initialValue: _goalId,
                dropdownColor: AppTheme.surfaceRaised,
                decoration: const InputDecoration(
                  labelText: 'Link to a goal (optional)',
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('No linked goal'),
                  ),
                  for (final goal in widget.goals.where(
                    (goal) => !goal.archived,
                  ))
                    DropdownMenuItem<String?>(
                      value: goal.id,
                      child: Text(goal.title),
                    ),
                ],
                onChanged: (value) => setState(() => _goalId = value),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Reminders',
                      style: TextStyle(
                        color: AppTheme.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _addReminder,
                    icon: const Icon(Icons.add_alarm_rounded, size: 17),
                    label: const Text('Add time'),
                  ),
                ],
              ),
              if (_reminders.isEmpty)
                const Text(
                  'No reminders yet. Quiet hours can shift these to a calmer time.',
                  style: TextStyle(color: AppTheme.muted, fontSize: 11),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final minute in _reminders)
                      InputChip(
                        label: Text(pulseClockLabel(minute)),
                        onDeleted: () => setState(
                          () => _reminders = [..._reminders]..remove(minute),
                        ),
                        deleteIcon: const Icon(Icons.close_rounded, size: 15),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save habit')),
      ],
    );
  }
}

class _GoalEditorDialog extends StatefulWidget {
  const _GoalEditorDialog({this.initial});

  final PulseGoal? initial;

  @override
  State<_GoalEditorDialog> createState() => _GoalEditorDialogState();
}

class _GoalEditorDialogState extends State<_GoalEditorDialog> {
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _target;
  late final TextEditingController _current;
  late final TextEditingController _unit;
  late final TextEditingController _milestones;
  DateTime? _deadline;
  late List<int> _reminders;

  @override
  void initState() {
    super.initState();
    final goal = widget.initial;
    _title = TextEditingController(text: goal?.title ?? '');
    _description = TextEditingController(text: goal?.description ?? '');
    _target = TextEditingController(
      text: goal == null ? '' : _number(goal.target),
    );
    _current = TextEditingController(
      text: goal == null ? '0' : _number(goal.current),
    );
    _unit = TextEditingController(text: goal?.unit ?? '');
    _milestones = TextEditingController(
      text: (goal?.milestones ?? const [25, 50, 75]).join(', '),
    );
    _deadline = goal?.deadline;
    _reminders = [...(goal?.reminderMinutes ?? const <int>[])];
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _target.dispose();
    _current.dispose();
    _unit.dispose();
    _milestones.dispose();
    super.dispose();
  }

  Future<void> _pickDeadline() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _deadline ?? DateTime.now().add(const Duration(days: 30)),
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (picked != null) setState(() => _deadline = pulseDateOnly(picked));
  }

  Future<void> _addReminder() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 9, minute: 0),
    );
    if (picked == null) return;
    final minute = picked.hour * 60 + picked.minute;
    setState(() => _reminders = {..._reminders, minute}.toList()..sort());
  }

  void _save() {
    final title = _title.text.trim();
    final target = double.tryParse(_target.text.trim());
    final current = double.tryParse(_current.text.trim());
    if (title.isEmpty) {
      _message('Give this goal a title.');
      return;
    }
    if (target == null || target <= 0) {
      _message('The goal target must be greater than zero.');
      return;
    }
    if (current == null || current < 0) {
      _message('Current progress must be zero or more.');
      return;
    }
    final milestones =
        _milestones.text
            .split(RegExp(r'[,\s]+'))
            .map(int.tryParse)
            .whereType<int>()
            .where((value) => value > 0 && value < 100)
            .toSet()
            .toList()
          ..sort();
    final now = DateTime.now();
    final goal = PulseGoal(
      id: widget.initial?.id ?? pulseNewId('pg_'),
      title: title,
      description: _description.text.trim(),
      target: target,
      current: current,
      unit: _unit.text.trim(),
      deadline: _deadline,
      milestones: milestones.isEmpty ? const [25, 50, 75] : milestones,
      reminderMinutes: _reminders.toSet().toList()..sort(),
      archived: widget.initial?.archived ?? false,
      createdAt: widget.initial?.createdAt ?? now,
      updatedAt: now,
    );
    Navigator.pop(context, goal);
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text(widget.initial == null ? 'New goal' : 'Edit goal'),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      content: SizedBox(
        width: 430,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: inset + 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Goal title'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _description,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Why it matters (optional)',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _target,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Target'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _current,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Current progress',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _unit,
                decoration: const InputDecoration(
                  labelText: 'Unit (optional)',
                  hintText: 'pages, workouts, chapters',
                ),
              ),
              const SizedBox(height: 10),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _pickDeadline,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Deadline (optional)',
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.event_rounded,
                        size: 18,
                        color: _pulseMint,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _deadline == null
                              ? 'No deadline'
                              : pulseShortDate(_deadline!),
                        ),
                      ),
                      if (_deadline != null)
                        IconButton(
                          onPressed: () => setState(() => _deadline = null),
                          icon: const Icon(Icons.close_rounded, size: 17),
                          tooltip: 'Clear deadline',
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _milestones,
                decoration: const InputDecoration(
                  labelText: 'Milestones (%)',
                  helperText: 'Comma separated, e.g. 25, 50, 75',
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Goal reminders',
                      style: TextStyle(
                        color: AppTheme.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _addReminder,
                    icon: const Icon(Icons.add_alarm_rounded, size: 17),
                    label: const Text('Add time'),
                  ),
                ],
              ),
              if (_reminders.isEmpty)
                const Text(
                  'No reminders yet.',
                  style: TextStyle(color: AppTheme.muted, fontSize: 11),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final minute in _reminders)
                      InputChip(
                        label: Text(pulseClockLabel(minute)),
                        onDeleted: () => setState(
                          () => _reminders = [..._reminders]..remove(minute),
                        ),
                        deleteIcon: const Icon(Icons.close_rounded, size: 15),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save goal')),
      ],
    );
  }
}

class _ProgressDialog extends StatefulWidget {
  const _ProgressDialog({required this.goal});

  final PulseGoal goal;

  @override
  State<_ProgressDialog> createState() => _ProgressDialogState();
}

class _ProgressDialogState extends State<_ProgressDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _number(widget.goal.current));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add(double amount) {
    final current = double.tryParse(_controller.text.trim()) ?? 0;
    final next = (current + amount).clamp(0, double.infinity).toDouble();
    _controller.text = _number(next);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text('Update ${widget.goal.title}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.goal.progressLabel,
            style: const TextStyle(color: AppTheme.muted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Current progress',
              suffixText: widget.goal.unit.trim().isEmpty
                  ? null
                  : widget.goal.unit.trim(),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            children: [
              ActionChip(label: const Text('+1'), onPressed: () => _add(1)),
              ActionChip(label: const Text('+5'), onPressed: () => _add(5)),
              ActionChip(label: const Text('+10'), onPressed: () => _add(10)),
              ActionChip(
                label: const Text('Mark complete'),
                onPressed: () {
                  _controller.text = _number(widget.goal.target);
                },
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final value = double.tryParse(_controller.text.trim());
            if (value == null || value < 0) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Enter zero or a larger number.')),
              );
              return;
            }
            Navigator.pop(context, value);
          },
          child: const Text('Save progress'),
        ),
      ],
    );
  }
}

String _number(double value) {
  if (value == value.roundToDouble()) return value.round().toString();
  return value.toStringAsFixed(1);
}

extension PulseColorText on PulseHabitFrequency {
  Color get color => switch (this) {
    PulseHabitFrequency.daily => _pulseViolet,
    PulseHabitFrequency.selectedDays => _pulseMint,
    PulseHabitFrequency.timesPerWeek => _pulseGold,
  };
}

extension PulseGoalColor on PulseGoal {
  Color get accent => complete ? _pulseMint : _pulseGold;
}

extension PulseHabitColor on PulseHabit {
  Color get accent => switch (frequency) {
    PulseHabitFrequency.daily => _pulseViolet,
    PulseHabitFrequency.selectedDays => _pulseMint,
    PulseHabitFrequency.timesPerWeek => _pulseGold,
  };
}

Color pulseStateColor(PulseLogState? state) => switch (state) {
  PulseLogState.done => _pulseMint,
  PulseLogState.partial => _pulseGold,
  PulseLogState.skipped => _pulseCoral,
  null => AppTheme.muted,
};
