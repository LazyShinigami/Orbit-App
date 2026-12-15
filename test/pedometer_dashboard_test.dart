import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_vault/screens/pedometer_screen.dart';

void main() {
  testWidgets('dashboard shows the step goal ring and requested metrics', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              child: PedometerDashboardCard(
                steps: 6500,
                stepsAvailable: true,
                goal: 10000,
                progress: 0.65,
                distance: '4.9 km',
                screenTime: '2h 30m',
                tracking: true,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('65%'), findsOneWidget);
    expect(find.text('STEPS'), findsOneWidget);
    expect(find.text('DISTANCE'), findsOneWidget);
    expect(find.text('SCREEN TIME'), findsOneWidget);
    expect(find.text('4.9 km'), findsOneWidget);
    expect(find.text('2h 30m'), findsOneWidget);
  });

  testWidgets('unavailable sources are shown without fabricated zeroes', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              child: PedometerDashboardCard(
                steps: 0,
                stepsAvailable: false,
                goal: 10000,
                progress: 0,
                distance: '--',
                screenTime: '--',
                tracking: false,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('--'), findsNWidgets(4));
  });
}
