import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:orbit_vault/widgets/orbit_vault_icon.dart';

void main() {
  testWidgets('Orbit vault icon renders', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: OrbitVaultIcon())),
      ),
    );

    expect(find.byType(OrbitVaultIcon), findsOneWidget);
  });
}
