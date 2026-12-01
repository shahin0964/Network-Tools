import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/storage/database_helper.dart';

class HistoryEntry {
  const HistoryEntry({
    required this.id,
    required this.toolType,
    required this.target,
    required this.summary,
    required this.payloadJson,
    required this.status,
    required this.createdAt,
  });

  final int id;
  final String toolType;
  final String target;
  final String summary;
  final String payloadJson;
  final String status;
  final DateTime createdAt;

  Map<String, dynamic> toMap() => {
        'id': id,
        'tool_type': toolType,
        'target': target,
        'summary': summary,
        'status': status,
        'created_at': createdAt.toIso8601String(),
        'payload_json': payloadJson,
      };
}

final historyRepositoryProvider = Provider<HistoryRepository>((ref) {
  return HistoryRepository(ref.watch(databaseHelperProvider));
});

class HistoryRepository {
  HistoryRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;

  Future<void> record({
    required String toolType,
    required String target,
    required String summary,
    required Object payload,
    String status = 'success',
  }) async {
    final db = await _dbHelper.database;
    await db.insert('diagnostic_history', {
      'tool_type': toolType,
      'target': target,
      'summary': summary,
      'payload_json': jsonEncode(payload),
      'status': status,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<List<HistoryEntry>> fetchRecent({int limit = 100}) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'diagnostic_history',
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows
        .map((r) => HistoryEntry(
              id: r['id'] as int,
              toolType: r['tool_type'] as String,
              target: r['target'] as String,
              summary: r['summary'] as String,
              payloadJson: r['payload_json'] as String,
              status: r['status'] as String,
              createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
            ))
        .toList();
  }

  Future<void> deleteById(int id) async {
    final db = await _dbHelper.database;
    await db.delete('diagnostic_history', where: 'id = ?', whereArgs: [id]);
  }
}
