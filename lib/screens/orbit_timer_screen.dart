import 'dart:async';

import 'package:flutter/material.dart';

import '../models/orbit_timer.dart';
import '../services/orbit_timer_service.dart';
import '../theme/timer_theme.dart';
import '../widgets/timer_visuals.dart';
import 'timer_preset_editor_screen.dart';
import 'timer_queue_editor_screen.dart';
import 'timer_session_screen.dart';

class OrbitTimerScreen extends StatefulWidget {
  const OrbitTimerScreen({
    super.key,
    this.initialSessionId,
    this.initialTab = 0,
  });

  final String? initialSessionId;
  final int initialTab;

  @override
  State<OrbitTimerScreen> createState() => _OrbitTimerScreenState();
}

class _OrbitTimerScreenState extends State<OrbitTimerScreen> {
  TimerState _state = TimerState.empty;
  bool _loading = true;
  late int _tab;
  DateTime _now = DateTime.now();
  Timer? _ticker;
  StreamSubscription<void>? _changes;
  final _searchController = TextEditingController();
  String? _categoryFilter;
  bool _favouritesOnly = false;
  bool _openedInitial = false;
  TimerAlarmSound? _alarmSound;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 3);
    _load();
    _loadAlarmSound();
    _changes = OrbitTimerService.changes.listen((_) => _load());
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
    });
  }

  Future<void> _loadAlarmSound() async {
    final sound = await OrbitTimerService.alarmSound();
    if (!mounted) return;
    setState(() => _alarmSound = sound);
  }

  Future<void> _chooseAlarmSound() async {
    try {
      final sound = await OrbitTimerService.pickAlarmSound();
      if (sound == null || !mounted) return;
      setState(() => _alarmSound = sound);
      _notify(
        sound.silent
            ? 'Timer alarms are now silent.'
            : 'Timer alarm set to ${sound.label}.',
      );
    } on TimerAlarmSoundException catch (error) {
      _notify(error.message);
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _changes?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final state = await OrbitTimerService.load();
    if (!mounted) return;
    setState(() {
      _state = state;
      _loading = false;
    });
    final initial = widget.initialSessionId;
    if (!_openedInitial && initial != null && state.session(initial) != null) {
      _openedInitial = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openSession(initial);
      });
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    await action();
    await _load();
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: TimerPalette.of(context).raised,
      ),
    );
  }

  void _openSession(String sessionId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TimerSessionScreen(sessionId: sessionId),
      ),
    );
  }

  Future<void> _startPreset(TimerPreset preset) async {
    final notifications = await OrbitTimerService.ensureNotifications();
    if (!mounted) return;
    final session = await OrbitTimerService.startPreset(preset.id);
    await _load();
    if (!mounted) return;
    if (session == null) {
      _notify('Could not start ${preset.name}.');
      return;
    }
    if (!notifications) {
      _notify('Timer started. Allow notifications to see ongoing controls.');
    }
    setState(() => _tab = 0);
    _openSession(session.id);
  }

  Future<void> _startQueue(TimerQueue queue) async {
    final notifications = await OrbitTimerService.ensureNotifications();
    if (!mounted) return;
    final session = await OrbitTimerService.startQueue(queue.id);
    await _load();
    if (!mounted) return;
    if (session == null) {
      _notify('Add at least one stage to this queue first.');
      return;
    }
    if (!notifications) {
      _notify('Timer started. Allow notifications to see ongoing controls.');
    }
    setState(() => _tab = 0);
    _openSession(session.id);
  }

  @override
  Widget build(BuildContext context) {
    final palette = TimerPalette.of(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      body: TimerBackdrop(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _header(palette),
              Expanded(
                child: _loading
                    ? Center(
                        child: CircularProgressIndicator(
                          color: palette.lavender,
                        ),
                      )
                    : AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: KeyedSubtree(
                          key: ValueKey(_tab),
                          child: _tabBody(palette),
                        ),
                      ),
              ),
              _navBar(palette),
            ],
          ),
        ),
      ),
    );
  }

  // --- chrome --------------------------------------------------------------

  Widget _header(TimerPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 16, 14, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MIDNIGHT STUDIO',
                  style: TextStyle(
                    color: palette.lavender,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Tempo',
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 29,
                    height: 1.0,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.0,
                  ),
                ),
              ],
            ),
          ),
          _headerButton(palette, Icons.notifications_none_rounded, () async {
            final allowed = await OrbitTimerService.ensureNotifications();
            _notify(
              allowed
                  ? 'Timer notifications are enabled.'
                  : 'Notifications remain blocked in system settings.',
            );
          }),
          const SizedBox(width: 6),
          PopupMenuButton<String>(
            tooltip: 'Timer settings',
            color: palette.raised,
            icon: Icon(Icons.more_horiz_rounded, color: palette.muted),
            onSelected: (value) async {
              if (value == 'exact') {
                final can = await OrbitTimerService.ensureExactAlarms();
                _notify(
                  can
                      ? 'Exact completion alarms are allowed.'
                      : 'Enable exact alarms for on-time alerts.',
                );
              } else if (value == 'notifications') {
                final allowed = await OrbitTimerService.ensureNotifications();
                _notify(
                  allowed ? 'Notifications enabled.' : 'Notifications blocked.',
                );
              } else if (value == 'alarm') {
                await _chooseAlarmSound();
              } else {
                await _load();
                _notify('Timer state refreshed.');
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'refresh',
                child: Text('Refresh timer state'),
              ),
              const PopupMenuItem(
                value: 'notifications',
                child: Text('Notification access'),
              ),
              const PopupMenuItem(
                value: 'exact',
                child: Text('Exact alarm access'),
              ),
              PopupMenuItem(
                value: 'alarm',
                child: Text(
                  'Alarm sound · ${_alarmSound?.label ?? 'System alarm'}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _headerButton(
    TimerPalette palette,
    IconData icon,
    VoidCallback onTap,
  ) {
    return Material(
      color: palette.dark ? palette.raised : palette.surface,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, size: 20, color: palette.muted),
        ),
      ),
    );
  }

  Widget _navBar(TimerPalette palette) {
    const items = [
      (Icons.timer_outlined, Icons.timer_rounded, 'Timers'),
      (Icons.grid_view_outlined, Icons.grid_view_rounded, 'Presets'),
      (
        Icons.format_list_numbered_outlined,
        Icons.format_list_numbered_rounded,
        'Queues',
      ),
      (Icons.history_outlined, Icons.history_rounded, 'History'),
    ];
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: palette.dark ? palette.surface : palette.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: palette.line),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.dark ? 0.32 : 0.08),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          for (var index = 0; index < items.length; index++)
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _tab = index),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: _tab == index
                        ? palette.lavender.withValues(alpha: 0.16)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _tab == index ? items[index].$2 : items[index].$1,
                        size: 20,
                        color: _tab == index ? palette.lavender : palette.muted,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        items[index].$3,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                          color: _tab == index
                              ? palette.lavender
                              : palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tabBody(TimerPalette palette) {
    switch (_tab) {
      case 0:
        return _timersTab(palette);
      case 1:
        return _presetsTab(palette);
      case 2:
        return _queuesTab(palette);
      default:
        return _historyTab(palette);
    }
  }

  // --- timers --------------------------------------------------------------

  Widget _timersTab(TimerPalette palette) {
    final active = _state.active.toList()
      ..sort((a, b) {
        if (a.isRunning != b.isRunning) return a.isRunning ? -1 : 1;
        return b.startedAtWall.compareTo(a.startedAtWall);
      });
    final finished =
        _state.finished.where((session) => session.isCompleted).toList()
          ..sort((a, b) => b.completedAtWall.compareTo(a.completedAtWall));
    final columns = MediaQuery.sizeOf(context).width >= 760 ? 2 : 1;
    final width =
        (MediaQuery.sizeOf(context).width - 44 - (columns - 1) * 12) / columns;

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 20),
      children: [
        Row(
          children: [
            Text(
              active.isEmpty
                  ? 'Nothing counting down'
                  : '${active.length} in motion',
              style: TextStyle(
                color: palette.ink,
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
            const Spacer(),
            TimerPill(
              label: active.isEmpty
                  ? 'IDLE'
                  : '${_state.sessions.length} SESSIONS',
              color: active.isEmpty ? palette.muted : palette.mint,
              filled: true,
            ),
          ],
        ),
        if (active.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: _emptyTimers(palette),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final session in active)
                  SizedBox(width: width, child: _sessionCard(session, palette)),
              ],
            ),
          ),
        if (finished.isNotEmpty) ...[
          TimerSectionLabel('Recently finished'),
          for (final session in finished.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: _finishedCard(session, palette),
            ),
        ],
      ],
    );
  }

  Widget _emptyTimers(TimerPalette palette) {
    return TimerSurface(
      accent: palette.lavender,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  palette.lavender.withValues(alpha: 0.28),
                  palette.lavender.withValues(alpha: 0.02),
                ],
              ),
            ),
            child: Icon(
              Icons.hourglass_empty_rounded,
              color: palette.lavender,
              size: 28,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Give the next moment a shape.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: palette.ink,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Start a saved preset or run a full routine. '
            'Every session runs independently, even from the same preset.',
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.muted, fontSize: 12, height: 1.45),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _primaryButton(
                  palette,
                  'Start a preset',
                  Icons.play_arrow_rounded,
                  () => setState(() => _tab = 1),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _outlineButton(
                  palette,
                  'Open queues',
                  () => setState(() => _tab = 2),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sessionCard(TimerSession session, TimerPalette palette) {
    final remaining = session.displayRemaining(_now);
    final progress = session.displayProgress(_now);
    final active = session.isRunning;
    return TimerSurface(
      accent: session.accent,
      onTap: () => _openSession(session.id),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: session.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Text(
                  session.emoji,
                  style: const TextStyle(fontSize: 18),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: active ? palette.mint : palette.amber,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          active ? 'RUNNING' : 'PAUSED',
                          style: TextStyle(
                            color: active ? palette.mint : palette.amber,
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          ),
                        ),
                        if (session.isQueue) ...[
                          Text(
                            ' · ${session.queueName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TimerRing(
                progress: progress,
                color: session.accent,
                trackColor: palette.line,
                size: 74,
                stroke: 5,
                segments: 40,
                child: Text(
                  formatTimerClock(remaining),
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: remaining >= 3600 ? 12 : 15,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _miniAction(
                palette,
                active ? Icons.pause_rounded : Icons.play_arrow_rounded,
                active ? 'Pause' : 'Resume',
                () => _act(
                  () => active
                      ? OrbitTimerService.pause(session.id)
                      : OrbitTimerService.resume(session.id),
                ),
                session.accent,
              ),
              _miniAction(
                palette,
                Icons.remove_rounded,
                '1 min',
                () => _act(() => OrbitTimerService.adjust(session.id, -60)),
              ),
              _miniAction(
                palette,
                Icons.add_rounded,
                '5 min',
                () => _act(() => OrbitTimerService.adjust(session.id, 300)),
                session.accent,
              ),
              const Spacer(),
              _miniAction(
                palette,
                Icons.stop_rounded,
                'Stop',
                () => _act(() => OrbitTimerService.stop(session.id)),
                palette.coral,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _finishedCard(TimerSession session, TimerPalette palette) {
    return TimerSurface(
      accent: palette.mint,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.mint.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Text('✓', style: TextStyle(color: Color(0xFF80E4D6))),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Finished · ${formatDurationLabel(session.configuredSeconds)}',
                  style: TextStyle(color: palette.muted, fontSize: 10.5),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _act(() => OrbitTimerService.restart(session.id)),
            child: const Text('Restart'),
          ),
          IconButton(
            tooltip: 'Dismiss',
            onPressed: () => _act(() => OrbitTimerService.dismiss(session.id)),
            icon: Icon(Icons.close_rounded, size: 18, color: palette.muted),
          ),
        ],
      ),
    );
  }

  // --- presets -------------------------------------------------------------

  List<TimerPreset> get _filteredPresets {
    final query = _searchController.text.trim().toLowerCase();
    var items = _state.presets.where((preset) {
      if (_favouritesOnly && !preset.favourite) return false;
      if (_categoryFilter != null && preset.categoryId != _categoryFilter) {
        return false;
      }
      if (query.isEmpty) return true;
      return preset.name.toLowerCase().contains(query) ||
          preset.description.toLowerCase().contains(query);
    }).toList();
    items.sort((a, b) {
      if (a.favourite != b.favourite) return a.favourite ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return items;
  }

  Widget _presetsTab(TimerPalette palette) {
    final presets = _filteredPresets;
    final categories = <String>[
      for (final category in _state.categories)
        if (presets.any((preset) => preset.categoryId == category.id))
          category.id,
    ];
    final loose = presets
        .where(
          (preset) => !_state.categories.any((c) => c.id == preset.categoryId),
        )
        .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
          child: Row(
            children: [
              Expanded(child: _searchField(palette)),
              const SizedBox(width: 9),
              _squareButton(
                palette,
                Icons.add_rounded,
                () => _openPresetEditor(null),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 6),
            children: [
              TimerPill(
                label: 'Favourites',
                icon: Icons.star_rounded,
                color: palette.amber,
                selected: _favouritesOnly,
                onTap: () => setState(() => _favouritesOnly = !_favouritesOnly),
              ),
              const SizedBox(width: 7),
              TimerPill(
                label: 'All',
                selected: _categoryFilter == null,
                onTap: () => setState(() => _categoryFilter = null),
              ),
              const SizedBox(width: 7),
              for (final category in _state.categories) ...[
                TimerPill(
                  label: category.name,
                  color: category.accent,
                  selected: _categoryFilter == category.id,
                  onTap: () => setState(
                    () => _categoryFilter = _categoryFilter == category.id
                        ? null
                        : category.id,
                  ),
                ),
                const SizedBox(width: 7),
              ],
            ],
          ),
        ),
        Expanded(
          child: presets.isEmpty
              ? _emptyPresets(palette)
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 960
                        ? 3
                        : constraints.maxWidth >= 640
                        ? 2
                        : 1;
                    final cardWidth =
                        (constraints.maxWidth - 44 - (columns - 1) * 12) /
                        columns;
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
                      children: [
                        for (final categoryId in categories) ...[
                          TimerSectionLabel(
                            _state.category(categoryId)?.name ?? 'Timers',
                            trailing: Text(
                              '${presets.where((p) => p.categoryId == categoryId).length}',
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 10,
                              ),
                            ),
                          ),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              for (final preset in presets.where(
                                (p) => p.categoryId == categoryId,
                              ))
                                SizedBox(
                                  width: cardWidth,
                                  child: _presetCard(preset, palette),
                                ),
                            ],
                          ),
                        ],
                        if (loose.isNotEmpty) ...[
                          TimerSectionLabel('Other'),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              for (final preset in loose)
                                SizedBox(
                                  width: cardWidth,
                                  child: _presetCard(preset, palette),
                                ),
                            ],
                          ),
                        ],
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _emptyPresets(TimerPalette palette) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.timer_outlined, size: 44, color: palette.lavender),
            const SizedBox(height: 12),
            Text(
              'No presets match.',
              style: TextStyle(
                color: palette.ink,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              'Clear the filters or create a new reusable timer.',
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
            const SizedBox(height: 16),
            _primaryButton(
              palette,
              'New preset',
              Icons.add_rounded,
              () => _openPresetEditor(null),
            ),
          ],
        ),
      ),
    );
  }

  Widget _presetCard(TimerPreset preset, TimerPalette palette) {
    final category = _state.category(preset.categoryId);
    return TimerSurface(
      accent: preset.accent,
      padding: const EdgeInsets.fromLTRB(13, 12, 8, 12),
      onTap: () => _startPreset(preset),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: preset.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(preset.emoji, style: const TextStyle(fontSize: 19)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  preset.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${formatDurationLabel(preset.seconds)}'
                  '${category != null ? ' · ${category.name}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.muted, fontSize: 10.5),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: preset.favourite ? 'Unfavourite' : 'Favourite',
            onPressed: () async {
              await OrbitTimerService.savePreset(
                preset.copyWith(favourite: !preset.favourite),
              );
              await _load();
            },
            icon: Icon(
              preset.favourite ? Icons.star_rounded : Icons.star_border_rounded,
              size: 19,
              color: preset.favourite ? palette.amber : palette.muted,
            ),
          ),
          PopupMenuButton<String>(
            color: palette.raised,
            icon: Icon(Icons.more_vert_rounded, size: 18, color: palette.muted),
            onSelected: (value) => _presetMenu(value, preset),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'start', child: Text('Start now')),
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _presetMenu(String value, TimerPreset preset) async {
    switch (value) {
      case 'start':
        await _startPreset(preset);
      case 'edit':
        await _openPresetEditor(preset);
      case 'duplicate':
        await OrbitTimerService.duplicatePreset(preset.id);
        await _load();
      case 'delete':
        final confirmed = await _confirm(
          'Delete ${preset.name}?',
          'Running sessions created from this preset keep their own copy.',
        );
        if (confirmed) {
          await OrbitTimerService.deletePreset(preset.id);
          await _load();
        }
    }
  }

  Future<void> _openPresetEditor(TimerPreset? preset) async {
    final saved = await Navigator.of(context).push<TimerPreset>(
      MaterialPageRoute<TimerPreset>(
        builder: (_) => TimerPresetEditorScreen(
          preset: preset,
          categories: _state.categories,
        ),
      ),
    );
    if (saved != null) {
      await OrbitTimerService.savePreset(saved);
      await _load();
    }
  }

  // --- queues --------------------------------------------------------------

  Widget _queuesTab(TimerPalette palette) {
    final queues = _state.queues;
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Sequential routines',
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            _squareButton(
              palette,
              Icons.add_rounded,
              () => _openQueueEditor(null),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Stages run in order. Choose automatic progression or confirm each step.',
          style: TextStyle(color: palette.muted, fontSize: 11.5, height: 1.4),
        ),
        if (queues.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 22),
            child: TimerSurface(
              accent: palette.amber,
              child: Column(
                children: [
                  Icon(
                    Icons.format_list_numbered_rounded,
                    color: palette.amber,
                    size: 34,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'No routines yet',
                    style: TextStyle(
                      color: palette.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Build a sequence like preheat, cook, rest.',
                    style: TextStyle(color: palette.muted, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 760 ? 2 : 1;
              final width =
                  (constraints.maxWidth - (columns - 1) * 12) / columns;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final queue in queues)
                    SizedBox(width: width, child: _queueCard(queue, palette)),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _queueCard(TimerQueue queue, TimerPalette palette) {
    return TimerSurface(
      accent: queue.accent,
      padding: const EdgeInsets.fromLTRB(14, 14, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: queue.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(Icons.route_rounded, color: queue.accent, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      queue.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${queue.stages.length} stages · ${formatDurationLabel(queue.totalSeconds)}',
                      style: TextStyle(color: palette.muted, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                color: palette.raised,
                icon: Icon(
                  Icons.more_vert_rounded,
                  size: 18,
                  color: palette.muted,
                ),
                onSelected: (value) async {
                  if (value == 'edit') {
                    await _openQueueEditor(queue);
                  } else if (value == 'duplicate') {
                    await OrbitTimerService.duplicateQueue(queue.id);
                    await _load();
                  } else if (value == 'delete') {
                    final confirmed = await _confirm(
                      'Delete ${queue.name}?',
                      'Active stage sessions are not affected.',
                    );
                    if (confirmed) {
                      await OrbitTimerService.deleteQueue(queue.id);
                      await _load();
                    }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var index = 0; index < queue.stages.length && index < 4; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Text(
                    '${index + 1}',
                    style: TextStyle(
                      color: queue.accent,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      queue.stages[index].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.ink, fontSize: 11.5),
                    ),
                  ),
                  Text(
                    formatTimerClock(queue.stages[index].seconds),
                    style: TextStyle(
                      color: palette.muted,
                      fontSize: 10.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              TimerPill(
                label: queue.autoAdvance ? 'AUTO' : 'MANUAL',
                color: queue.autoAdvance ? palette.mint : palette.amber,
                filled: true,
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _startQueue(queue),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Start'),
                style: TextButton.styleFrom(foregroundColor: queue.accent),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openQueueEditor(TimerQueue? queue) async {
    final saved = await Navigator.of(context).push<TimerQueue>(
      MaterialPageRoute<TimerQueue>(
        builder: (_) => TimerQueueEditorScreen(queue: queue),
      ),
    );
    if (saved != null) {
      await OrbitTimerService.saveQueue(saved);
      await _load();
    }
  }

  // --- history -------------------------------------------------------------

  Widget _historyTab(TimerPalette palette) {
    final history = _state.history;
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 24),
      children: [
        Row(
          children: [
            Text(
              'Recent sessions',
              style: TextStyle(
                color: palette.ink,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            if (history.isNotEmpty)
              TextButton(
                onPressed: () async {
                  final confirmed = await _confirm(
                    'Clear timer history?',
                    'Presets, queues and running sessions stay untouched.',
                  );
                  if (confirmed) {
                    await OrbitTimerService.clearHistory();
                    await _load();
                  }
                },
                child: const Text('Clear'),
              ),
          ],
        ),
        const SizedBox(height: 4),
        if (history.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 22),
            child: TimerSurface(
              accent: palette.mint,
              child: Column(
                children: [
                  Icon(Icons.history_rounded, color: palette.mint, size: 34),
                  const SizedBox(height: 10),
                  Text(
                    'History appears here',
                    style: TextStyle(
                      color: palette.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Completed and stopped sessions are archived automatically.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: palette.muted, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          )
        else
          for (final entry in history)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: _historyCard(entry, palette),
            ),
      ],
    );
  }

  Widget _historyCard(TimerHistoryEntry entry, TimerPalette palette) {
    final completed = entry.status == 'COMPLETED';
    final color = completed ? palette.mint : palette.coral;
    return TimerSurface(
      accent: color,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(entry.emoji, style: const TextStyle(fontSize: 17)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${completed ? 'Completed' : entry.status.toLowerCase()} · '
                  '${formatDurationLabel(entry.configuredSeconds)} · '
                  '${_relativeTime(entry.endedAtWall)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.muted, fontSize: 10.5),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            color: palette.raised,
            icon: Icon(Icons.more_vert_rounded, size: 18, color: palette.muted),
            onSelected: (value) async {
              if (value == 'repeat') {
                final preset = _state.preset(entry.presetId);
                if (preset != null) {
                  await _startPreset(preset);
                } else {
                  final created = await OrbitTimerService.savePreset(
                    TimerPreset(
                      id: '',
                      name: entry.name,
                      seconds: entry.configuredSeconds,
                      description: entry.instructions,
                      emoji: entry.emoji,
                      accent: entry.accent,
                      sound: entry.sound,
                      vibrate: entry.vibrate,
                    ),
                  );
                  if (created != null) await _startPreset(created);
                }
              } else if (value == 'save') {
                await OrbitTimerService.savePreset(
                  TimerPreset(
                    id: '',
                    name: entry.name,
                    seconds: entry.configuredSeconds,
                    description: entry.instructions,
                    emoji: entry.emoji,
                    accent: entry.accent,
                    sound: entry.sound,
                    vibrate: entry.vibrate,
                  ),
                );
                await _load();
                _notify('Saved as a new preset.');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'repeat', child: Text('Repeat')),
              PopupMenuItem(value: 'save', child: Text('Save as preset')),
            ],
          ),
        ],
      ),
    );
  }

  String _relativeTime(int millis) {
    if (millis <= 0) return 'just now';
    final delta = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(millis),
    );
    if (delta.inMinutes < 1) return 'just now';
    if (delta.inMinutes < 60) return '${delta.inMinutes} min ago';
    if (delta.inHours < 24) return '${delta.inHours} h ago';
    final date = DateTime.fromMillisecondsSinceEpoch(millis);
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

  // --- shared widgets ------------------------------------------------------

  Widget _searchField(TimerPalette palette) {
    return Container(
      decoration: BoxDecoration(
        color: palette.dark ? palette.surface : palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.line),
      ),
      child: TextField(
        controller: _searchController,
        onChanged: (_) => setState(() {}),
        style: TextStyle(color: palette.ink, fontSize: 13),
        decoration: InputDecoration(
          hintText: 'Search presets',
          hintStyle: TextStyle(color: palette.muted, fontSize: 13),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 19,
            color: palette.muted,
          ),
          suffixIcon: _searchController.text.isEmpty
              ? null
              : IconButton(
                  onPressed: () {
                    _searchController.clear();
                    setState(() {});
                  },
                  icon: Icon(
                    Icons.close_rounded,
                    size: 17,
                    color: palette.muted,
                  ),
                ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }

  Widget _squareButton(
    TimerPalette palette,
    IconData icon,
    VoidCallback onTap,
  ) {
    return Material(
      color: palette.lavender.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Icon(icon, size: 20, color: palette.lavender),
        ),
      ),
    );
  }

  Widget _primaryButton(
    TimerPalette palette,
    String label,
    IconData icon,
    VoidCallback onTap,
  ) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            gradient: LinearGradient(colors: [palette.lavender, palette.blue]),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: const Color(0xFF12131F)),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Color(0xFF12131F),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _outlineButton(
    TimerPalette palette,
    String label,
    VoidCallback onTap,
  ) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: palette.line),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: palette.ink,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniAction(
    TimerPalette palette,
    IconData icon,
    String label,
    VoidCallback onTap, [
    Color? color,
  ]) {
    final tint = color ?? palette.muted;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: tint.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: tint),
                const SizedBox(width: 3),
                Text(
                  label,
                  style: TextStyle(
                    color: tint,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<bool> _confirm(String title, String message) async {
    final palette = TimerPalette.of(context);
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text(title, style: TextStyle(color: palette.ink, fontSize: 17)),
        content: Text(
          message,
          style: TextStyle(color: palette.muted, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel', style: TextStyle(color: palette.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Confirm', style: TextStyle(color: palette.coral)),
          ),
        ],
      ),
    );
    return result ?? false;
  }
}
