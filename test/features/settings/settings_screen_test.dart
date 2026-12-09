import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_tools/features/settings/presentation/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('SettingsScreen renders theme and privacy controls', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Live Speed Notification'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Privacy Policy & Transparency'), 200);
    expect(find.text('Privacy Policy & Transparency'), findsOneWidget);
  });
}
