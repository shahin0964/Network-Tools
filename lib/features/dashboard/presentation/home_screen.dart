import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/status_badge.dart';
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

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashAsync = ref.watch(dashboardProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Network Tools'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(dashboardProvider),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.refresh(dashboardProvider.future),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            dashAsync.when(
              loading: () => const InfoCard(
                title: 'Connection Posture',
                children: [Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))],
              ),
              error: (err, _) => InfoCard(
                title: 'Connection Posture',
                trailing: const StatusBadge(label: 'Error', tone: BadgeTone.error),
                children: [Text(err.toString())],
              ),
              data: (data) => InfoCard(
                title: 'Connection Posture',
                trailing: StatusBadge(
                  label: data.net.isConnected ? data.net.networkType : 'Offline',
                  tone: data.net.isConnected ? BadgeTone.success : BadgeTone.error,
                ),
                children: [
                  KeyValueRow(label: 'Local IPv4', value: data.net.localIpv4 ?? 'Unavailable', monospace: true),
                  KeyValueRow(label: 'Gateway', value: data.net.gateway ?? 'Unavailable', monospace: true),
                  KeyValueRow(
                    label: 'Public IP',
                    value: data.net.publicIp?.ipv4 ?? (data.net.isConnected ? 'Unavailable' : 'Offline'),
                    monospace: true,
                  ),
                  if (data.wifi?.rssiDbm != null)
                    KeyValueRow(
                      label: 'Wi-Fi Signal',
                      value: '${data.wifi!.rssiDbm} dBm (${data.wifi!.ssid ?? "SSID hidden"})',
                      monospace: true,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Quick Tools',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _QuickChip(icon: Icons.public_rounded, label: 'Net Info', onTap: () => context.go('/tools/network-info')),
                _QuickChip(icon: Icons.wifi_rounded, label: 'Wi-Fi', onTap: () => context.go('/tools/wifi')),
                _QuickChip(icon: Icons.network_ping_rounded, label: 'Ping', onTap: () => context.go('/tools/ping')),
                _QuickChip(icon: Icons.dns_rounded, label: 'DNS', onTap: () => context.go('/tools/dns')),
                _QuickChip(icon: Icons.lan_rounded, label: 'LAN Scan', onTap: () => context.go('/tools/lan')),
                _QuickChip(icon: Icons.speed_rounded, label: 'Speed Test', onTap: () => context.go('/tools/speed-test')),
              ],
            ),
            const SizedBox(height: 16),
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
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: Icon(icon, size: 18),
      label: Text(label),
      onPressed: onTap,
    );
  }
}
