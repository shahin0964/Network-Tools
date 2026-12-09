import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/utils/export_utils.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../shared/widgets/network_wave_scaffold.dart';
import '../data/history_repository.dart';

final historyListProvider = FutureProvider.autoDispose<List<HistoryEntry>>((ref) {
  return ref.watch(historyRepositoryProvider).fetchRecent();
});

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  Future<void> _export(BuildContext context, List<HistoryEntry> entries, String format) async {
    if (entries.isEmpty) return;
    final String content;
    final String ext;
    if (format == 'json') {
      content = ExportUtils.toJsonPretty(entries.map((e) => e.toMap()).toList());
      ext = 'json';
    } else if (format == 'csv') {
      content = ExportUtils.toCsv(entries.map((e) => e.toMap()).toList());
      ext = 'csv';
    } else {
      final buf = StringBuffer();
      for (final e in entries) {
        buf.writeln('[${e.createdAt.toIso8601String()}] ${e.toolType} (${e.target}) -> ${e.summary}');
      }
      content = ExportUtils.toPlainTextReport(
        title: 'Network Tools Diagnostic History',
        fields: {'Total Records': '${entries.length}'},
        body: buf.toString(),
      );
      ext = 'txt';
    }

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/network_tools_report_${DateTime.now().millisecondsSinceEpoch}.$ext');
    await file.writeAsString(content);
    await Share.shareXFiles([XFile(file.path)], subject: 'Network Tools Report ($ext)');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncHistory = ref.watch(historyListProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final btnBg = isDark ? const Color(0xFF161B22) : Colors.white;

    return Scaffold(
      extendBody: true,
      body: AppWaveBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              NetworkPageHeader(
                icon: Icons.history_rounded,
                titleFirst: 'Diagnostic',
                titleSecond: 'History',
                subtitle: 'Saved scans, pings & exportable reports',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Material(
                      color: btnBg,
                      shape: const CircleBorder(),
                      elevation: 3,
                      shadowColor: AppBrandColors.blue.withValues(alpha: 0.15),
                      child: PopupMenuButton<String>(
                        icon: const Icon(Icons.ios_share_rounded, color: AppBrandColors.blue, size: 20),
                        tooltip: 'Export Report',
                        onSelected: (fmt) {
                          final list = asyncHistory.valueOrNull ?? const [];
                          _export(context, list, fmt);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'txt', child: Text('Export as TXT')),
                          PopupMenuItem(value: 'csv', child: Text('Export as CSV')),
                          PopupMenuItem(value: 'json', child: Text('Export as JSON')),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: btnBg,
                      shape: const CircleBorder(),
                      elevation: 3,
                      shadowColor: AppBrandColors.blue.withValues(alpha: 0.15),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => ref.invalidate(historyListProvider),
                        child: const SizedBox(
                          height: 40,
                          width: 40,
                          child: Icon(Icons.refresh_rounded, color: AppBrandColors.blue, size: 22),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: asyncHistory.when(
                  loading: () => const StateLoadingView(message: 'Loading diagnostic history...'),
                  error: (err, _) => StateErrorView(
                    message: err.toString(),
                    onRetry: () => ref.invalidate(historyListProvider),
                  ),
                  data: (entries) {
                    if (entries.isEmpty) {
                      return const StateEmptyView(
                        icon: Icons.history_rounded,
                        title: 'No Diagnostic History',
                        subtitle: 'Run Ping, DNS, Speed Test, LAN Scan, or Port Scan to record results here.',
                      );
                    }
                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 105),
                      itemCount: entries.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = entries[index];
                        final time = DateFormat('MMM d, HH:mm:ss').format(item.createdAt);
                        return Card(
                          child: ListTile(
                            title: Text('${item.toolType} • ${item.target}', style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text('${item.summary}\n$time'),
                            isThreeLine: true,
                            trailing: StatusBadge(
                              label: item.status.toUpperCase(),
                              tone: item.status == 'success' ? BadgeTone.success : BadgeTone.warning,
                            ),
                          ),
                        );
                      },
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
