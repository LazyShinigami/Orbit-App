import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'app/app.dart';
import 'app/app_preferences.dart';
import 'firebase_options.dart';
import 'services/day_planner_widget_service.dart';
import 'services/pulse_widget_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await AppPreferences.instance.load();
  final addPasswordRequest = ValueNotifier(false);
  const EventChannel(
    'com.orbitvault.app/widget',
  ).receiveBroadcastStream().listen((action) {
    if (action == 'addPassword') addPasswordRequest.value = true;
  });
  final openPedometerRequest = ValueNotifier(false);
  const EventChannel(
    'com.orbitvault.app/pedometer/widget',
  ).receiveBroadcastStream().listen((action) {
    if (action == 'openPedometer') openPedometerRequest.value = true;
  });
  final openNoteWidgetRequest = ValueNotifier<String?>(null);
  const EventChannel(
    'com.orbitvault.app/notes/widget',
  ).receiveBroadcastStream().listen((noteId) {
    if (noteId is String && noteId.isNotEmpty) {
      openNoteWidgetRequest.value = noteId;
    }
  });
  final openDayPlannerRequest = ValueNotifier(false);
  DayPlannerWidgetService.changes.listen((action) {
    if (action == 'openDayPlanner') openDayPlannerRequest.value = true;
  });
  final openOrbitPulseRequest = ValueNotifier(false);
  PulseWidgetService.changes.listen((action) {
    if (action == 'openOrbitPulse') openOrbitPulseRequest.value = true;
  });
  runApp(
    VaultApp(
      addPasswordRequest: addPasswordRequest,
      openPedometerRequest: openPedometerRequest,
      openNoteWidgetRequest: openNoteWidgetRequest,
      openDayPlannerRequest: openDayPlannerRequest,
      openOrbitPulseRequest: openOrbitPulseRequest,
    ),
  );
}
