import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../screens/home_screen.dart';
import '../screens/login_screen.dart';
import '../theme/app_theme.dart';
import 'auth_service.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({
    super.key,
    required this.auth,
    required this.addPasswordRequest,
    required this.openPedometerRequest,
    required this.openNoteWidgetRequest,
    required this.openDayPlannerRequest,
    required this.openOrbitPulseRequest,
  });

  final AuthService auth;
  final ValueNotifier<bool> addPasswordRequest;
  final ValueNotifier<bool> openPedometerRequest;
  final ValueNotifier<String?> openNoteWidgetRequest;
  final ValueNotifier<bool> openDayPlannerRequest;
  final ValueNotifier<bool> openOrbitPulseRequest;

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: auth.authStateChanges,
    initialData: auth.currentUser,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _AuthStartupError(
          message:
              'We couldn’t connect to Orbit. Check your connection and try again.',
        );
      }
      if (snapshot.connectionState == ConnectionState.waiting &&
          !snapshot.hasData) {
        return const _AuthLoading();
      }
      final user = snapshot.data;
      if (user == null) return LoginScreen(auth: auth);
      return HomeScreen(
        addPasswordRequest: addPasswordRequest,
        openPedometerRequest: openPedometerRequest,
        openNoteWidgetRequest: openNoteWidgetRequest,
        openDayPlannerRequest: openDayPlannerRequest,
        openOrbitPulseRequest: openOrbitPulseRequest,
      );
    },
  );
}

class _AuthLoading extends StatelessWidget {
  const _AuthLoading();
  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(child: CircularProgressIndicator(color: AppTheme.teal)),
  );
}

class _AuthStartupError extends StatelessWidget {
  const _AuthStartupError({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Text(message, textAlign: TextAlign.center),
      ),
    ),
  );
}
