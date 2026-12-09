import 'package:flutter_test/flutter_test.dart';
import 'package:network_tools/core/utils/oui_lookup.dart';

void main() {
  test('OuiLookup resolves known router and device MAC prefixes', () {
    expect(OuiLookup.lookup('c8:3a:35:11:22:33'), 'Tenda');
    expect(OuiLookup.lookup('B0-4E-26-AA-BB-CC'), 'TP-Link');
    expect(OuiLookup.lookup('34:60:f9:70:f7:aa'), 'TP-Link');
    expect(OuiLookup.lookup('b4:0f:3b:f0:c8:44'), 'Tenda');
    expect(OuiLookup.lookup('00:11:22:33:44:55'), isNull);
  });
}
