import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/orbit_timer.dart';
import '../services/orbit_timer_service.dart';
import '../theme/timer_theme.dart';
import '../widgets/timer_visuals.dart';

class TimerPresetEditorScreen extends StatefulWidget {
  const TimerPresetEditorScreen({
    super.key,
    this.preset,
    required this.categories,
  });

  final TimerPreset? preset;
  final List<TimerCategory> categories;

  @override
  State<TimerPresetEditorScreen> createState() =>
      _TimerPresetEditorScreenState();
}

class _TimerPresetEditorScreenState extends State<TimerPresetEditorScreen> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _hours;
  late final TextEditingController _minutes;
  late final TextEditingController _seconds;
  late List<TimerCategory> _categories;
  late String _emoji;
  late Color _accent;
  late String _categoryId;
  late bool _favourite;
  late bool _sound;
  late bool _vibrate;

  @override
  void initState() {
    super.initState();
    final preset = widget.preset;
    final total = preset?.seconds ?? 300;
    _name = TextEditingController(text: preset?.name ?? '');
    _description = TextEditingController(text: preset?.description ?? '');
    _hours = TextEditingController(text: (total ~/ 3600).toString());
    _minutes = TextEditingController(text: ((total % 3600) ~/ 60).toString());
    _seconds = TextEditingController(text: (total % 60).toString());
    _categories = List<TimerCategory>.from(widget.categories);
    _emoji = preset?.emoji ?? '⏱';
    _accent = preset?.accent ?? const Color(0xFFC7B8FF);
    _categoryId =
        preset?.categoryId ??
        (_categories.isEmpty ? 'c_custom' : _categories.first.id);
    _favourite = preset?.favourite ?? false;
    _sound = preset?.sound ?? true;
    _vibrate = preset?.vibrate ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _hours.dispose();
    _minutes.dispose();
    _seconds.dispose();
    super.dispose();
  }

  int get _durationSeconds {
    final hours = int.tryParse(_hours.text.trim()) ?? 0;
    final minutes = int.tryParse(_minutes.text.trim()) ?? 0;
    final seconds = int.tryParse(_seconds.text.trim()) ?? 0;
    return hours * 3600 + minutes * 60 + seconds;
  }

  void _save() {
    final palette = TimerPalette.of(context);
    if (_name.text.trim().isEmpty) {
      _snack('Give the timer a name.', palette);
      return;
    }
    if (_durationSeconds <= 0) {
      _snack('Set a duration longer than zero.', palette);
      return;
    }
    final preset = TimerPreset(
      id: widget.preset?.id ?? '',
      name: _name.text.trim(),
      seconds: _durationSeconds,
      description: _description.text.trim(),
      emoji: _emoji,
      categoryId: _categoryId,
      accent: _accent,
      favourite: _favourite,
      sound: _sound,
      vibrate: _vibrate,
      createdAt: widget.preset?.createdAt ?? 0,
      updatedAt: widget.preset?.updatedAt ?? 0,
    );
    Navigator.of(context).pop(preset);
  }

  void _snack(String message, TimerPalette palette) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: palette.raised,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = TimerPalette.of(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      body: TimerBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 16, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: palette.ink),
                    ),
                    Expanded(
                      child: Text(
                        widget.preset == null
                            ? 'New timer preset'
                            : 'Edit preset',
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _save,
                      style: TextButton.styleFrom(
                        foregroundColor: palette.lavender,
                      ),
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 6, 22, 30),
                  children: [
                    TimerSurface(
                      accent: _accent,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'DURATION',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.5,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              _durationField(palette, _hours, 'HH'),
                              _colon(palette),
                              _durationField(palette, _minutes, 'MM'),
                              _colon(palette),
                              _durationField(palette, _seconds, 'SS'),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            formatDurationLabel(_durationSeconds),
                            style: TextStyle(
                              color: _accent,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TimerSectionLabel('Details'),
                    _labeledField(
                      palette,
                      'Name',
                      _name,
                      hint: 'Soft Boiled Eggs',
                    ),
                    const SizedBox(height: 10),
                    _labeledField(
                      palette,
                      'Instructions',
                      _description,
                      hint: 'What should happen when this timer ends?',
                      maxLines: 3,
                    ),
                    TimerSectionLabel('Icon'),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final emoji in timerEmojiChoices)
                          GestureDetector(
                            onTap: () => setState(() => _emoji = emoji),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              width: 44,
                              height: 44,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _emoji == emoji
                                    ? _accent.withValues(alpha: 0.2)
                                    : palette.surface,
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(
                                  color: _emoji == emoji
                                      ? _accent
                                      : palette.line,
                                ),
                              ),
                              child: Text(
                                emoji,
                                style: const TextStyle(fontSize: 20),
                              ),
                            ),
                          ),
                      ],
                    ),
                    TimerSectionLabel('Accent'),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final color in timerAccentChoices)
                          GestureDetector(
                            onTap: () => setState(() => _accent = color),
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _accent == color
                                      ? palette.ink
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    TimerSectionLabel(
                      'Category',
                      trailing: TextButton.icon(
                        onPressed: () => _addCategory(palette),
                        icon: Icon(
                          Icons.add_rounded,
                          size: 15,
                          color: palette.lavender,
                        ),
                        label: Text(
                          'New',
                          style: TextStyle(
                            color: palette.lavender,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final category in _categories)
                          TimerPill(
                            label: category.name,
                            color: category.accent,
                            selected: _categoryId == category.id,
                            onTap: () =>
                                setState(() => _categoryId = category.id),
                          ),
                      ],
                    ),
                    TimerSectionLabel('Behaviour'),
                    TimerSurface(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      child: Column(
                        children: [
                          _switchRow(
                            palette,
                            'Favourite',
                            'Pin to widget shelves and the top of your list.',
                            _favourite,
                            (value) => setState(() => _favourite = value),
                          ),
                          Divider(color: palette.line, height: 1),
                          _switchRow(
                            palette,
                            'Completion sound',
                            'Play the alert tone when this timer ends.',
                            _sound,
                            (value) => setState(() => _sound = value),
                          ),
                          Divider(color: palette.line, height: 1),
                          _switchRow(
                            palette,
                            'Vibration',
                            'Use haptics when the timer completes.',
                            _vibrate,
                            (value) => setState(() => _vibrate = value),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: _accent,
                          foregroundColor: const Color(0xFF12131F),
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: _save,
                        child: Text(
                          widget.preset == null
                              ? 'Create preset'
                              : 'Save changes',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _durationField(
    TimerPalette palette,
    TextEditingController controller,
    String label,
  ) {
    return Expanded(
      child: Column(
        children: [
          Container(
            decoration: BoxDecoration(
              color: palette.dark ? palette.canvas : palette.raised,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: palette.line),
            ),
            child: TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              onChanged: (_) => setState(() {}),
              style: TextStyle(
                color: palette.ink,
                fontSize: 24,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: palette.muted,
              fontSize: 8.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _colon(TimerPalette palette) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text(
        ':',
        style: TextStyle(
          color: palette.muted,
          fontSize: 20,
          fontWeight: FontWeight.w300,
        ),
      ),
    );
  }

  Widget _labeledField(
    TimerPalette palette,
    String label,
    TextEditingController controller, {
    String? hint,
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.muted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        Container(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: palette.line),
          ),
          child: TextField(
            controller: controller,
            maxLines: maxLines,
            style: TextStyle(color: palette.ink, fontSize: 13.5),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(color: palette.muted, fontSize: 13),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 13,
                vertical: 12,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _switchRow(
    TimerPalette palette,
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return SwitchListTile.adaptive(
      value: value,
      onChanged: onChanged,
      contentPadding: EdgeInsets.zero,
      activeThumbColor: _accent,
      title: Text(
        title,
        style: TextStyle(
          color: palette.ink,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: palette.muted, fontSize: 10.5),
      ),
    );
  }

  Future<void> _addCategory(TimerPalette palette) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text(
          'New category',
          style: TextStyle(color: palette.ink, fontSize: 17),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: TextStyle(color: palette.ink),
          decoration: InputDecoration(
            hintText: 'Sunday kitchen',
            hintStyle: TextStyle(color: palette.muted),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: TextStyle(color: palette.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text('Create', style: TextStyle(color: palette.lavender)),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    final saved = await OrbitTimerService.saveCategory(
      TimerCategory(id: '', name: name, accent: _accent),
    );
    if (saved == null || !mounted) return;
    setState(() {
      _categories = [..._categories, saved];
      _categoryId = saved.id;
    });
  }
}
