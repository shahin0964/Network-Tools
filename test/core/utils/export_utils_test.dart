import 'package:flutter_test/flutter_test.dart';
import 'package:network_tools/core/utils/export_utils.dart';

void main() {
  group('ExportUtils', () {
    test('escapes commas and quotes in CSV', () {
      final csv = ExportUtils.toCsv([
        {'tool': 'Ping', 'summary': 'ok, "fast"'},
      ]);
      expect(csv, contains('"ok, ""fast"""'));
    });

    test('formats plain text report with header and fields', () {
      final txt = ExportUtils.toPlainTextReport(
        title: 'Test Report',
        fields: {'Count': '1'},
        body: 'Sample line',
      );
      expect(txt, contains('=== Test Report ==='));
      expect(txt, contains('Count: 1'));
      expect(txt, contains('Sample line'));
    });
  });
}
