import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/orbit_timer.dart';
import '../theme/timer_theme.dart';
import '../widgets/timer_visuals.dart';

class TimerQueueEditorScreen extends StatefulWidget {
  const TimerQueueEditorScreen({super.key, this.queue});

  final TimerQueue? queue;

  @override
  State<TimerQueueEditorScreen> createState() => _TimerQueueEditorScreenState();
}

class _TimerQueueEditorScreenState extends State<TimerQueueEditorScreen> {
  late final TextEditingController _name;
  late List<TimerStage> _stages;
  late bool _autoAdvance;
  late bool _favourite;

  @override
  void initState() {
    super.initState();
    final queue = widget.queue;
    _name = TextEditingController(text: queue?.name ?? '');
    _stages = List<TimerStage>.from(queue?.stages ?? const []);
    _autoAdvance = queue?.autoAdvance ?? true;
    _favourite = queue?.favourite ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final palette = TimerPalette.of(context);
    if (_name.text.trim().isEmpty) {
      _snack('Name this routine.', palette);
      return;
    }
    if (_stages.isEmpty) {
      _snack('Add at least one stage.', palette);
      return;
    }
    final queue = TimerQueue(
      id: widget.queue?.id ?? '',
      name: _name.text.trim(),
      stages: _stages,
      autoAdvance: _autoAdvance,
      favourite: _favourite,
      accent: widget.queue?.accent ?? const Color(0xFFFFC58C),
      createdAt: widget.queue?.createdAt ?? 0,
      updatedAt: widget.queue?.updatedAt ?? 0,
    );
    Navigator.of(context).pop(queue);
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
    final accent = widget.queue?.accent ?? palette.amber;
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
                        widget.queue == null ? 'New queue' : 'Edit queue',
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _save,
                      style: TextButton.styleFrom(foregroundColor: accent),
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 6, 22, 30),
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: palette.line),
                      ),
                      child: TextField(
                        controller: _name,
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Sunday Roast',
                          hintStyle: TextStyle(color: palette.muted),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 15,
                            vertical: 16,
                          ),
                        ),
                      ),
                    ),
                    TimerSectionLabel(
                      'Stages',
                      trailing: TextButton.icon(
                        onPressed: () => _editStage(null, -1),
                        icon: Icon(Icons.add_rounded, size: 16, color: accent),
                        label: Text(
                          'Add stage',
                          style: TextStyle(color: accent, fontSize: 11),
                        ),
                      ),
                    ),
                    if (_stages.isEmpty)
                      TimerSurface(
                        accent: accent,
                        child: Text(
                          'Add stages in the order they should run. '
                          'Each stage has its own duration and optional instructions.',
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 12,
                            height: 1.45,
                          ),
                        ),
                      )
                    else
                      for (var index = 0; index < _stages.length; index++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _stageCard(index, palette, accent),
                        ),
                    TimerSectionLabel('Progression'),
                    TimerSurface(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      child: Column(
                        children: [
                          SwitchListTile.adaptive(
                            value: _autoAdvance,
                            onChanged: (value) =>
                                setState(() => _autoAdvance = value),
                            activeThumbColor: accent,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Advance automatically',
                              style: TextStyle(
                                color: palette.ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              _autoAdvance
                                  ? 'The next stage starts as soon as the current one ends.'
                                  : 'Wait for you to confirm each stage.',
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 10.5,
                              ),
                            ),
                          ),
                          Divider(color: palette.line, height: 1),
                          SwitchListTile.adaptive(
                            value: _favourite,
                            onChanged: (value) =>
                                setState(() => _favourite = value),
                            activeThumbColor: accent,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Favourite routine',
                              style: TextStyle(
                                color: palette.ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              'Keep this queue near the top of the list.',
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 10.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: const Color(0xFF241A0F),
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: _save,
                        child: Text(
                          widget.queue == null ? 'Create queue' : 'Save queue',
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

  Widget _stageCard(int index, TimerPalette palette, Color accent) {
    final stage = _stages[index];
    return TimerSurface(
      accent: accent,
      padding: const EdgeInsets.fromLTRB(13, 11, 6, 11),
      onTap: () => _editStage(stage, index),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Text(
              '${index + 1}',
              style: TextStyle(
                color: accent,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  stage.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  [
                    formatDurationLabel(stage.seconds),
                    if (stage.instructions.isNotEmpty) stage.instructions,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.muted, fontSize: 10.5),
                ),
              ],
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _tinyIcon(
                palette,
                Icons.keyboard_arrow_up_rounded,
                index == 0
                    ? null
                    : () => setState(() {
                        final item = _stages.removeAt(index);
                        _stages.insert(index - 1, item);
                      }),
              ),
              _tinyIcon(
                palette,
                Icons.keyboard_arrow_down_rounded,
                index == _stages.length - 1
                    ? null
                    : () => setState(() {
                        final item = _stages.removeAt(index);
                        _stages.insert(index + 1, item);
                      }),
              ),
            ],
          ),
          IconButton(
            onPressed: () => setState(() => _stages.removeAt(index)),
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 18,
              color: palette.coral,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tinyIcon(TimerPalette palette, IconData icon, VoidCallback? onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Icon(
          icon,
          size: 18,
          color: onTap == null ? palette.line : palette.muted,
        ),
      ),
    );
  }

  Future<void> _editStage(TimerStage? stage, int index) async {
    final palette = TimerPalette.of(context);
    final nameController = TextEditingController(text: stage?.name ?? '');
    final minutesController = TextEditingController(
      text: stage == null ? '5' : (stage.seconds ~/ 60).toString(),
    );
    final secondsController = TextEditingController(
      text: stage == null ? '0' : (stage.seconds % 60).toString(),
    );
    final instructionsController = TextEditingController(
      text: stage?.instructions ?? '',
    );
    final result = await showDialog<TimerStage>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text(
          stage == null ? 'Add stage' : 'Edit stage',
          style: TextStyle(color: palette.ink, fontSize: 17),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                autofocus: stage == null,
                style: TextStyle(color: palette.ink),
                decoration: InputDecoration(
                  labelText: 'Stage name',
                  labelStyle: TextStyle(color: palette.muted),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: minutesController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(3),
                      ],
                      style: TextStyle(color: palette.ink),
                      decoration: InputDecoration(
                        labelText: 'Minutes',
                        labelStyle: TextStyle(color: palette.muted),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: secondsController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(2),
                      ],
                      style: TextStyle(color: palette.ink),
                      decoration: InputDecoration(
                        labelText: 'Seconds',
                        labelStyle: TextStyle(color: palette.muted),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: instructionsController,
                maxLines: 2,
                style: TextStyle(color: palette.ink),
                decoration: InputDecoration(
                  labelText: 'Instructions (optional)',
                  labelStyle: TextStyle(color: palette.muted),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: TextStyle(color: palette.muted)),
          ),
          TextButton(
            onPressed: () {
              final name = nameController.text.trim();
              final minutes = int.tryParse(minutesController.text.trim()) ?? 0;
              final seconds = int.tryParse(secondsController.text.trim()) ?? 0;
              final total = minutes * 60 + seconds;
              if (name.isEmpty || total <= 0) return;
              Navigator.pop(
                context,
                TimerStage(
                  id: stage?.id ?? '',
                  name: name,
                  seconds: total,
                  instructions: instructionsController.text.trim(),
                ),
              );
            },
            child: Text('Save', style: TextStyle(color: palette.lavender)),
          ),
        ],
      ),
    );
    nameController.dispose();
    minutesController.dispose();
    secondsController.dispose();
    instructionsController.dispose();
    if (result == null || !mounted) return;
    setState(() {
      if (index < 0) {
        _stages = [..._stages, result];
      } else {
        _stages = [..._stages]..[index] = result;
      }
    });
  }
}
