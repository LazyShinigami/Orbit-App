import 'package:flutter/material.dart';

import '../../screens/backup_toolkit_screen.dart';
import '../../screens/day_planner_screen.dart';
import '../../screens/geo_scrapbook_screen.dart';
import '../../screens/notes_screen.dart';
import '../../screens/orbit_pulse_screen.dart';
import '../../screens/orbit_timer_screen.dart';
import '../../screens/orbit_vault_feature_screen.dart';
import '../../screens/orbit_wallet_screen.dart';
import '../../screens/pedometer_screen.dart';
import '../../screens/period_tracker_screen.dart';
import '../../screens/polaroid_camera_screen.dart';
import '../../screens/polaroid_collection_screen.dart';
import '../../screens/settings_screen.dart';

/// Every top-level service route is defined once so the home grid, settings
/// and widget deep links cannot drift apart.
enum OrbitService {
  vault,
  notes,
  pedometer,
  planner,
  period,
  pulse,
  timer,
  wallet,
  geo,
  polaroidCollection,
  polaroidCapture,
  backupToolkit,
  settings,
}

class ServiceRoutes {
  const ServiceRoutes._();

  static Route<void> build(
    OrbitService service, {
    String? noteId,
    bool openNewNote = false,
    bool openAddPassword = false,
    String? copyEntryId,
    String? timerSessionId,
    int walletTab = 0,
    String? walletAction,
  }) {
    return switch (service) {
      OrbitService.vault => MaterialPageRoute<void>(
        builder: (_) => OrbitVaultFeatureScreen(
          openAddPassword: openAddPassword,
          copyEntryId: copyEntryId,
        ),
      ),
      OrbitService.notes => MaterialPageRoute<void>(
        builder: (_) =>
            NotesScreen(initialNoteId: noteId, openNew: openNewNote),
      ),
      OrbitService.pedometer => MaterialPageRoute<void>(
        builder: (_) => const PedometerScreen(),
      ),
      OrbitService.planner => MaterialPageRoute<void>(
        builder: (_) => const DayPlannerScreen(),
      ),
      OrbitService.period => MaterialPageRoute<void>(
        builder: (_) => const PeriodTrackerScreen(),
      ),
      OrbitService.pulse => MaterialPageRoute<void>(
        builder: (_) => const OrbitPulseScreen(),
      ),
      OrbitService.timer => MaterialPageRoute<void>(
        builder: (_) => OrbitTimerScreen(initialSessionId: timerSessionId),
      ),
      OrbitService.wallet => MaterialPageRoute<void>(
        builder: (_) => OrbitWalletScreen(
          initialTab: walletTab,
          initialAction: walletAction,
        ),
      ),
      OrbitService.geo => MaterialPageRoute<void>(
        builder: (_) => const GeoScrapbookScreen(),
      ),
      OrbitService.polaroidCollection => MaterialPageRoute<void>(
        builder: (_) => const PolaroidCollectionScreen(),
      ),
      OrbitService.polaroidCapture => MaterialPageRoute<void>(
        builder: (_) => const PolaroidCameraScreen(),
      ),
      OrbitService.backupToolkit => MaterialPageRoute<void>(
        builder: (_) => const BackupToolkitScreen(),
      ),
      OrbitService.settings => MaterialPageRoute<void>(
        builder: (_) => const SettingsScreen(),
      ),
    };
  }

  static Future<void> push(
    BuildContext context,
    OrbitService service, {
    String? noteId,
    bool openNewNote = false,
    bool openAddPassword = false,
    String? copyEntryId,
    String? timerSessionId,
    int walletTab = 0,
    String? walletAction,
  }) {
    return Navigator.of(context).push<void>(
      build(
        service,
        noteId: noteId,
        openNewNote: openNewNote,
        openAddPassword: openAddPassword,
        copyEntryId: copyEntryId,
        timerSessionId: timerSessionId,
        walletTab: walletTab,
        walletAction: walletAction,
      ),
    );
  }
}
