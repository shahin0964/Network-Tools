import 'dart:async';
import 'dart:math';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/platform/native_channel.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../../diagnostics/data/diagnostics_repository.dart';
import '../../history/data/history_repository.dart';
import '../../network_info/data/network_info_repository.dart';
import '../../wifi/data/wifi_repository.dart';
import '../../wifi/domain/wifi_models.dart';

final dashboardProvider = FutureProvider.autoDispose((ref) async {
  final netRepo = ref.watch(networkInfoRepositoryProvider);
  final wifiRepo = ref.watch(wifiRepositoryProvider);
  final historyRepo = ref.watch(historyRepositoryProvider);

  final net = await netRepo.fetchFullSnapshot(includePublicIp: true);
  WifiConnectionDetails? wifi;
  try {
    wifi = await wifiRepo.getConnectionDetails();
  } catch (_) {}
  List<HistoryEntry> recent = const [];
  try {
    recent = await historyRepo.fetchRecent(limit: 3);
  } catch (_) {}

  return (net: net, wifi: wifi, recent: recent);
});

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  double? _routerRttMs;
  double? _internetRttMs;
  Timer? _hopTimer;
  StreamSubscription<Map<String, dynamic>>? _trafficSub;

  int? _prevRx;
  int? _prevTx;
  int? _prevTsMs;
  double _dlKbps = 0;
  double _ulKbps = 0;
  final List<double> _dlHistory = [];
  final List<double> _ulHistory = [];

  final Map<String, double?> _serviceDots = {
    'CF': null,
    'GO': null,
    'FA': null,
    'DC': null,
    'GH': null,
    'CG': null,
  };

  @override
  void initState() {
    super.initState();
    _probeTopology();
    _hopTimer = Timer.periodic(const Duration(seconds: 3), (_) => _probeTopology());
    _trafficSub = ref.read(nativeChannelProvider).monitorStream().listen((data) {
      if (!mounted) return;
      final rx = data['totalRxBytes'] as int?;
      final tx = data['totalTxBytes'] as int?;
      final ts = data['timestampMs'] as int?;
      if (rx != null && tx != null && ts != null) {
        if (_prevRx != null && _prevTx != null && _prevTsMs != null && ts > _prevTsMs!) {
          final dtSec = (ts - _prevTsMs!) / 1000.0;
          final dKbs = max(0, rx - _prevRx!) / 1024.0 / dtSec;
          final uKbs = max(0, tx - _prevTx!) / 1024.0 / dtSec;
          setState(() {
            _dlKbps = dKbs;
            _ulKbps = uKbs;
            _dlHistory.add(dKbs);
            _ulHistory.add(uKbs);
            if (_dlHistory.length > 25) _dlHistory.removeAt(0);
            if (_ulHistory.length > 25) _ulHistory.removeAt(0);
          });
        }
        _prevRx = rx;
        _prevTx = tx;
        _prevTsMs = ts;
      }
    });
  }

  @override
  void dispose() {
    _hopTimer?.cancel();
    _trafficSub?.cancel();
    super.dispose();
  }

  Future<void> _probeTopology() async {
    final dash = ref.read(dashboardProvider).valueOrNull;
    final gateway = dash?.net.gateway;
    final diag = ref.read(diagnosticsRepositoryProvider);
    final dio = ref.read(dioProvider);

    double? routerMs;
    if (gateway != null && gateway.isNotEmpty) {
      try {
        final p = await diag.pingOnce(gateway, 1, timeoutMs: 1000);
        if (p.success) routerMs = p.rttMs;
      } catch (_) {}
    }

    double? netMs;
    try {
      final p = await diag.pingOnce('1.1.1.1', 1, timeoutMs: 1200);
      if (p.success) netMs = p.rttMs;
    } catch (_) {}

    final quickUrls = {
      'CF': '1.1.1.1',
      'GO': '8.8.8.8',
      'FA': 'https://facebook.com',
      'DC': 'https://discord.com',
      'GH': 'https://github.com',
      'CG': 'https://chatgpt.com',
    };

    for (final entry in quickUrls.entries) {
      try {
        if (!entry.value.startsWith('http')) {
          final p = await diag.pingOnce(entry.value, 1, timeoutMs: 1000);
          _serviceDots[entry.key] = p.success ? p.rttMs : null;
        } else {
          final sw = Stopwatch()..start();
          await dio.head<dynamic>(entry.value);
          sw.stop();
          _serviceDots[entry.key] = sw.elapsedMilliseconds.toDouble();
        }
      } catch (_) {
        _serviceDots[entry.key] = null;
      }
    }

    if (mounted) {
      setState(() {
        _routerRttMs = routerMs;
        _internetRttMs = netMs;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dashAsync = ref.watch(dashboardProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Network Tools', style: TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.invalidate(dashboardProvider);
              _probeTopology();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(dashboardProvider);
          await ref.read(dashboardProvider.future);
          await _probeTopology();
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            dashAsync.when(
              loading: () => const InfoCard(
                title: 'Connection Posture',
                children: [Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))],
              ),
              error: (err, _) => InfoCard(
                title: 'Connection Posture',
                trailing: const StatusBadge(label: 'Error', tone: BadgeTone.error),
                children: [Text(err.toString())],
              ),
              data: (data) => Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: scheme.outline),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      scheme.primary.withValues(alpha: 0.12),
                      scheme.secondary.withValues(alpha: 0.06),
                      theme.cardTheme.color ?? scheme.surfaceContainerLow,
                    ],
                  ),
                ),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          data.net.networkType == 'Wi-Fi' ? Icons.wifi_rounded : Icons.cell_tower_rounded,
                          size: 20,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            data.wifi?.ssid ?? (data.net.isConnected ? data.net.networkType : 'Disconnected'),
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        StatusBadge(
                          label: data.net.isConnected ? '${data.net.networkType} • Online' : 'Offline',
                          tone: data.net.isConnected ? BadgeTone.success : BadgeTone.error,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        _HopNode(
                          icon: Icons.smartphone_rounded,
                          title: 'Device',
                          sub: data.net.localIpv4 ?? '—',
                        ),
                        _HopLink(ms: _routerRttMs),
                        _HopNode(
                          icon: Icons.router_rounded,
                          title: 'Gateway',
                          sub: data.net.gateway ?? '—',
                        ),
                        _HopLink(ms: _internetRttMs),
                        _HopNode(
                          icon: Icons.public_rounded,
                          title: data.net.publicIp?.isp ?? 'Internet',
                          sub: data.net.publicIp?.ipv4 ?? (data.net.isConnected ? '—' : 'Offline'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        _MiniMetric(
                          label: 'Signal',
                          value: data.wifi?.rssiDbm != null ? '${data.wifi!.rssiDbm} dBm' : '—',
                        ),
                        const SizedBox(width: 8),
                        _MiniMetric(
                          label: 'Link Speed',
                          value: data.wifi?.linkSpeedMbps != null ? '${data.wifi!.linkSpeedMbps} Mbps' : '—',
                        ),
                        const SizedBox(width: 8),
                        _MiniMetric(
                          label: 'DNS',
                          value: data.net.dnsServers.isNotEmpty ? data.net.dnsServers.first : '—',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            InfoCard(
              title: 'Live Traffic',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _RatePill(label: 'D', value: _formatRate(_dlKbps), color: scheme.primary),
                  const SizedBox(width: 6),
                  _RatePill(label: 'U', value: _formatRate(_ulKbps), color: scheme.secondary),
                ],
              ),
              children: [
                SizedBox(
                  height: 115,
                  child: _dlHistory.length < 2
                      ? const Center(child: Text('Listening for live traffic...'))
                      : LineChart(
                          LineChartData(
                            minY: 0,
                            gridData: const FlGridData(show: true, drawVerticalLine: false),
                            borderData: FlBorderData(show: false),
                            titlesData: const FlTitlesData(
                              topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 36)),
                            ),
                            lineBarsData: [
                              LineChartBarData(
                                spots: [for (var i = 0; i < _dlHistory.length; i++) FlSpot(i.toDouble(), _dlHistory[i])],
                                isCurved: true,
                                dotData: const FlDotData(show: false),
                                barWidth: 2.5,
                                color: scheme.primary,
                                belowBarData: BarAreaData(
                                  show: true,
                                  color: scheme.primary.withValues(alpha: 0.14),
                                ),
                              ),
                              LineChartBarData(
                                spots: [for (var i = 0; i < _ulHistory.length; i++) FlSpot(i.toDouble(), _ulHistory[i])],
                                isCurved: true,
                                dotData: const FlDotData(show: false),
                                barWidth: 2.0,
                                color: scheme.secondary,
                                belowBarData: BarAreaData(
                                  show: true,
                                  color: scheme.secondary.withValues(alpha: 0.10),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            InfoCard(
              title: 'Service Latency',
              trailing: TextButton(
                onPressed: () => context.go('/tools/service-latency'),
                child: const Text('View All'),
              ),
              children: [
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 2.2,
                  children: _serviceDots.entries.map((e) {
                    final ms = e.value;
                    final color = ms == null
                        ? scheme.outline
                        : ms < 60
                            ? const Color(0xFF198038)
                            : ms < 200
                                ? const Color(0xFFB28600)
                                : const Color(0xFFDA1E28);
                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => context.go('/tools/service-latency'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                                ),
                                const SizedBox(width: 6),
                                Text(e.key, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                              ],
                            ),
                            Text(
                              ms != null ? '${ms.toStringAsFixed(0)}ms' : '—',
                              style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: color, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Quick Tools',
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.25,
              children: [
                _QuickTile(icon: Icons.speed_rounded, label: 'Speed Test', onTap: () => context.go('/tools/speed-test')),
                _QuickTile(icon: Icons.wifi_rounded, label: 'Wi-Fi', onTap: () => context.go('/tools/wifi')),
                _QuickTile(icon: Icons.network_ping_rounded, label: 'Ping', onTap: () => context.go('/tools/ping')),
                _QuickTile(icon: Icons.lan_rounded, label: 'LAN Scan', onTap: () => context.go('/tools/lan')),
                _QuickTile(icon: Icons.public_rounded, label: 'Net Info', onTap: () => context.go('/tools/network-info')),
                _QuickTile(icon: Icons.grid_view_rounded, label: 'All Tools', onTap: () => context.go('/tools')),
              ],
            ),
            const SizedBox(height: 14),
            dashAsync.maybeWhen(
              data: (data) => InfoCard(
                title: 'Latest Diagnostics',
                trailing: TextButton(
                  onPressed: () => context.go('/history'),
                  child: const Text('See All'),
                ),
                children: [
                  if (data.recent.isEmpty)
                    const Text('No diagnostics run yet.')
                  else
                    for (final r in data.recent)
                      KeyValueRow(label: '${r.toolType} (${r.target})', value: r.summary),
                ],
              ),
              orElse: () => const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  String _formatRate(double kbps) {
    if (kbps >= 1024) return '${(kbps / 1024).toStringAsFixed(2)} MB/s';
    return '${kbps.toStringAsFixed(1)} KB/s';
  }
}

class _HopNode extends StatelessWidget {
  const _HopNode({required this.icon, required this.title, required this.sub});
  final IconData icon;
  final String title;
  final String sub;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      flex: 3,
      child: Column(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: scheme.primary.withValues(alpha: 0.14),
            child: Icon(icon, size: 20, color: scheme.primary),
          ),
          const SizedBox(height: 6),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontFamily: 'monospace', fontSize: 10, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _HopLink extends StatelessWidget {
  const _HopLink({this.ms});
  final double? ms;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      flex: 2,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              ms != null ? '${ms!.toStringAsFixed(0)} ms' : '—',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 10, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 4),
          Container(height: 2, color: scheme.primary.withValues(alpha: 0.35)),
        ],
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _RatePill extends StatelessWidget {
  const _RatePill({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label $value',
        style: TextStyle(fontFamily: 'monospace', fontSize: 11, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: scheme.primary.withValues(alpha: 0.12),
              child: Icon(icon, size: 20, color: scheme.primary),
            ),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
