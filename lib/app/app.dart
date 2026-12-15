import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';

import '../auth/auth_gate.dart';
import '../auth/auth_service.dart';
import '../auth/auth_user_provider.dart';
import '../theme/app_theme.dart';
import 'app_preferences.dart';

class VaultApp extends StatelessWidget {
  const VaultApp({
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
  Widget build(BuildContext context) {
    final auth = AuthService();
    return ChangeNotifierProvider<AppPreferences>.value(
      value: AppPreferences.instance,
      child: MaterialApp(
        title: 'Orbit',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark,
        builder: (context, navigator) {
          final preferences = context.watch<AppPreferences>();
          final systemScale = MediaQuery.textScalerOf(context).scale(1);
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(
                systemScale * preferences.textScale,
              ),
            ),
            child: StreamBuilder<User?>(
              stream: auth.authStateChanges,
              initialData: auth.currentUser,
              builder: (context, snapshot) {
                final user = snapshot.data;
                final appNavigator = navigator ?? const SizedBox.shrink();
                if (user == null) return appNavigator;
                return ChangeNotifierProvider<AuthUserProvider>(
                  key: ValueKey(user.uid),
                  create: (_) => AuthUserProvider(user),
                  child: appNavigator,
                );
              },
            ),
          );
        },
        home: AuthGate(
          auth: auth,
          addPasswordRequest: addPasswordRequest,
          openPedometerRequest: openPedometerRequest,
          openNoteWidgetRequest: openNoteWidgetRequest,
          openDayPlannerRequest: openDayPlannerRequest,
          openOrbitPulseRequest: openOrbitPulseRequest,
        ),
      ),
    );
  }
}
