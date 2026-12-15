import 'dart:async';

import 'package:flutter/material.dart';

import '../models/orbit_timer.dart';
import '../services/orbit_timer_service.dart';
import '../theme/timer_theme.dart';
import '../widgets/timer_visuals.dart';

class TimerSessionScreen extends StatefulWidget {
  const TimerSessionScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  State<TimerSessionScreen> createState() => _TimerSessionScreenState();
}

class _TimerSessionScreenState extends State<TimerSessionScreen> {
  TimerState _state = TimerState.empty;
  DateTime _now = DateTime.now();
  Timer? _ticker;
  StreamSubscription<void>? _changes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    _changes = OrbitTimerService.changes.listen((_) => _load());
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _changes?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final state = await OrbitTimerService.load();
    if (!mounted) return;
    setState(() {
      _state = state;
      _loading = false;
    });
  }

  Future<void> _act(Future<void> Function() action) async {
    await action();
    await _load();
  }

  TimerSession? get _session => _state.session(widget.sessionId);

  TimerSession? get _currentQueueStage {
    final session = _session;
    if (session == null || session.queueId.isEmpty) return null;
    final candidates =
        _state.sessions
            .where((item) => item.queueId == session.queueId && item.isActive)
            .toList()
          ..sort((a, b) => b.startedAtWall.compareTo(a.startedAtWall));
    return candidates.isEmpty ? null : candidates.first;
  }

  @override
  Widget build(BuildContext context) {
    final palette = TimerPalette.of(context);
    final session = _session;
    if (_loading && session == null) {
      return Scaffold(
        backgroundColor: palette.canvas,
        body: Center(child: CircularProgressIndicator(color: palette.lavender)),
      );
    }
    if (session == null) {
      return Scaffold(
        backgroundColor: palette.canvas,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          foregroundColor: palette.ink,
        ),
        body: TimerBackdrop(
          child: Center(
            child: Text(
              'This session is no longer available.',
              style: TextStyle(color: palette.muted),
            ),
          ),
        ),
      );
    }
    final remaining = session.displayRemaining(_now);
    final progress = session.displayProgress(_now);
    final category = _state.category(session.categoryId);

    return Scaffold(
      backgroundColor: palette.canvas,
      body: TimerBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              _topBar(palette, session),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 6, 24, 28),
                  children: [
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 18),
                        child: TimerRing(
                          progress: progress,
                          color: session.accent,
                          trackColor: palette.line,
                          size: 260,
                          stroke: 9,
                          segments: 72,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                formatTimerClock(remaining),
                                style: TextStyle(
                                  color: palette.ink,
                                  fontSize: remaining >= 3600 ? 44 : 52,
                                  height: 1.0,
                                  fontWeight: FontWeight.w300,
                                  letterSpacing: -2,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _stateLabel(session),
                                style: TextStyle(
                                  color: session.accent,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 2.0,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: Text(
                        session.name,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Center(
                      child: Text(
                        [
                          if (category != null) category.name,
                          if (session.isQueue) session.queueName,
                          formatDurationLabel(session.configuredSeconds),
                        ].join(' · '),
                        style: TextStyle(color: palette.muted, fontSize: 11.5),
                      ),
                    ),
                    if (session.instructions.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: TimerSurface(
                          accent: session.accent,
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.notes_rounded,
                                size: 16,
                                color: session.accent,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  session.instructions,
                                  style: TextStyle(
                                    color: palette.muted,
                                    fontSize: 12,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (session.isQueue) _queueStrip(session, palette),
                    const SizedBox(height: 18),
                    _adjustRow(session, palette),
                    const SizedBox(height: 12),
                    _controls(session, palette),
                    if (session.isCompleted || session.isStopped) ...[
                      const SizedBox(height: 14),
                      TimerSurface(
                        accent: session.isCompleted
                            ? palette.mint
                            : palette.coral,
                        child: Row(
                          children: [
                            Icon(
                              session.isCompleted
                                  ? Icons.check_circle_rounded
                                  : Icons.stop_circle_rounded,
                              color: session.isCompleted
                                  ? palette.mint
                                  : palette.coral,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                session.isCompleted
                                    ? 'Session complete and saved to history.'
                                    : 'Session stopped and saved to history.',
                                style: TextStyle(
                                  color: palette.ink,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () async {
                                final navigator = Navigator.of(context);
                                await _act(
                                  () => OrbitTimerService.dismiss(session.id),
                                );
                                if (mounted) navigator.pop();
                              },
                              child: const Text('Dismiss'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar(TimerPalette palette, TimerSession session) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 18, 0),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.arrow_back_rounded, color: palette.ink),
          ),
          Expanded(
            child: Text(
              session.isQueue ? 'Queue stage' : 'Timer session',
              style: TextStyle(
                color: palette.muted,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.6,
              ),
            ),
          ),
          TimerPill(
            label: _stateLabel(session),
            color: session.accent,
            filled: true,
          ),
        ],
      ),
    );
  }

  String _stateLabel(TimerSession session) {
    if (session.isRunning) return 'RUNNING';
    if (session.isPaused) return 'PAUSED';
    if (session.isCompleted) return 'COMPLETE';
    return 'STOPPED';
  }

  Widget _queueStrip(TimerSession session, TimerPalette palette) {
    final queue = _state.queue(session.queueId);
    final next = queue != null && session.stageIndex + 1 < queue.stages.length
        ? queue.stages[session.stageIndex + 1]
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: TimerSurface(
        accent: palette.amber,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'STAGE ${session.stageIndex + 1} OF ${session.stageCount}',
                  style: TextStyle(
                    color: palette.amber,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
                const Spacer(),
                TimerPill(
                  label: session.autoAdvance ? 'AUTO' : 'MANUAL',
                  color: palette.amber,
                ),
              ],
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                for (var index = 0; index < session.stageCount; index++)
                  Container(
                    width: index == session.stageIndex ? 22 : 8,
                    height: 8,
                    margin: const EdgeInsets.only(right: 5),
                    decoration: BoxDecoration(
                      color: index <= session.stageIndex
                          ? palette.amber
                          : palette.line,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
              ],
            ),
            if (next != null) ...[
              const SizedBox(height: 9),
              Text(
                'Next · ${next.name} · ${formatDurationLabel(next.seconds)}',
                style: TextStyle(color: palette.muted, fontSize: 11),
              ),
            ],
            if (session.queueWaiting) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.amber,
                    foregroundColor: const Color(0xFF241A0F),
                  ),
                  onPressed: () async {
                    await OrbitTimerService.advanceQueue(session.id);
                    await _load();
                    final stage = _currentQueueStage;
                    if (stage == null) return;
                    if (!mounted) return;
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                        builder: (_) => TimerSessionScreen(sessionId: stage.id),
                      ),
                    );
                  },
                  child: const Text('Start next stage'),
                ),
              ),
            ] else if (session.isCompleted && next != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () {
                    final stage = _currentQueueStage;
                    if (stage == null) return;
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                        builder: (_) => TimerSessionScreen(sessionId: stage.id),
                      ),
                    );
                  },
                  child: const Text('Open current stage'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _adjustRow(TimerSession session, TimerPalette palette) {
    final enabled = session.isRunning || session.isPaused;
    return Row(
      children: [
        for (final delta in const [-300, -60, 60, 300])
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _adjustButton(
                palette,
                delta > 0 ? '+${delta ~/ 60}' : '−${-delta ~/ 60}',
                enabled
                    ? () => _act(
                        () => OrbitTimerService.adjust(session.id, delta),
                      )
                    : null,
                delta > 0,
                session.accent,
              ),
            ),
          ),
      ],
    );
  }

  Widget _adjustButton(
    TimerPalette palette,
    String label,
    VoidCallback? onTap,
    bool positive,
    Color accent,
  ) {
    final color = positive ? accent : palette.muted;
    return Material(
      color: color.withValues(alpha: onTap == null ? 0.04 : 0.10),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: palette.line),
          ),
          child: Text(
            '$label min',
            style: TextStyle(
              color: onTap == null
                  ? palette.muted.withValues(alpha: 0.4)
                  : color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _controls(TimerSession session, TimerPalette palette) {
    final running = session.isRunning;
    final active = session.isActive;
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () {
                if (running) {
                  _act(() => OrbitTimerService.pause(session.id));
                } else if (session.isPaused) {
                  _act(() => OrbitTimerService.resume(session.id));
                } else {
                  _act(() => OrbitTimerService.restart(session.id));
                }
              },
              child: Ink(
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(
                    colors: [session.accent, _shift(session.accent)],
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      running
                          ? Icons.pause_rounded
                          : active
                          ? Icons.play_arrow_rounded
                          : Icons.refresh_rounded,
                      color: const Color(0xFF12131F),
                      size: 20,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      running
                          ? 'Pause'
                          : active
                          ? 'Resume'
                          : 'Restart',
                      style: const TextStyle(
                        color: Color(0xFF12131F),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: _controlSquare(
            palette,
            Icons.replay_rounded,
            'Reset',
            active
                ? () => _act(() => OrbitTimerService.reset(session.id))
                : null,
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: _controlSquare(
            palette,
            Icons.stop_rounded,
            'Stop',
            active
                ? () => _act(() => OrbitTimerService.stop(session.id))
                : null,
            palette.coral,
          ),
        ),
      ],
    );
  }

  Widget _controlSquare(
    TimerPalette palette,
    IconData icon,
    String label,
    VoidCallback? onTap, [
    Color? color,
  ]) {
    final tint = color ?? palette.muted;
    return Material(
      color: tint.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.line),
          ),
          child: Column(
            children: [
              Icon(icon, size: 19, color: tint),
              const SizedBox(height: 3),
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
    );
  }

  Color _shift(Color color) {
    final hsl = HSLColor.fromColor(color);
    return hsl.withHue((hsl.hue + 32) % 360).toColor();
  }
}
