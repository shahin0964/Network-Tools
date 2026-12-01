import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/network_info_repository.dart';

class NetworkInfoScreen extends ConsumerWidget {
  const NetworkInfoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncInfo = ref.watch(networkInfoProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Network Information'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(networkInfoProvider),
          ),
        ],
      ),
      body: asyncInfo.when(
        loading: () => const StateLoadingView(message: 'Inspecting network interfaces...'),
        error: (err, _) => StateErrorView(
          message: err.toString(),
          onRetry: () => ref.invalidate(networkInfoProvider),
        ),
        data: (info) => RefreshIndicator(
          onRefresh: () async => ref.refresh(networkInfoProvider.future),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              InfoCard(
                title: 'Connection Overview',
                trailing: StatusBadge(
                  label: info.isConnected ? info.networkType : 'Offline',
                  tone: info.isConnected ? BadgeTone.success : BadgeTone.error,
                ),
                children: [
                  KeyValueRow(label: 'Status', value: info.isConnected ? 'Connected' : 'Disconnected'),
                  KeyValueRow(label: 'Validated Internet', value: info.isValidated ? 'Yes' : 'No'),
                  KeyValueRow(label: 'Metered', value: info.isMetered ? 'Yes' : 'No'),
                  if (info.interfaceName != null)
                    KeyValueRow(label: 'Active Interface', value: info.interfaceName!, monospace: true),
                  if (info.mtu != null && info.mtu! > 0)
                    KeyValueRow(label: 'MTU', value: '${info.mtu} bytes', monospace: true),
                ],
              ),
              const SizedBox(height: 12),
              InfoCard(
                title: 'Local Addressing & Routing',
                children: [
                  KeyValueRow(label: 'Local IPv4', value: info.localIpv4 ?? 'Unavailable', monospace: true),
                  KeyValueRow(label: 'Local IPv6', value: info.localIpv6 ?? 'Unavailable', monospace: true),
                  KeyValueRow(label: 'Default Gateway', value: info.gateway ?? 'Unavailable', monospace: true),
                  KeyValueRow(
                    label: 'DNS Servers',
                    value: info.dnsServers.isEmpty ? 'None detected' : info.dnsServers.join('\n'),
                    monospace: true,
                  ),
                  const KeyValueRow(
                    label: 'Hardware MAC',
                    value: 'Restricted by Android OS',
                    copyable: false,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              InfoCard(
                title: 'Public IP & ISP (HTTPS Lookup)',
                children: [
                  if (!info.isConnected)
                    const Text('Connect to a network to query public IP and ASN.')
                  else if (info.publicIp?.error != null)
                    Text(info.publicIp!.error!)
                  else ...[
                    KeyValueRow(
                      label: 'Public IPv4',
                      value: info.publicIp?.ipv4 ?? 'Unavailable',
                      monospace: true,
                    ),
                    KeyValueRow(
                      label: 'Public IPv6',
                      value: info.publicIp?.ipv6 ?? 'Unavailable',
                      monospace: true,
                    ),
                    KeyValueRow(label: 'ISP', value: info.publicIp?.isp ?? 'Unavailable'),
                    KeyValueRow(label: 'ASN', value: info.publicIp?.asn ?? 'Unavailable', monospace: true),
                    KeyValueRow(
                      label: 'Approx. Location',
                      value: [
                        info.publicIp?.city,
                        info.publicIp?.region,
                        info.publicIp?.country,
                      ].where((e) => e != null && e.isNotEmpty).join(', ').ifEmpty('Unavailable'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Privacy notice: Public IP & geolocation are queried on-demand via HTTPS (ipify.org & ipwho.is) and are approximate.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              InfoCard(
                title: 'Network Interfaces',
                children: [
                  if (info.interfaces.isEmpty)
                    const Text('No non-loopback network interfaces detected.')
                  else
                    for (final iface in info.interfaces)
                      KeyValueRow(
                        label: iface.name,
                        value: iface.addresses.join('\n'),
                        monospace: true,
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
