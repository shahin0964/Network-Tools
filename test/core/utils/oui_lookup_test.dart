import 'package:flutter_test/flutter_test.dart';
import 'package:network_tools/core/utils/oui_lookup.dart';

void main() {
  test('OuiLookup resolves known router and device MAC prefixes', () {
    expect(OuiLookup.lookup('c8:3a:35:11:22:33'), 'Tenda');
    expect(OuiLookup.lookup('B0-4E-26-AA-BB-CC'), 'TP-Link');
    expect(OuiLookup.lookup('00:11:22:33:44:55'), isNull);
  });
}
