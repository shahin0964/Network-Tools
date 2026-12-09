import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/storage/database_helper.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../shared/widgets/network_wave_scaffold.dart';

class _AppLogItem {
  const _AppLogItem({
    required this.category,
    required this.title,
    required this.detail,
    required this.timestampMs,
  });

  final String category; // NETWORK | DIAGNOSTIC | VPN
  final String title;
  final String detail;
  final int timestampMs;
}

class LogServerScreen extends ConsumerStatefulWidget {
  const LogServerScreen({super.key});

  @override
  ConsumerState<LogServerScreen> createState() => _LogServerScreenState();
}

class _LogServerScreenState extends ConsumerState<LogServerScreen> {
  String _filter = 'ALL'; // ALL | NETWORK | DIAGNOSTIC | VPN
  bool _loading = true;
  List<_AppLogItem> _logs = const [];

  @override
  void initState() {
    super.initState();
    _loadLogs();
  }

  Future<void> _loadLogs() async {
    setState(() => _loading = true);
    try {
      final db = await ref.read(databaseHelperProvider).database;
      final items = <_AppLogItem>[];

      final events = await db.query('monitor_events', orderBy: 'created_at DESC', limit: 200);
      for (final row in events) {
        items.add(
          _AppLogItem(
            category: 'NETWORK',
            title: '${row['event_type'] ?? 'EVENT'} → ${row['network_type'] ?? 'Unknown'}',
            detail: (row['details'] as String?) ?? '',
            timestampMs: (row['created_at'] as int?) ?? 0,
          ),
        );
      }

      final history = await db.query('diagnostic_history', orderBy: 'created_at DESC', limit: 200);
      for (final row in history) {
        items.add(
          _AppLogItem(
            category: 'DIAGNOSTIC',
            title: '${row['tool_type'] ?? 'Tool'} • ${row['target'] ?? ''}',
            detail: '${row['summary'] ?? ''} [${row['status'] ?? ''}]',
            timestampMs: (row['created_at'] as int?) ?? 0,
          ),
        );
      }

      try {
        final sessions = await db.query('vpn_sessions', orderBy: 'started_at DESC', limit: 100);
        for (final row in sessions) {
          items.add(
            _AppLogItem(
              category: 'VPN',
              title: 'VPN ${row['mode'] ?? 'ALL'} • ${row['target_app'] ?? 'All Apps'}',
              detail: 'Flows: ${row['flow_count'] ?? 0} • RX: ${row['bytes_rx'] ?? 0} B • TX: ${row['bytes_tx'] ?? 0} B',
              timestampMs: (row['started_at'] as int?) ?? 0,
            ),
          );
        }
      } catch (_) {}

      items.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
      if (mounted) {
        setState(() {
          _logs = items;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _buildPlainText(List<_AppLogItem> list) {
    final buf = StringBuffer('Network Tools — App Log Server Export\n');
    buf.writeln('Generated: ${DateTime.now().toIso8601String()}');
    buf.writeln('Entries: ${list.length}\n');
    for (final l in list) {
      final ts = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.fromMillisecondsSinceEpoch(l.timestampMs));
      buf.writeln('[$ts] [${l.category}] ${l.title}${l.detail.isNotEmpty ? ' | ${l.detail}' : ''}');
    }
    return buf.toString();
  }

  Future<void> _exportLogs(List<_AppLogItem> list) async {
    if (list.isEmpty) return;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/network_tools_logs_${DateTime.now().millisecondsSinceEpoch}.txt');
    await file.writeAsString(_buildPlainText(list));
    await Share.shareXFiles([XFile(file.path)], subject: 'Network Tools App Logs');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF161B22) : Colors.white;
    final filtered = _filter == 'ALL' ? _logs : _logs.where((e) => e.category == _filter).toList();

    return Scaffold(
      body: AppWaveBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
                child: Row(
                  children: [
                    Material(
                      color: cardBg,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).pop(),
                        child: const SizedBox(
                          height: 38,
                          width: 38,
                          child: Icon(Icons.arrow_back_rounded, color: AppBrandColors.blue, size: 20),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Log Server (${filtered.length})',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: isDark ? Colors.white : AppBrandColors.navy,
                            ),
                          ),
                          Text(
                            'All connection, diagnostic & VPN logs',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Material(
                      color: cardBg,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: _buildPlainText(filtered)));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Logs copied to clipboard')),
                          );
                        },
                        child: const SizedBox(
                          height: 36,
                          width: 36,
                          child: Icon(Icons.copy_rounded, color: AppBrandColors.blue, size: 18),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Material(
                      color: cardBg,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _exportLogs(filtered),
                        child: const SizedBox(
                          height: 36,
                          width: 36,
                          child: Icon(Icons.ios_share_rounded, color: AppBrandColors.blue, size: 18),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Material(
                      color: cardBg,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _loadLogs,
                        child: const SizedBox(
                          height: 36,
                          width: 36,
                          child: Icon(Icons.refresh_rounded, color: AppBrandColors.blue, size: 18),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Row(
                  children: [
                    for (final f in const [
                      ('ALL', 'All'),
                      ('NETWORK', 'Network'),
                      ('DIAGNOSTIC', 'Tools'),
                      ('VPN', 'VPN'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: ChoiceChip(
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            label: Center(child: Text(f.$2, style: const TextStyle(fontSize: 11.5))),
                            selected: _filter == f.$1,
                            onSelected: (_) => setState(() => _filter = f.$1),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : filtered.isEmpty
                        ? Center(
                            child: Text(
                              'No logs recorded yet.',
                              style: TextStyle(color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, index) {
                              final item = filtered[index];
                              final ts = DateFormat('MMM d, HH:mm:ss')
                                  .format(DateTime.fromMillisecondsSinceEpoch(item.timestampMs));
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: isDark ? const Color(0xFF28303D) : Colors.white,
                                    width: 1.5,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        StatusBadge(
                                          label: item.category,
                                          tone: item.category == 'NETWORK'
                                              ? BadgeTone.info
                                              : item.category == 'VPN'
                                                  ? BadgeTone.success
                                                  : BadgeTone.neutral,
                                        ),
                                        const Spacer(),
                                        Text(
                                          ts,
                                          style: TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 11,
                                            color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      item.title,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                        color: isDark ? Colors.white : AppBrandColors.navy,
                                      ),
                                    ),
                                    if (item.detail.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        item.detail,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
