import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:health/health.dart';

import '../data/firestore_pedometer_repository.dart';
import '../services/pedometer_platform_service.dart';
import '../theme/app_theme.dart';

class PedometerScreen extends StatefulWidget {
  const PedometerScreen({super.key});

  @override
  State<PedometerScreen> createState() => _PedometerScreenState();
}

class _PedometerScreenState extends State<PedometerScreen>
    with WidgetsBindingObserver {
  static const _healthTypes = [
    HealthDataType.STEPS,
    HealthDataType.DISTANCE_DELTA,
  ];
  static const _healthPermissions = [
    HealthDataAccess.READ,
    HealthDataAccess.READ,
  ];

  final _platform = PedometerPlatformService();
  final _cloudRepository = FirestorePedometerRepository();
  final _health = Health();
  final _historyChartController = ScrollController();
  StreamSubscription<PedometerSnapshot>? _updates;
  Timer? _screenTimeTimer;
  PedometerSnapshot? _snapshot;
  List<PedometerHistoryDay> _history = const [];
  List<PedometerHistoryDay> _allTimeHistory = const [];
  _HistoryRange _historyRange = _HistoryRange.week;
  int _selectedHistoryIndex = 0;
  bool _hasSensor = false;
  bool _activityAuthorized = false;
  bool _usageAuthorized = false;
  bool _healthAvailable = false;
  bool _healthAuthorized = false;
  bool _backgroundHealthAvailable = false;
  bool _backgroundHealthAuthorized = false;
  bool _healthConfigured = false;
  bool _settingUp = false;
  bool _syncingHealth = false;
  String? _errorMessage;
  String? _healthMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updates = _platform.updates.listen(
      _applySnapshot,
      onError: (Object error) {
        if (mounted) setState(() => _errorMessage = _readableError(error));
      },
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updates?.cancel();
    _historyChartController.dispose();
    _screenTimeTimer?.cancel();
    _cloudSyncTimer?.cancel();
    unawaited(_platform.stopLiveTracking());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshOnResume());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _screenTimeTimer?.cancel();
      _screenTimeTimer = null;
    }
  }

  Future<void> _load() async {
    try {
      final values = await Future.wait<Object>([
        _platform.getSnapshot(),
        _platform.hasStepCounterSensor(),
        _platform.hasUsageStatsAccess(),
      ]);
      if (!mounted) return;
      _applySnapshot(values[0] as PedometerSnapshot);
      await _loadHistory();
      if (!mounted) return;
      setState(() {
        _hasSensor = values[1] as bool;
        _usageAuthorized = values[2] as bool;
      });
      if (await _platform.shouldShowSetup()) {
        await _showFirstOpenSetup();
      } else {
        await _refreshPermissionStatus();
      }
      await _startLiveSensor();
      _startScreenTimeTimer();
    } on PlatformException catch (error) {
      if (mounted) setState(() => _errorMessage = _readableError(error));
    }
  }

  Future<void> _refreshOnResume() async {
    try {
      final snapshot = await _platform.getSnapshot();
      final usageAuthorized = await _platform.hasUsageStatsAccess();
      if (!mounted) return;
      _applySnapshot(snapshot);
      await _loadHistory();
      if (!mounted) return;
      setState(() => _usageAuthorized = usageAuthorized);
      await _refreshPermissionStatus();
      await _startLiveSensor();
      _startScreenTimeTimer();
    } on PlatformException catch (error) {
      if (mounted) setState(() => _errorMessage = _readableError(error));
    }
  }

  Future<void> _refreshPermissionStatus() async {
    try {
      final activityAuthorized = await _platform
          .hasActivityRecognitionPermission();
      final usageAuthorized = await _platform.hasUsageStatsAccess();
      await _checkHealthConnect(requestIfMissing: false);
      if (mounted) {
        setState(() {
          _activityAuthorized = activityAuthorized;
          _usageAuthorized = usageAuthorized;
        });
      }
    } on PlatformException catch (error) {
      if (mounted) setState(() => _errorMessage = _readableError(error));
    }
  }

  Future<void> _showFirstOpenSetup() async {
    if (_settingUp || !mounted) return;
    _settingUp = true;
    try {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Set up Pedometer'),
          content: const Text(
            'Allow motion access for live steps, Health Connect for daily '
            'steps and distance, and Usage Access for all-app screen time. '
            'Orbit does not run a persistent tracking service or show an '
            'ongoing notification.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      await _platform.markSetupShown();
      if (proceed != true || !mounted) return;

      final activityAuthorized = await _platform
          .requestActivityRecognitionPermission();
      await _checkHealthConnect(requestIfMissing: true);
      final usageAuthorized = await _platform.hasUsageStatsAccess();
      if (!usageAuthorized && mounted) {
        final openSettings = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Allow screen-time access'),
            content: const Text(
              'Android requires Usage Access in Settings to estimate total '
              'foreground time across your apps.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Not now'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Open Settings'),
              ),
            ],
          ),
        );
        if (openSettings == true) {
          await _platform.openUsageStatsSettings();
        }
      }
      final currentUsageAccess = await _platform.hasUsageStatsAccess();
      if (mounted) {
        setState(() {
          _activityAuthorized = activityAuthorized;
          _usageAuthorized = currentUsageAccess;
        });
      }
    } on PlatformException catch (error) {
      if (mounted) setState(() => _errorMessage = _readableError(error));
    } finally {
      _settingUp = false;
    }
  }

  Future<void> _checkHealthConnect({required bool requestIfMissing}) async {
    try {
      if (!_healthConfigured) {
        await _health.configure();
        _healthConfigured = true;
      }
      final status = await _health.getHealthConnectSdkStatus();
      final available = status == HealthConnectSdkStatus.sdkAvailable;
      if (!mounted) return;
      setState(() {
        _healthAvailable = available;
        _healthMessage = available
            ? null
            : 'Health Connect is unavailable or needs an update.';
      });
      if (!available) return;

      var authorized =
          await _health.hasPermissions(
            _healthTypes,
            permissions: _healthPermissions,
          ) ==
          true;
      if (!authorized && requestIfMissing) {
        authorized = await _health.requestAuthorization(
          _healthTypes,
          permissions: _healthPermissions,
        );
      }
      if (!mounted) return;
      setState(() => _healthAuthorized = authorized);
      if (!authorized) {
        setState(
          () => _healthMessage = 'Health Connect read access was not granted.',
        );
        return;
      }

      final backgroundAvailable = await _health
          .isHealthDataInBackgroundAvailable();
      if (backgroundAvailable) {
        var backgroundAuthorized = await _health
            .isHealthDataInBackgroundAuthorized();
        if (!backgroundAuthorized && requestIfMissing) {
          backgroundAuthorized = await _health
              .requestHealthDataInBackgroundAuthorization();
        }
        if (mounted) {
          setState(() {
            _backgroundHealthAvailable = true;
            _backgroundHealthAuthorized = backgroundAuthorized;
          });
        }
      } else if (mounted) {
        setState(() {
          _backgroundHealthAvailable = false;
          _backgroundHealthAuthorized = false;
        });
      }
      await _syncHealthConnect();
    } on PlatformException catch (error) {
      if (mounted) setState(() => _healthMessage = _readableError(error));
    }
  }

  Future<void> _connectHealthConnect() async {
    if (_syncingHealth || _settingUp) return;
    setState(() => _settingUp = true);
    setState(() {
      _healthMessage = null;
    });
    try {
      if (!_healthConfigured) {
        await _health.configure();
        _healthConfigured = true;
      }
      final status = await _health.getHealthConnectSdkStatus();
      if (status != HealthConnectSdkStatus.sdkAvailable) {
        await _health.installHealthConnect();
        if (mounted) {
          setState(() {
            _healthAvailable = false;
            _healthMessage =
                'Install or update Health Connect, then try connecting again.';
          });
        }
        return;
      }
      await _checkHealthConnect(requestIfMissing: true);
    } on PlatformException catch (error) {
      if (mounted) setState(() => _healthMessage = _readableError(error));
    } finally {
      if (mounted) setState(() => _settingUp = false);
    }
  }

  Future<void> _syncHealthConnect() async {
    if (_syncingHealth || !_healthAuthorized) return;
    setState(() {
      _syncingHealth = true;
      _healthMessage = null;
    });
    try {
      final now = DateTime.now();
      final midnight = DateTime(now.year, now.month, now.day);
      final steps = await _health.getTotalStepsInInterval(midnight, now);
      // health 13.x currently sends incompatible argument names from its
      // aggregate API to the Android method channel. Read distance records
      // directly and sum them to avoid that native null-pointer path.
      final distanceRecords = await _health.getHealthDataFromTypes(
        types: const [HealthDataType.DISTANCE_DELTA],
        startTime: midnight,
        endTime: now,
      );
      final distanceMeters = distanceRecords.isEmpty
          ? null
          : distanceRecords.fold<double>(0, (total, record) {
              final value = record.value;
              return total +
                  (value is NumericHealthValue
                      ? value.numericValue.toDouble()
                      : 0);
            });
      final snapshot = await _platform.syncHealthSummary(
        steps: steps,
        distanceMeters: distanceMeters,
      );
      if (mounted) {
        setState(() {
          _snapshot = snapshot;
          _healthMessage = null;
        });
        await _loadHistory();
      }
    } catch (error, stackTrace) {
      debugPrint('Health Connect sync failed: $error\n$stackTrace');
      if (mounted) setState(() => _healthMessage = _readableError(error));
    } finally {
      if (mounted) setState(() => _syncingHealth = false);
    }
  }

  Future<void> _startLiveSensor() async {
    if (!_hasSensor || !_activityAuthorized || _snapshot?.tracking == true) {
      return;
    }
    try {
      await _platform.startLiveTracking();
      _applySnapshot(await _platform.getSnapshot());
    } on PlatformException catch (error) {
      if (mounted) setState(() => _errorMessage = _readableError(error));
    }
  }

  Future<void> _refreshUsageStats() async {
    try {
      final snapshot = await _platform.getSnapshot();
      final authorized = await _platform.hasUsageStatsAccess();
      if (!mounted) return;
      _applySnapshot(snapshot);
      setState(() => _usageAuthorized = authorized);
    } on PlatformException catch (error) {
      if (mounted) setState(() => _errorMessage = _readableError(error));
    }
  }

  void _startScreenTimeTimer() {
    if (!_usageAuthorized || _screenTimeTimer != null) return;
    _screenTimeTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(_refreshUsageStats()),
    );
  }

  void _applySnapshot(PedometerSnapshot snapshot) {
    if (!mounted) return;
    setState(() {
      _snapshot = snapshot;
      final today = _historyDate(DateTime.now());
      final todayIndex = _history.indexWhere((day) => day.date == today);
      if (todayIndex >= 0) {
        _history[todayIndex] = _history[todayIndex].copyWithSnapshot(snapshot);
      }
      final allTimeIndex = _allTimeHistory.indexWhere(
        (day) => day.date == today,
      );
      if (allTimeIndex >= 0) {
        _allTimeHistory[allTimeIndex] = _allTimeHistory[allTimeIndex]
            .copyWithSnapshot(snapshot);
      }
    });
    _schedulePedometerSync();
  }

  Timer? _cloudSyncTimer;

  void _schedulePedometerSync() {
    _cloudSyncTimer?.cancel();
    _cloudSyncTimer = Timer(const Duration(seconds: 2), () {
      unawaited(_cloudRepository.sync(_allTimeHistory));
    });
  }

  Future<void> _loadHistory() async {
    try {
      var history = await _platform.getHistory(days: 30);
      var allTimeHistory = await _platform.getHistory(days: -1);
      if (!mounted || history.isEmpty) return;
      if (_healthAuthorized) {
        try {
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final allTimeStart = DateTime.tryParse(
            allTimeHistory.isEmpty ? '' : allTimeHistory.first.date,
          );
          final thirtyDayStart = today.subtract(const Duration(days: 29));
          final start =
              allTimeStart != null && allTimeStart.isBefore(thirtyDayStart)
              ? allTimeStart
              : thirtyDayStart;
          final records = await _health.getHealthDataFromTypes(
            types: const [HealthDataType.STEPS, HealthDataType.DISTANCE_DELTA],
            startTime: start,
            endTime: now,
          );
          final stepTotals = <String, int>{};
          final distanceTotals = <String, double>{};
          for (final record in records) {
            final value = record.value;
            if (value is! NumericHealthValue) continue;
            final date = _historyDate(record.dateFrom.toLocal());
            if (record.type == HealthDataType.STEPS) {
              stepTotals.update(
                date,
                (total) => total + value.numericValue.round(),
                ifAbsent: () => value.numericValue.round(),
              );
            } else if (record.type == HealthDataType.DISTANCE_DELTA) {
              distanceTotals.update(
                date,
                (total) => total + value.numericValue.toDouble(),
                ifAbsent: () => value.numericValue.toDouble(),
              );
            }
          }
          history = history
              .map((day) {
                final healthSteps = stepTotals[day.date];
                final healthDistance = distanceTotals[day.date];
                return PedometerHistoryDay(
                  date: day.date,
                  steps: healthSteps ?? day.steps,
                  distanceMeters: healthDistance ?? day.distanceMeters,
                  screenTimeMillis: day.screenTimeMillis,
                  stepsAvailable: healthSteps != null || day.stepsAvailable,
                  distanceAvailable:
                      healthDistance != null || day.distanceAvailable,
                  screenTimeAvailable: day.screenTimeAvailable,
                );
              })
              .toList(growable: false);
          final latestByDate = {for (final day in history) day.date: day};
          allTimeHistory = [
            for (final day in allTimeHistory)
              latestByDate.remove(day.date) ?? day,
            ...latestByDate.values,
          ]..sort((a, b) => a.date.compareTo(b.date));
        } catch (error) {
          debugPrint('Could not read Health Connect history: $error');
        }
      }
      // Health Connect can take several seconds. The user may leave the page
      // while it is reading, so never update this State after it is disposed.
      if (!mounted) return;
      setState(() {
        _history = history;
        _allTimeHistory = allTimeHistory;
        _selectedHistoryIndex = _visibleHistory.length - 1;
        if (_snapshot != null) {
          final today = _historyDate(DateTime.now());
          final todayIndex = history.indexWhere((day) => day.date == today);
          if (todayIndex >= 0) {
            _history[todayIndex] = history[todayIndex].copyWithSnapshot(
              _snapshot!,
            );
          }
        }
      });
      unawaited(_cloudRepository.sync(allTimeHistory));
      _scrollHistoryToLatest();
    } catch (error) {
      debugPrint('Could not load pedometer history: $error');
    }
  }

  void _scrollHistoryToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _historyChartController.hasClients) {
        _historyChartController.jumpTo(
          _historyChartController.position.maxScrollExtent,
        );
      }
    });
  }

  List<PedometerHistoryDay> get _visibleHistory {
    if (_historyRange == _HistoryRange.allTime) {
      final weeks = <String, List<PedometerHistoryDay>>{};
      for (final day in _allTimeHistory) {
        final date = DateTime.tryParse(day.date);
        if (date == null) continue;
        final monday = DateTime(
          date.year,
          date.month,
          date.day,
        ).subtract(Duration(days: date.weekday - 1));
        final key = _historyDate(monday);
        (weeks[key] ??= []).add(day);
      }
      return weeks.entries.map((entry) {
        final days = entry.value;
        return PedometerHistoryDay(
          date: entry.key,
          steps: days.fold(0, (total, day) => total + day.steps),
          distanceMeters: days.fold(
            0.0,
            (total, day) => total + day.distanceMeters,
          ),
          screenTimeMillis: days.fold(
            0,
            (total, day) => total + day.screenTimeMillis,
          ),
          stepsAvailable: days.any((day) => day.stepsAvailable),
          distanceAvailable: days.any((day) => day.distanceAvailable),
          screenTimeAvailable: days.any((day) => day.screenTimeAvailable),
        );
      }).toList()..sort((a, b) => a.date.compareTo(b.date));
    }
    if (_historyRange == _HistoryRange.month) return _history;
    return _history.length <= 7
        ? _history
        : _history.sublist(_history.length - 7);
  }

  String _historyDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String _readableError(Object error) {
    if (error is PlatformException && error.message != null) {
      return error.message!;
    }
    return 'Pedometer operation failed. Please try again.';
  }

  String _formatDistance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.round()} m';

  String _formatScreenTime(int milliseconds) {
    final totalMinutes = milliseconds ~/ Duration.millisecondsPerMinute;
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    final steps = snapshot?.steps ?? 0;
    final goal = snapshot?.goal ?? 10000;
    final progress = snapshot?.stepsAvailable == true
        ? (steps / goal).clamp(0.0, 1.0).toDouble()
        : 0.0;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppTheme.teal,
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.all_inclusive,
                color: Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Footprint',
              style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -.6),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Text(
              'Make every step count.',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
                letterSpacing: -.7,
              ),
            ),
            const SizedBox(height: 26),

            PedometerDashboardCard(
              steps: steps,
              stepsAvailable: snapshot?.stepsAvailable == true,
              goal: goal,
              progress: progress,
              distance: snapshot?.distanceAvailable == true
                  ? _formatDistance(snapshot!.distanceMeters)
                  : '--',
              screenTime: snapshot?.screenTimeAvailable == true
                  ? _formatScreenTime(snapshot!.screenTimeMillis)
                  : '--',
              tracking: snapshot?.tracking ?? false,
            ),
            const SizedBox(height: 14),
            _ActivityHistoryCard(
              history: _visibleHistory,
              targetSteps: goal,
              scrollController: _historyChartController,
              selectedIndex: _visibleHistory.isEmpty
                  ? 0
                  : _selectedHistoryIndex
                        .clamp(0, _visibleHistory.length - 1)
                        .toInt(),
              range: _historyRange,
              onRangeChanged: (range) {
                setState(() {
                  _historyRange = range;
                  _selectedHistoryIndex = _visibleHistory.length - 1;
                });
                _scrollHistoryToLatest();
              },
              onSelect: (index) =>
                  setState(() => _selectedHistoryIndex = index),
            ),
            const SizedBox(height: 12),
            const Text(
              'Screen time is an Android estimate of app foreground use. '
              'Distance is estimated unless Health Connect provides a walking '
              'distance total. Without Health Connect, live steps begin at '
              'the first sensor reading while Pedometer is open.',
              style: TextStyle(
                color: AppTheme.muted,
                fontSize: 12,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            _dataAccessCard(),
            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              _MessageCard(message: _errorMessage!, isError: true),
            ],
          ],
        ),
      ),
    );
  }

  Widget _dataAccessCard() => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: const Color(0xFF171821),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFF303145)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Data access',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          'Motion ${_activityAuthorized ? 'on' : 'off'}  ·  '
          'Health Connect ${_healthAuthorized ? 'on' : 'off'}  ·  '
          'Usage Access ${_usageAuthorized ? 'on' : 'off'}',
          style: const TextStyle(
            color: AppTheme.muted,
            fontSize: 12,
            height: 1.4,
          ),
        ),
        if (_healthMessage != null) ...[
          const SizedBox(height: 8),
          Text(
            _healthMessage!,
            style: const TextStyle(color: Color(0xFFFFB8B8), fontSize: 12),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _settingUp ? null : _showFirstOpenSetup,
              icon: const Icon(Icons.security_outlined),
              label: const Text('Review access'),
            ),
            OutlinedButton.icon(
              onPressed: _syncingHealth || _settingUp
                  ? null
                  : _connectHealthConnect,
              icon: _syncingHealth || _settingUp
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.health_and_safety_outlined),
              label: Text(
                _syncingHealth || _settingUp
                    ? 'Syncing'
                    : _healthAuthorized
                    ? 'Sync now'
                    : _healthAvailable
                    ? 'Connect Health'
                    : 'Health Connect',
              ),
            ),
            if (!_usageAuthorized)
              OutlinedButton.icon(
                onPressed: _platform.openUsageStatsSettings,
                icon: const Icon(Icons.settings_outlined),
                label: const Text('Screen-time access'),
              ),
          ],
        ),
        if (!_hasSensor)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'This device does not expose a hardware step counter.',
              style: TextStyle(color: AppTheme.muted, fontSize: 12),
            ),
          ),
        if (!_activityAuthorized && _hasSensor)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Activity Recognition is required for live sensor steps.',
              style: TextStyle(color: AppTheme.muted, fontSize: 11),
            ),
          ),
        if (_healthAuthorized &&
            _backgroundHealthAvailable &&
            !_backgroundHealthAuthorized)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Health Connect background access is off; the widget will '
              'refresh health totals when the app is opened.',
              style: TextStyle(color: AppTheme.muted, fontSize: 11),
            ),
          ),
        if (_backgroundHealthAuthorized)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Health Connect background access is enabled. Widget updates '
              'remain subject to Android scheduling.',
              style: TextStyle(color: AppTheme.muted, fontSize: 11),
            ),
          ),
      ],
    ),
  );
}

enum _HistoryRange { week, month, allTime }

class _ActivityHistoryCard extends StatelessWidget {
  const _ActivityHistoryCard({
    required this.history,
    required this.targetSteps,
    required this.scrollController,
    required this.selectedIndex,
    required this.range,
    required this.onRangeChanged,
    required this.onSelect,
  });

  final List<PedometerHistoryDay> history;
  final int targetSteps;
  final ScrollController scrollController;
  final int selectedIndex;
  final _HistoryRange range;
  final ValueChanged<_HistoryRange> onRangeChanged;
  final ValueChanged<int> onSelect;

  String _compactNumber(int value) => value >= 1000
      ? '${(value / 1000).toStringAsFixed(value >= 10000 ? 0 : 1).replaceAll('.0', '')}k'
      : value.toString();

  String _distance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.round()} m';

  String _screenTime(int milliseconds) {
    final minutes = milliseconds ~/ Duration.millisecondsPerMinute;
    return '${minutes ~/ 60}h ${minutes % 60}m';
  }

  String _periodLabel(PedometerHistoryDay day) {
    final date = DateTime.tryParse(day.date);
    if (date == null) return 'ACTIVITY';
    final month = const [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MAY',
      'JUN',
      'JUL',
      'AUG',
      'SEP',
      'OCT',
      'NOV',
      'DEC',
    ][date.month - 1];
    return range == _HistoryRange.allTime
        ? 'WEEK OF $month ${date.day}'
        : '${date.day} $month';
  }

  @override
  Widget build(BuildContext context) {
    if (history.isEmpty) return const SizedBox.shrink();
    final activeIndex = selectedIndex.clamp(0, history.length - 1).toInt();
    final selected = history[activeIndex];
    final chartColor = const Color(0xFF76E1D2);

    return Container(
      padding: const EdgeInsets.fromLTRB(17, 17, 17, 15),
      decoration: BoxDecoration(
        color: const Color(0xFF15171C),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF2C3034)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'STEPS OVER TIME',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.25,
                  ),
                ),
              ),
              Icon(Icons.circle, size: 7, color: chartColor),
              const SizedBox(width: 6),
              const Text(
                'STEPS',
                style: TextStyle(
                  color: AppTheme.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .6,
                ),
              ),
              const SizedBox(width: 11),
              Icon(
                Icons.more_horiz_rounded,
                size: 12,
                color: const Color(0xFFFFC46B).withValues(alpha: .9),
              ),
              const SizedBox(width: 4),
              Text(
                'GOAL ${_compactNumber(targetSteps)}',
                style: const TextStyle(
                  color: Color(0xFFFFC46B),
                  fontSize: 8,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: const Color(0xFF202328),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              children: [
                _rangeButton('7 days', _HistoryRange.week),
                _rangeButton('30 days', _HistoryRange.month),
                _rangeButton('All time', _HistoryRange.allTime),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                selected.stepsAvailable ? _compactNumber(selected.steps) : '—',
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 32,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(left: 7, bottom: 3),
                child: Text(
                  'steps',
                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  _periodLabel(selected),
                  style: TextStyle(
                    color: chartColor,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = history.length <= 8
                  ? constraints.maxWidth
                  : history.length * 38.0;
              return SingleChildScrollView(
                controller: scrollController,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: width,
                  height: 140,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) {
                      if (history.length < 2) return;
                      const inset = 18.0;
                      final plotWidth = width - inset * 2;
                      final fraction =
                          ((details.localPosition.dx - inset) / plotWidth)
                              .clamp(0.0, 1.0);
                      onSelect((fraction * (history.length - 1)).round());
                    },
                    child: CustomPaint(
                      painter: _StepsLinePainter(
                        history: history,
                        selectedIndex: activeIndex,
                        color: chartColor,
                        range: range,
                        targetSteps: targetSteps,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          Row(
            children: [
              Expanded(
                child: _HistoryMetric(
                  icon: Icons.route_rounded,
                  label: 'DISTANCE',
                  value: selected.distanceAvailable
                      ? _distance(selected.distanceMeters)
                      : '—',
                  tint: chartColor,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: _HistoryMetric(
                  icon: Icons.nightlight_round,
                  label: 'SCREEN TIME',
                  value: selected.screenTimeAvailable
                      ? _screenTime(selected.screenTimeMillis)
                      : '—',
                  tint: const Color(0xFFB9A8FF),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _rangeButton(String label, _HistoryRange value) {
    final active = range == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => onRangeChanged(value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? const Color(0xFF343B3B) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: active ? const Color(0xFF8EE8DA) : AppTheme.muted,
              fontSize: 10,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _StepsLinePainter extends CustomPainter {
  const _StepsLinePainter({
    required this.history,
    required this.selectedIndex,
    required this.color,
    required this.range,
    required this.targetSteps,
  });

  final List<PedometerHistoryDay> history;
  final int selectedIndex;
  final Color color;
  final _HistoryRange range;
  final int targetSteps;

  @override
  void paint(Canvas canvas, Size size) {
    if (history.isEmpty) return;
    const left = 18.0;
    const right = 18.0;
    const top = 14.0;
    const bottom = 29.0;
    final plotHeight = size.height - top - bottom;
    final plotWidth = size.width - left - right;
    final peak = history.fold<int>(
      1,
      (current, day) => day.steps > current ? day.steps : current,
    );
    final scale = math.max(peak, targetSteps).toDouble();
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: .08)
      ..strokeWidth = 1;
    for (var row = 0; row < 3; row++) {
      final y = top + plotHeight * row / 2;
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y), grid);
    }

    final goalY =
        top +
        plotHeight -
        (targetSteps / scale).clamp(0.0, 1.0).toDouble() * plotHeight;
    final goalPaint = Paint()
      ..color = const Color(0xFFFFC46B).withValues(alpha: .85)
      ..style = PaintingStyle.fill;
    for (var x = left; x <= size.width - right; x += 8) {
      canvas.drawCircle(Offset(x, goalY), 1.25, goalPaint);
    }

    final points = <Offset>[];
    for (var index = 0; index < history.length; index++) {
      final x = history.length == 1
          ? size.width / 2
          : left + plotWidth * index / (history.length - 1);
      final value = (history[index].steps / scale).clamp(0.0, 1.0).toDouble();
      final y = top + plotHeight - value * plotHeight;
      points.add(Offset(x, y));
    }
    if (points.length > 1) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: .9)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
    }

    final labelStep = history.length <= 7 ? 1 : (history.length / 6).ceil();
    for (var index = 0; index < points.length; index++) {
      final selected = index == selectedIndex;
      canvas.drawCircle(
        points[index],
        selected ? 5 : 3,
        Paint()..color = selected ? const Color(0xFFB3FFF0) : color,
      );
      if (selected) {
        canvas.drawCircle(
          points[index],
          8,
          Paint()
            ..color = color.withValues(alpha: .16)
            ..style = PaintingStyle.fill,
        );
      }
      if (index % labelStep == 0 || index == points.length - 1) {
        final date = DateTime.tryParse(history[index].date);
        if (date == null) continue;
        final text = range == _HistoryRange.week
            ? const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][date.weekday - 1]
            : '${date.day}/${date.month}';
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              color: index == selectedIndex ? color : AppTheme.muted,
              fontSize: 8,
              fontWeight: index == selectedIndex
                  ? FontWeight.w800
                  : FontWeight.w500,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        painter.paint(
          canvas,
          Offset(points[index].dx - painter.width / 2, size.height - 14),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StepsLinePainter oldDelegate) =>
      oldDelegate.history != history ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.color != color ||
      oldDelegate.targetSteps != targetSteps ||
      oldDelegate.range != range;
}

class _HistoryMetric extends StatelessWidget {
  const _HistoryMetric({
    required this.icon,
    required this.label,
    required this.value,
    required this.tint,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color tint;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .045),
      borderRadius: BorderRadius.circular(15),
    ),
    child: Row(
      children: [
        Icon(icon, size: 16, color: tint),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontSize: 8,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .65,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class PedometerDashboardCard extends StatelessWidget {
  const PedometerDashboardCard({
    super.key,
    required this.steps,
    required this.stepsAvailable,
    required this.goal,
    required this.progress,
    required this.distance,
    required this.screenTime,
    required this.tracking,
  });

  final int steps;
  final bool stepsAvailable;
  final int goal;
  final double progress;
  final String distance;
  final String screenTime;
  final bool tracking;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF222039), Color(0xFF1A1B24)],
      ),
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: const Color(0xFF37334D)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x1E7F67F1),
          blurRadius: 22,
          offset: Offset(0, 9),
        ),
      ],
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final ringSize = ((constraints.maxWidth - 14) * 0.44)
            .clamp(112.0, 150.0)
            .toDouble();
        final safeProgress = progress.clamp(0.0, 1.0).toDouble();
        final percent = (safeProgress * 100).round();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'ORBIT / DAILY ACTIVITY',
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: tracking
                        ? const Color(0xFFE53A3A)
                        : const Color(0xFF70727A),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  tracking ? 'LIVE' : 'IDLE',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                SizedBox(
                  width: ringSize,
                  height: ringSize,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: safeProgress,
                          strokeWidth: 9,
                          strokeCap: StrokeCap.round,
                          backgroundColor: const Color(0xFF3A354D),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            Color(0xFF8C79F3),
                          ),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            stepsAvailable ? '$percent%' : '--',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              height: 1,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            stepsAvailable
                                ? '${steps.toString()} / ${goal.toString()}'
                                : 'STEP GOAL',
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 8,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    children: [
                      _MetricTile(
                        label: 'STEPS',
                        value: stepsAvailable ? steps.toString() : '--',
                        icon: Icons.directions_walk_outlined,
                        background: const Color(0xFF244B48),
                        foreground: const Color(0xFF8FECE2),
                      ),
                      const SizedBox(height: 6),
                      _MetricTile(
                        label: 'DISTANCE',
                        value: distance,
                        icon: Icons.route_outlined,
                        background: const Color(0xFF344B32),
                        foreground: const Color(0xFFBCE6A7),
                      ),
                      const SizedBox(height: 6),
                      _MetricTile(
                        label: 'SCREEN TIME',
                        value: screenTime,
                        icon: Icons.nightlight_round,
                        background: const Color(0xFF473455),
                        foreground: const Color(0xFFD3B4FF),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
    height: 55,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: foreground.withValues(alpha: 0.16),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 17, color: foreground),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: foreground,
                  fontSize: 8,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.35,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message, this.isError = false});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: isError ? const Color(0xFF2B1D20) : const Color(0xFF191B20),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isError ? const Color(0xFF66363A) : const Color(0xFF303238),
      ),
    ),
    child: Text(
      message,
      style: TextStyle(
        color: isError ? const Color(0xFFFFB8B8) : AppTheme.muted,
        fontSize: 12,
        height: 1.45,
      ),
    ),
  );
}
