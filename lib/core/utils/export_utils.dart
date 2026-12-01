import 'dart:convert';

abstract final class ExportUtils {
  static String toJsonPretty(Object data) {
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  static String toCsv(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return '';
    final headers = rows.first.keys.toList();
    final buf = StringBuffer();
    buf.writeln(headers.map(_escapeCsv).join(','));
    for (final row in rows) {
      buf.writeln(headers.map((h) => _escapeCsv('${row[h] ?? ''}')).join(','));
    }
    return buf.toString();
  }

  static String _escapeCsv(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String toPlainTextReport({
    required String title,
    required Map<String, String> fields,
    String? body,
  }) {
    final buf = StringBuffer()
      ..writeln('=== $title ===')
      ..writeln('Generated: ${DateTime.now().toIso8601String()}')
      ..writeln('');
    for (final entry in fields.entries) {
      buf.writeln('${entry.key}: ${entry.value}');
    }
    if (body != null && body.trim().isNotEmpty) {
      buf
        ..writeln('')
        ..writeln(body);
    }
    return buf.toString();
  }
}
