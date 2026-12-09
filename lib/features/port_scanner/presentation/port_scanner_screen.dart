import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/host_validator.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../../history/data/history_repository.dart';
import '../data/port_scanner_repository.dart';

class PortScannerScreen extends ConsumerStatefulWidget {
  const PortScannerScreen({super.key, this.initialHost});
  final String? initialHost;

  @override
  ConsumerState<PortScannerScreen> createState() => _PortScannerScreenState();
}

class _PortScannerScreenState extends ConsumerState<PortScannerScreen> {
  late final TextEditingController _hostCtrl = TextEditingController(
    text: (widget.initialHost != null && widget.initialHost!.isNotEmpty) ? widget.initialHost! : '192.168.1.1',
  );
  final _portsCtrl = TextEditingController(text: PortScannerRepository.presets['Common (Top 16)']!);
  int _timeoutMs = 800;
  bool _scanning = false;
  bool _cancelled = false;
  int _scanned = 0;
  int _total = 0;
  final List<PortScanResult> _openPorts = [];
  String? _error;

  @override
  void dispose() {
    _cancelled = true;
    _hostCtrl.dispose();
    _portsCtrl.dispose();
    super.dispose();
  }

  Future<void> _startScan() async {
    final host = _hostCtrl.text.trim();
    if (!HostValidator.isValidHostOrIp(host)) {
      setState(() => _error = 'Enter a valid host or IP address.');
      return;
    }

    final List<int> ports;
    try {
      ports = HostValidator.parsePortList(_portsCtrl.text.trim(), maxPorts: 1024);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }

    setState(() {
      _scanning = true;
      _cancelled = false;
      _scanned = 0;
      _total = ports.length;
      _openPorts.clear();
      _error = null;
    });

    try {
      final repo = ref.read(portScannerRepositoryProvider);
      await for (final evt in repo.scanPorts(
        host: host,
        ports: ports,
        timeoutMs: _timeoutMs,
        isCancelled: () => _cancelled || !mounted,
      )) {
        if (!mounted) break;
        setState(() {
          _scanned = evt.scanned;
          _total = evt.total;
          if (evt.open != null) _openPorts.add(evt.open!);
        });
      }
      await ref.read(historyRepositoryProvider).record(
        toolType: 'Port Scan',
        target: host,
        summary: '${_openPorts.length} open of $_total ports',
        payload: {'openPorts': _openPorts.map((p) => p.port).toList()},
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('TCP Port Scanner')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          InfoCard(
            title: 'Target & Ports',
            children: [
              Text(
                'Only scan hosts you own or have authorization to test.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _hostCtrl,
                decoration: const InputDecoration(labelText: 'Target Host or IP'),
                enabled: !_scanning,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _portsCtrl,
                decoration: const InputDecoration(labelText: 'Ports (e.g. 22,80,443 or 1-1024)'),
                enabled: !_scanning,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: PortScannerRepository.presets.entries.map((e) {
                  return ActionChip(
                    label: Text(e.key),
                    onPressed: _scanning ? null : () => setState(() => _portsCtrl.text = e.value),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text('Timeout: '),
                  DropdownButton<int>(
                    value: _timeoutMs,
                    items: const [
                      DropdownMenuItem(value: 400, child: Text('400 ms')),
                      DropdownMenuItem(value: 800, child: Text('800 ms')),
                      DropdownMenuItem(value: 1500, child: Text('1500 ms')),
                    ],
                    onChanged: _scanning ? null : (v) => setState(() => _timeoutMs = v ?? 800),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _scanning ? null : _startScan,
                      icon: const Icon(Icons.radar_rounded),
                      label: Text(_scanning ? 'Scanning $_scanned/$_total...' : 'Start Port Scan'),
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
            title: 'Open Ports (${_openPorts.length})',
            children: [
              if (_openPorts.isEmpty)
                Text(_scanning ? 'Probing TCP ports...' : 'No open ports detected.')
              else
                for (final p in _openPorts)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      'Port ${p.port} (${p.service})',
                      style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700),
                    ),
                    subtitle: p.banner != null ? Text(p.banner!, maxLines: 1, overflow: TextOverflow.ellipsis) : null,
                    trailing: Text('${p.rttMs} ms', style: const TextStyle(fontFamily: 'monospace')),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
