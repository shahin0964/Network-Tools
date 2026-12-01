import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../../history/data/history_repository.dart';
import '../../network_info/data/network_info_repository.dart';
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
  String? _gateway;
  String? _error;

  @override
  void initState() {
    super.initState();
    _prefillFromActiveNetwork();
  }

  Future<void> _prefillFromActiveNetwork() async {
    try {
      final info = await ref.read(networkInfoRepositoryProvider).fetchFullSnapshot();
      if (!mounted) return;
      setState(() {
        _gateway = info.gateway;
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
      _error = null;
    });

    try {
      final repo = ref.read(lanRepositoryProvider);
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
                  ),
            ],
          ),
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
}
