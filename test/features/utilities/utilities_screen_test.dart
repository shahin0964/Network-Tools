import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_tools/features/utilities/presentation/utilities_screen.dart';

void main() {
  testWidgets('UtilitiesScreen renders Subnet/CIDR breakdown and switches tabs', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: UtilitiesScreen()));
    expect(find.text('IPv4 Subnet Breakdown'), findsOneWidget);
    expect(find.text('192.168.1.0'), findsOneWidget);

    await tester.tap(find.text('Base64'));
    await tester.pumpAndSettle();
    expect(find.text('TmV0d29yayBUb29scw=='), findsOneWidget);
  });
}
