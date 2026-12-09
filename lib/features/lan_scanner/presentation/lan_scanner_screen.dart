import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../../history/data/history_repository.dart';
import '../../network_info/data/network_info_repository.dart';
import '../../wifi/data/wifi_repository.dart';
import '../data/lan_repository.dart';

class LanScannerScreen extends ConsumerStatefulWidget {
  const LanScannerScreen({super.key});

  @override
  ConsumerState<LanScannerScreen> createState() => _LanScannerScreenState();
}

class _LanScannerScreenState extends ConsumerState<LanScannerScreen> {
  final _cidrCtrl = TextEditingController(text: '192.168.1.0/24');
  final _wolMacCtrl = TextEditingController();
  bool _scanning = false;
  bool _cancelled = false;
  int _scanned = 0;
  int _total = 0;
  final List<LanHostResult> _found = [];
  List<UpnpDevice> _upnpDevices = [];
  List<MdnsServiceRecord> _mdnsServices = [];
  List<SavedLanNetwork> _savedNetworks = [];
  String? _gateway;
  String? _activeSsid;
  String? _error;

  @override
  void initState() {
    super.initState();
    _prefillFromActiveNetwork();
    _loadSavedNetworks();
  }

  Future<void> _loadSavedNetworks() async {
    try {
      final list = await ref.read(lanRepositoryProvider).fetchSavedNetworks();
      if (mounted) setState(() => _savedNetworks = list);
    } catch (_) {}
  }

  Future<void> _prefillFromActiveNetwork() async {
    try {
      final info = await ref.read(networkInfoRepositoryProvider).fetchFullSnapshot();
      String? ssid;
      try {
        final wifi = await ref.read(wifiRepositoryProvider).getConnectionDetails();
        ssid = wifi.ssid;
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _gateway = info.gateway;
        _activeSsid = ssid;
        if (info.localIpv4 != null) {
          final parts = info.localIpv4!.split('.');
          if (parts.length == 4) {
            _cidrCtrl.text = '${parts[0]}.${parts[1]}.${parts[2]}.0/24';
          }
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _cancelled = true;
    _cidrCtrl.dispose();
    _wolMacCtrl.dispose();
    super.dispose();
  }

  Future<void> _startScan() async {
    setState(() {
      _scanning = true;
      _cancelled = false;
      _scanned = 0;
      _total = 0;
      _found.clear();
      _upnpDevices = [];
      _mdnsServices = [];
      _error = null;
    });

    try {
      final repo = ref.read(lanRepositoryProvider);
      final upnpFuture = repo.discoverUpnpDevices();
      final mdnsFuture = repo.discoverMdnsServices();
      await for (final evt in repo.scanRange(
        cidr: _cidrCtrl.text.trim(),
        timeoutMs: 350,
        isCancelled: () => _cancelled || !mounted,
      )) {
        if (!mounted) break;
        setState(() {
          _scanned = evt.scanned;
          _total = evt.total;
          if (evt.found != null) _found.add(evt.found!);
        });
      }
      final upnp = await upnpFuture;
      final mdns = await mdnsFuture;
      if (mounted) {
        setState(() {
          _upnpDevices = upnp;
          _mdnsServices = mdns;
        });
      }

      await repo.saveScannedNetwork(
        cidr: _cidrCtrl.text.trim(),
        ssid: _activeSsid,
        gateway: _gateway,
        hostsFound: _found.length,
      );
      await _loadSavedNetworks();
      await ref.read(historyRepositoryProvider).record(
        toolType: 'LAN Scan',
        target: _cidrCtrl.text.trim(),
        summary: '${_found.length} responsive hosts found',
        payload: {'hosts': _found.map((h) => h.ip).toList()},
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _sendWol() async {
    try {
      await ref.read(lanRepositoryProvider).sendWakeOnLan(macAddress: _wolMacCtrl.text.trim());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Wake-on-LAN magic packet sent.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('WoL error: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('LAN Scanner & WoL')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          InfoCard(
            title: 'Authorized Subnet Scan',
            trailing: _gateway != null ? StatusBadge(label: 'GW: $_gateway', tone: BadgeTone.info) : null,
            children: [
              Text(
                'Only scan networks you own or are authorized to test. Android 10+ blocks /proc/net/arp; discovery uses bounded TCP/rDNS probes.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _cidrCtrl,
                decoration: const InputDecoration(labelText: 'CIDR Range (max 512 hosts)'),
                enabled: !_scanning,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _scanning ? null : _startScan,
                      icon: const Icon(Icons.radar_rounded),
                      label: Text(_scanning ? 'Scanning $_scanned/$_total...' : 'Scan LAN'),
                    ),
                  ),
                  if (_scanning) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => setState(() => _cancelled = true),
                      child: const Text('Cancel'),
                    ),
                  ],
                ],
              ),
              if (_scanning && _total > 0) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(value: _scanned / _total),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                StatusBadge(label: _error!, tone: BadgeTone.error),
              ],
            ],
          ),
          const SizedBox(height: 12),
          InfoCard(
            title: 'Discovered Hosts (${_found.length})',
            children: [
              if (_found.isEmpty)
                Text(_scanning ? 'Probing hosts...' : 'No responsive hosts discovered yet.')
              else
                for (final host in _found)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(host.ip, style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700)),
                    subtitle: Text('${host.hostname ?? "No rDNS"} • Open: ${host.openPorts.join(", ")}'),
                    trailing: Text('${host.rttMs} ms', style: const TextStyle(fontFamily: 'monospace')),
                    onTap: () => _showHostActions(host),
                  ),
            ],
          ),
          const SizedBox(height: 12),
          InfoCard(
            title: 'UPnP / SSDP Devices (${_upnpDevices.length})',
            children: [
              if (_upnpDevices.isEmpty)
                const Text('Run LAN scan to discover UPnP / smart devices.')
              else
                for (final u in _upnpDevices)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(u.ip, style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700)),
                    subtitle: Text(u.server, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ),
            ],
          ),
          const SizedBox(height: 12),
          InfoCard(
            title: 'mDNS / Bonjour Services (${_mdnsServices.length})',
            children: [
              if (_mdnsServices.isEmpty)
                const Text('Run LAN scan to discover mDNS / Bonjour services.')
              else
                for (final m in _mdnsServices)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(m.ip, style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700)),
                    subtitle: Text(m.serviceType, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                  ),
            ],
          ),
          if (_savedNetworks.isNotEmpty) ...[
            const SizedBox(height: 12),
            InfoCard(
              title: 'Previous Networks',
              children: [
                for (final net in _savedNetworks)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(net.ssid ?? net.cidr, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${net.cidr} • ${net.hostsFound} hosts'),
                    trailing: Text(DateFormat('MMM d').format(net.lastScannedAt)),
                    onTap: () => setState(() => _cidrCtrl.text = net.cidr),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          InfoCard(
            title: 'Wake-on-LAN (Magic Packet)',
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _wolMacCtrl,
                      decoration: const InputDecoration(labelText: 'Target MAC (AA:BB:CC:DD:EE:FF)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: _sendWol, child: const Text('Wake')),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showHostActions(LanHostResult host) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              host.ip,
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontFamily: 'monospace', fontWeight: FontWeight.w700),
            ),
            if (host.hostname != null) Text(host.hostname!),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.network_ping_rounded),
              title: const Text('Ping Host'),
              onTap: () {
                Navigator.of(ctx).pop();
                context.go('/tools/ping?host=${Uri.encodeComponent(host.ip)}');
              },
            ),
            ListTile(
              leading: const Icon(Icons.radar_rounded),
              title: const Text('Scan TCP Ports'),
              onTap: () {
                Navigator.of(ctx).pop();
                context.go('/tools/ports?host=${Uri.encodeComponent(host.ip)}');
              },
            ),
            ListTile(
              leading: const Icon(Icons.security_rounded),
              title: const Text('Inspect HTTP / TLS'),
              onTap: () {
                Navigator.of(ctx).pop();
                context.go('/tools/http-tls?url=${Uri.encodeComponent("http://${host.ip}")}');
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Copy IP Address'),
              onTap: () {
                Clipboard.setData(ClipboardData(text: host.ip));
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Copied ${host.ip}')));
              },
            ),
          ],
        ),
      ),
    );
  }
}
