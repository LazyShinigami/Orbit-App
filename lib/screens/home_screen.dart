import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/app_preferences.dart';
import '../auth/auth_service.dart';
import '../auth/auth_user_provider.dart';
import '../core/navigation/service_routes.dart';
import '../data/firestore_planner_repository.dart';
import '../data/firestore_pulse_repository.dart';
import '../data/firestore_vault_repository.dart';
import '../services/backup_onboarding_service.dart';
import '../services/google_drive_service.dart';
import '../services/period_notification_service.dart';
import '../services/day_planner_widget_service.dart';
import '../services/planner_widget_sync_service.dart';
import '../services/pulse_notification_service.dart';
import '../services/pulse_widget_service.dart';
import '../services/pulse_widget_sync_service.dart';
import '../services/orbit_widget_bridge.dart';
import '../services/orbit_widget_sync_service.dart';
import '../theme/app_theme.dart';
import '../widgets/backup_onboarding_dialogs.dart';
import '../widgets/orbit_vault_icon.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.addPasswordRequest,
    required this.openPedometerRequest,
    required this.openNoteWidgetRequest,
    required this.openDayPlannerRequest,
    required this.openOrbitPulseRequest,
  });

  final ValueNotifier<bool> addPasswordRequest;
  final ValueNotifier<bool> openPedometerRequest;
  final ValueNotifier<String?> openNoteWidgetRequest;
  final ValueNotifier<bool> openDayPlannerRequest;
  final ValueNotifier<bool> openOrbitPulseRequest;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  bool _openingVault = false;
  bool _openingPedometer = false;
  bool _openingPlanner = false;
  bool _openingPulse = false;
  FirestorePlannerRepository? _planner;
  FirestorePulseRepository? _pulse;
  StreamSubscription<String>? _pulseWidgetSubscription;
  StreamSubscription<OrbitWidgetEvent>? _orbitWidgetSubscription;
  bool _handlingOrbitRoute = false;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthUserProvider>().user;
    unawaited(FirestoreVaultRepository(user: user).migrateLegacyEntries());
    final planner = FirestorePlannerRepository(
      userId: user.uid,
      email: user.email ?? '',
    );
    _planner = planner;
    final pulse = FirestorePulseRepository(
      userId: user.uid,
      email: user.email ?? '',
    );
    _pulse = pulse;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_preparePlannerWidget(planner, user.uid));
    unawaited(_preparePulseWidget(pulse, user.uid));
    widget.addPasswordRequest.addListener(_handleWidgetRequest);
    widget.openPedometerRequest.addListener(_handlePedometerWidgetRequest);
    widget.openNoteWidgetRequest.addListener(_handleNoteWidgetRequest);
    widget.openDayPlannerRequest.addListener(_handleDayPlannerWidgetRequest);
    widget.openOrbitPulseRequest.addListener(_handleOrbitPulseWidgetRequest);
    _handleWidgetRequest();
    _handlePedometerWidgetRequest();
    _handleNoteWidgetRequest();
    _handleDayPlannerWidgetRequest();
    _handleOrbitPulseWidgetRequest();
    _pulseWidgetSubscription = PulseWidgetService.changes.listen((event) {
      if (event != 'changed') return;
      final pulse = _pulse;
      if (pulse == null) return;
      unawaited(
        PulseWidgetSyncService.mergePending(pulse)
            .then((_) => pulse.loadLocal())
            .then(PulseWidgetService.updateToday)
            .catchError((_) {}),
      );
    });
    _orbitWidgetSubscription = OrbitWidgetBridge.events.listen(
      _handleOrbitWidgetEvent,
    );
    unawaited(OrbitWidgetSyncService.syncAll(user: user));
    unawaited(_maybeOfferBackupOnboarding());
  }

  /// New accounts are invited to create their versioned Drive backup tree.
  /// Returning accounts are checked for an existing backup before anything is
  /// uploaded. The invitation is recorded once per account and device.
  Future<void> _maybeOfferBackupOnboarding() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final user = context.read<AuthUserProvider>().user;
    final onboarding = BackupOnboardingService(user: user);
    BackupOnboardingSnapshot snapshot;
    try {
      snapshot = await onboarding.inspect();
    } catch (_) {
      // Onboarding is best effort; Settings → Backup & Storage stays available.
      return;
    }
    if (!mounted || snapshot.kind == BackupOnboardingKind.none) return;

    var markSeen = true;
    try {
      switch (snapshot.kind) {
        case BackupOnboardingKind.newAccount:
          if (await showNewAccountBackupPrompt(context)) {
            if (!mounted) return;
            await showDriveSetupDialog(
              context,
              user: user,
              drive: onboarding.drive,
            );
          }
        case BackupOnboardingKind.returningNeedsConnection:
          if (await showConnectToCheckBackupPrompt(context)) {
            if (!mounted) return;
            await _connectAndCheckBackup(onboarding);
          }
        case BackupOnboardingKind.returningWithBackup:
          final open = await showBackupFoundPrompt(context, snapshot.versions);
          if (open && mounted) await _openSettings();
        case BackupOnboardingKind.returningWithoutBackup:
        case BackupOnboardingKind.none:
          break;
        case BackupOnboardingKind.checkFailed:
          // A transient lookup failure must not suppress the check forever.
          markSeen = false;
      }
    } finally {
      if (markSeen) await onboarding.markSeen();
    }
  }

  Future<void> _connectAndCheckBackup(
    BackupOnboardingService onboarding,
  ) async {
    try {
      await onboarding.drive.connect();
      final versions = await onboarding.drive.inspectVersions();
      if (!mounted) return;
      if (versions.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Google Drive is connected. No existing Orbit backup was found.',
            ),
          ),
        );
        return;
      }
      final open = await showBackupFoundPrompt(context, versions);
      if (open && mounted) await _openSettings();
    } on GoogleDriveException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  void _handleOrbitWidgetEvent(OrbitWidgetEvent event) {
    if (event.isChanged) {
      unawaited(OrbitWidgetSyncService.consumeMutations());
      return;
    }
    if (_handlingOrbitRoute) return;
    _handlingOrbitRoute = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted) return;
        await _openOrbitRoute(event.action, event.argument);
      } finally {
        _handlingOrbitRoute = false;
      }
    });
  }

  Future<void> _openOrbitRoute(String action, String? argument) async {
    switch (action) {
      case 'vault':
        await _openVault();
      case 'vaultAdd':
        await _openVault(openAddPassword: true);
      case 'vaultCopy':
        final id = argument;
        if (id == null || id.isEmpty) return;
        await ServiceRoutes.push(context, OrbitService.vault, copyEntryId: id);
      case 'notes':
        await _openNotes();
      case 'note':
        await _openNotes(argument);
      case 'newNote':
        await _openNotes(null, true);
      case 'planner':
        await _openDayPlanner();
      case 'period':
      case 'periodLog':
        await _openPeriodTracker();
      case 'pulse':
        await _openOrbitPulse();
      case 'timer':
        await _openOrbitTimer();
      case 'timerSession':
        await _openOrbitTimer(sessionId: argument);
      case 'wallet':
        await _openWallet();
      case 'walletExpense':
        await _openWallet(
          initialAction: argument == null || argument.isEmpty
              ? 'quickExpense'
              : 'quickExpense:$argument',
        );
      case 'walletShared':
        await _openWallet(initialTab: 3);
      case 'walletSharedAdd':
        await _openWallet(initialTab: 3, initialAction: 'shared');
      case 'walletTab':
        await _openWallet(
          initialTab: 3,
          initialAction: argument == null ? null : 'tab:$argument',
        );
      case 'walletBudget':
        await _openWallet(initialTab: 2);
      case 'pedometer':
        await _openPedometer();
      case 'geo':
        await _openGeoScrapbook();
      case 'polaroid':
        await _openPolaroidCollection();
      case 'polaroidCapture':
        await _openPolaroidCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulseWidgetSubscription?.cancel();
    _orbitWidgetSubscription?.cancel();
    widget.addPasswordRequest.removeListener(_handleWidgetRequest);
    widget.openPedometerRequest.removeListener(_handlePedometerWidgetRequest);
    widget.openNoteWidgetRequest.removeListener(_handleNoteWidgetRequest);
    widget.openDayPlannerRequest.removeListener(_handleDayPlannerWidgetRequest);
    widget.openOrbitPulseRequest.removeListener(_handleOrbitPulseWidgetRequest);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final planner = _planner;
    if (planner != null) {
      unawaited(PlannerWidgetSyncService.mergePending(planner));
      unawaited(planner.retryPending());
    }
    final pulse = _pulse;
    if (pulse != null) {
      unawaited(PulseWidgetSyncService.mergePending(pulse));
      unawaited(pulse.retryPending());
    }
    if (AppPreferences.instance.resumeWidgetSync) {
      unawaited(OrbitWidgetSyncService.syncAll());
    }
  }

  Future<void> _preparePlannerWidget(
    FirestorePlannerRepository planner,
    String uid,
  ) async {
    await DayPlannerWidgetService.prepareForUser(uid);
    await PlannerWidgetSyncService.mergePending(planner);
    await planner.retryPending();
    // Make sure the launcher shows this account even on a fresh switch.
    final today = DateUtils.dateOnly(DateTime.now());
    await DayPlannerWidgetService.updateDay(
      today,
      await planner.loadLocal(today),
    );
  }

  Future<void> _preparePulseWidget(
    FirestorePulseRepository pulse,
    String uid,
  ) async {
    await PulseWidgetService.prepareForUser(uid);
    await PulseWidgetSyncService.mergePending(pulse);
    await pulse.retryPending();
    final data = await pulse.loadLocal();
    await PulseWidgetService.updateToday(data);
    try {
      await PulseNotificationService.instance.initialize(uid);
      await PulseNotificationService.instance.reschedule(data);
    } catch (_) {
      // Reminders are optional and must not block the home screen.
    }
  }

  Future<void> _signOut() async {
    final user = context.read<AuthUserProvider>().user;
    await DayPlannerWidgetService.clear();
    await PulseWidgetService.clear();
    await OrbitWidgetBridge.clear();
    try {
      await PeriodNotificationService.instance.cancelForUser(user.uid);
    } catch (_) {
      // Signing out must not be blocked by notification cleanup.
    }
    try {
      await PulseNotificationService.instance.cancelForUser(user.uid);
    } catch (_) {
      // Signing out must not be blocked by notification cleanup.
    }
    await AuthService().signOut();
  }

  void _handleWidgetRequest() {
    if (!widget.addPasswordRequest.value) return;
    widget.addPasswordRequest.value = false;
    if (_openingVault) return;

    _openingVault = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (mounted) await _openVault(openAddPassword: true);
      } finally {
        _openingVault = false;
      }
    });
  }

  void _handlePedometerWidgetRequest() {
    if (!widget.openPedometerRequest.value) return;
    widget.openPedometerRequest.value = false;
    if (_openingPedometer) return;

    _openingPedometer = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (mounted) await _openPedometer();
      } finally {
        _openingPedometer = false;
      }
    });
  }

  void _handleDayPlannerWidgetRequest() {
    if (!widget.openDayPlannerRequest.value) return;
    widget.openDayPlannerRequest.value = false;
    if (_openingPlanner) return;

    _openingPlanner = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (mounted) await _openDayPlanner();
      } finally {
        _openingPlanner = false;
      }
    });
  }

  void _handleOrbitPulseWidgetRequest() {
    if (!widget.openOrbitPulseRequest.value) return;
    widget.openOrbitPulseRequest.value = false;
    if (_openingPulse) return;

    _openingPulse = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (mounted) await _openOrbitPulse();
      } finally {
        _openingPulse = false;
      }
    });
  }

  Future<void> _openVault({
    bool openAddPassword = false,
    String? copyEntryId,
  }) async {
    await ServiceRoutes.push(
      context,
      OrbitService.vault,
      openAddPassword: openAddPassword,
      copyEntryId: copyEntryId,
    );
    unawaited(OrbitWidgetSyncService.syncAll());
  }

  Future<void> _openPedometer() async {
    await ServiceRoutes.push(context, OrbitService.pedometer);
    unawaited(OrbitWidgetSyncService.syncAll());
  }

  void _handleNoteWidgetRequest() {
    final noteId = widget.openNoteWidgetRequest.value;
    if (noteId == null) return;
    widget.openNoteWidgetRequest.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openNotes(noteId);
    });
  }

  Future<void> _openNotes([String? noteId, bool openNew = false]) async {
    await ServiceRoutes.push(
      context,
      OrbitService.notes,
      noteId: noteId,
      openNewNote: openNew,
    );
    unawaited(OrbitWidgetSyncService.syncAll());
  }

  Future<void> _openSettings() async {
    await ServiceRoutes.push(context, OrbitService.settings);
  }

  Future<void> _openDayPlanner() async {
    await ServiceRoutes.push(context, OrbitService.planner);
    unawaited(OrbitWidgetSyncService.syncAll());
  }

  Future<void> _openPeriodTracker() async {
    await ServiceRoutes.push(context, OrbitService.period);
    unawaited(OrbitWidgetSyncService.syncAll());
  }

  Future<void> _openOrbitPulse() async {
    await ServiceRoutes.push(context, OrbitService.pulse);
    unawaited(OrbitWidgetSyncService.syncAll());
  }

  Future<void> _openOrbitTimer({String? sessionId}) async {
    await ServiceRoutes.push(
      context,
      OrbitService.timer,
      timerSessionId: sessionId,
    );
  }

  Future<void> _openWallet({int initialTab = 0, String? initialAction}) async {
    await ServiceRoutes.push(
      context,
      OrbitService.wallet,
      walletTab: initialTab,
      walletAction: initialAction,
    );
    unawaited(OrbitWidgetSyncService.syncAll());
  }

  Future<void> _openPolaroidCollection() async {
    await ServiceRoutes.push(context, OrbitService.polaroidCollection);
    unawaited(OrbitWidgetSyncService.syncAll());
  }

  Future<void> _openPolaroidCamera() async {
    await ServiceRoutes.push(context, OrbitService.polaroidCapture);
    unawaited(OrbitWidgetSyncService.syncAll());
  }

  Future<void> _openGeoScrapbook() async {
    await ServiceRoutes.push(context, OrbitService.geo);
    unawaited(OrbitWidgetSyncService.syncAll());
  }

  @override
  Widget build(BuildContext context) {
    final authUser = context.watch<AuthUserProvider>();
    final firstName = authUser.displayName.trim().split(RegExp(r'\s+')).first;
    final initial = authUser.displayName.trim().isNotEmpty
        ? authUser.displayName.trim().characters.first.toUpperCase()
        : 'O';
    return Scaffold(
      drawer: _accountDrawer(authUser),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 32),
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF9C87FF), Color(0xFF6251C9)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(15),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x557F67F1),
                        blurRadius: 16,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.all_inclusive_rounded,
                    color: Colors.white,
                    size: 25,
                  ),
                ),
                const SizedBox(width: 11),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ORBIT',
                        style: TextStyle(
                          color: AppTheme.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.6,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'YOUR PERSONAL SPACE',
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _signOut,
                  tooltip: 'Sign out',
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: .055),
                  ),
                  icon: const Icon(Icons.logout_rounded, size: 19),
                ),
                const SizedBox(width: 8),
                Builder(
                  builder: (drawerContext) => InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Scaffold.of(drawerContext).openDrawer(),
                    child: CircleAvatar(
                      radius: 19,
                      backgroundColor: const Color(0xFF2C2741),
                      child: Text(
                        initial,
                        style: const TextStyle(
                          color: Color(0xFFC0B4FF),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 31),
            Text(
              'Good to see you,\n${firstName.isEmpty ? 'traveler' : firstName}.',
              style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 30,
                height: 1.08,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.1,
              ),
            ),
            const SizedBox(height: 9),
            const Text(
              'Your day, with a little more room to breathe.',
              style: TextStyle(
                color: AppTheme.muted,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 22),
            _ServiceGrid(
              services: [
                _ServiceSpec(
                  title: 'Orbit Vault',
                  description: 'Every key, in its own safe orbit.',
                  eyebrow: 'PRIVATE BY DESIGN',
                  action: 'OPEN VAULT',
                  icon: const OrbitVaultIcon(size: 30, color: Colors.white),
                  accent: const Color(0xFFB4A3FF),
                  colors: const [Color(0xFF382A67), Color(0xFF211E39)],
                  onTap: _openVault,
                ),
                _ServiceSpec(
                  title: 'Pedometer',
                  description: 'Find your own everyday rhythm.',
                  eyebrow: 'MOVE AT YOUR PACE',
                  action: 'VIEW ACTIVITY',
                  icon: const Icon(
                    Icons.directions_walk_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                  accent: const Color(0xFF80E4D6),
                  colors: const [Color(0xFF1F514D), Color(0xFF1A2E32)],
                  onTap: _openPedometer,
                ),
                _ServiceSpec(
                  title: 'Notes',
                  description: 'Thoughts worth keeping close.',
                  eyebrow: 'YOUR THOUGHTS, IN ORDER',
                  action: 'OPEN NOTES',
                  icon: const Icon(
                    Icons.edit_note_rounded,
                    color: Colors.white,
                    size: 27,
                  ),
                  accent: const Color(0xFFF2A5D2),
                  colors: const [Color(0xFF5A3152), Color(0xFF302034)],
                  onTap: _openNotes,
                ),
                _ServiceSpec(
                  title: 'Day Planner',
                  description: 'Make room for what matters today.',
                  eyebrow: 'MAKE ROOM FOR TODAY',
                  action: 'PLAN YOUR DAY',
                  icon: const Icon(
                    Icons.calendar_month_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                  accent: const Color(0xFF8DD9FF),
                  colors: const [Color(0xFF294B69), Color(0xFF20273C)],
                  onTap: _openDayPlanner,
                ),
                _ServiceSpec(
                  title: 'Period Tracker',
                  description:
                      'A private space for your cycle and daily notes.',
                  eyebrow: 'YOUR RHYTHM, YOUR DATA',
                  action: 'OPEN TRACKER',
                  icon: const Icon(
                    Icons.favorite_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                  accent: const Color(0xFFE98BB1),
                  colors: const [Color(0xFF4A2E43), Color(0xFF2B1F2E)],
                  onTap: _openPeriodTracker,
                ),
                _ServiceSpec(
                  title: 'Orbit Pulse',
                  description: 'Habits, streaks and goals in a steady rhythm.',
                  eyebrow: 'SMALL REPEATS, QUIET MOMENTUM',
                  action: 'OPEN PULSE',
                  icon: const Icon(
                    Icons.track_changes_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                  accent: const Color(0xFFC7B8FF),
                  colors: const [Color(0xFF342C5A), Color(0xFF202232)],
                  onTap: _openOrbitPulse,
                ),
                _ServiceSpec(
                  title: 'Orbit Timer',
                  description: 'Presets, routines and every countdown at once.',
                  eyebrow: 'GIVE THE MOMENT A SHAPE',
                  action: 'OPEN TIMER',
                  icon: const Icon(
                    Icons.timer_rounded,
                    color: Colors.white,
                    size: 27,
                  ),
                  accent: const Color(0xFF9FC7FF),
                  colors: const [Color(0xFF2C3A66), Color(0xFF1D2138)],
                  onTap: _openOrbitTimer,
                ),
                _ServiceSpec(
                  title: 'Orbit Wallet',
                  description:
                      'Money, budgets, trips and shared tabs in one calm place.',
                  eyebrow: 'EVERY LEDGER IN ORBIT',
                  action: 'OPEN WALLET',
                  icon: const Icon(
                    Icons.account_balance_wallet_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                  accent: const Color(0xFFFFD978),
                  colors: const [Color(0xFF5C4A2C), Color(0xFF262A31)],
                  onTap: _openWallet,
                ),
                _ServiceSpec(
                  title: 'Geo-Scrapbook',
                  description: 'Pin the places that stay with you.',
                  eyebrow: 'A MAP OF YOUR MEMORIES',
                  action: 'OPEN SCRAPBOOK',
                  icon: const Icon(
                    Icons.public_rounded,
                    color: Colors.white,
                    size: 27,
                  ),
                  accent: const Color(0xFF9EE3A2),
                  colors: const [Color(0xFF31563E), Color(0xFF202E2A)],
                  onTap: _openGeoScrapbook,
                ),
                _ServiceSpec(
                  title: 'Polaroid Collection',
                  description:
                      'Your little moments, kept as private collections.',
                  eyebrow: 'LOOK BACK',
                  action: 'OPEN COLLECTION',
                  icon: const Icon(
                    Icons.photo_library_rounded,
                    color: Colors.white,
                    size: 27,
                  ),
                  accent: const Color(0xFFFFA9A0),
                  colors: const [Color(0xFF63383B), Color(0xFF30212B)],
                  onTap: _openPolaroidCollection,
                ),
              ],
            ),
            const SizedBox(height: 21),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
              decoration: BoxDecoration(
                color: const Color(0xFF151721),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFF292B3B)),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.wb_twilight_rounded,
                    color: Color(0xFFFFC58C),
                    size: 20,
                  ),
                  SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      'A quieter place for the things that matter.',
                      style: TextStyle(
                        color: AppTheme.muted,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.auto_awesome_rounded,
                    color: Color(0xFF8A7BCE),
                    size: 15,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _accountDrawer(AuthUserProvider authUser) => Drawer(
    backgroundColor: const Color(0xFF111219),
    child: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 18),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 24,
                  backgroundColor: Color(0xFF2C2741),
                  child: Icon(Icons.person_rounded, color: Color(0xFFC0B4FF)),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        authUser.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        authUser.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFF292B3B), height: 1),
          ListTile(
            leading: const Icon(Icons.settings_rounded, color: AppTheme.muted),
            title: const Text('Settings'),
            subtitle: const Text('Google Drive · backup versions'),
            onTap: () {
              Navigator.pop(context);
              _openSettings();
            },
          ),
          ListTile(
            leading: const Icon(
              Icons.favorite_outline_rounded,
              color: Color(0xFFE98BB1),
            ),
            title: const Text('Period Tracker'),
            subtitle: const Text('Private cycle · symptoms · reminders'),
            onTap: () {
              Navigator.pop(context);
              _openPeriodTracker();
            },
          ),
          ListTile(
            leading: const Icon(
              Icons.track_changes_rounded,
              color: Color(0xFFC7B8FF),
            ),
            title: const Text('Orbit Pulse'),
            subtitle: const Text('Habits · streaks · goals · widget'),
            onTap: () {
              Navigator.pop(context);
              _openOrbitPulse();
            },
          ),
          ListTile(
            leading: const Icon(
              Icons.cloud_upload_outlined,
              color: AppTheme.teal,
            ),
            title: const Text('Backup & restore'),
            subtitle: const Text('Google Drive · versions · backup toolkit'),
            onTap: () {
              Navigator.pop(context);
              _openSettings();
            },
          ),
          const Spacer(),
          ListTile(
            leading: const Icon(Icons.logout_rounded),
            title: const Text('Sign out'),
            onTap: _signOut,
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

class _ServiceSpec {
  const _ServiceSpec({
    required this.title,
    required this.description,
    required this.eyebrow,
    required this.action,
    required this.icon,
    required this.accent,
    required this.colors,
    required this.onTap,
  });

  final String title;
  final String description;
  final String eyebrow;
  final String action;
  final Widget icon;
  final Color accent;
  final List<Color> colors;
  final VoidCallback onTap;
}

/// Responsive service grid. Phones show two columns, wider tablets and
/// foldables expand to three or four. It replaces the old fixed vertical stack.
class _ServiceGrid extends StatelessWidget {
  const _ServiceGrid({required this.services});

  final List<_ServiceSpec> services;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 920
            ? 4
            : width >= 640
            ? 3
            : width >= 320
            ? 2
            : 1;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          itemCount: services.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            mainAxisExtent: columns == 1 ? 132 : 158,
          ),
          itemBuilder: (context, index) =>
              _ServiceTile(spec: services[index], wide: columns == 1),
        );
      },
    );
  }
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({required this.spec, required this.wide});

  final _ServiceSpec spec;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(22);
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: spec.onTap,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: spec.colors,
            ),
            borderRadius: radius,
            border: Border.all(color: spec.accent.withValues(alpha: .22)),
            boxShadow: [
              BoxShadow(
                color: spec.colors.first.withValues(alpha: .20),
                blurRadius: 18,
                offset: const Offset(0, 9),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              children: [
                Positioned(
                  right: -30,
                  top: -46,
                  child: Container(
                    width: 128,
                    height: 128,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: spec.accent.withValues(alpha: .10),
                        width: 1.2,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: Opacity(opacity: .88, child: spec.icon),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 13, 12, 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 30),
                        child: Text(
                          spec.eyebrow,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: spec.accent.withValues(alpha: .88),
                            fontSize: wide ? 8 : 6.8,
                            fontWeight: FontWeight.w900,
                            letterSpacing: wide ? 1.2 : .7,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        spec.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: wide ? 18 : 15,
                          height: 1.02,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.4,
                        ),
                      ),
                      if (wide || spec.title.length < 14) ...[
                        const SizedBox(height: 4),
                        Text(
                          spec.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .66),
                            fontSize: wide ? 11 : 9.2,
                            height: 1.28,
                          ),
                        ),
                      ],
                      const Spacer(),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              spec.action,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: wide ? 8 : 6.8,
                                fontWeight: FontWeight.w900,
                                letterSpacing: .7,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            color: Colors.white,
                            size: 12,
                          ),
                        ],
                      ),
                    ],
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
