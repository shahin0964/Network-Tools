import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/host_validator.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/diagnostics_repository.dart';

class MonitoredService {
  MonitoredService({
    required this.code,
    required this.name,
    required this.target,
    required this.protocol, // ICMP | HTTPS
    this.rttMs,
    this.error,
  });

  final String code;
  final String name;
  final String target;
  final String protocol;
  double? rttMs;
  String? error;
}

class ServiceLatencyScreen extends ConsumerStatefulWidget {
  const ServiceLatencyScreen({super.key});

  @override
  ConsumerState<ServiceLatencyScreen> createState() => _ServiceLatencyScreenState();
}

class _ServiceLatencyScreenState extends ConsumerState<ServiceLatencyScreen> {
  final List<MonitoredService> _services = [
    MonitoredService(code: 'CF', name: 'Cloudflare DNS', target: '1.1.1.1', protocol: 'ICMP'),
    MonitoredService(code: 'GO', name: 'Google DNS', target: '8.8.8.8', protocol: 'ICMP'),
    MonitoredService(code: 'FA', name: 'Facebook', target: 'https://facebook.com', protocol: 'HTTPS'),
    MonitoredService(code: 'MS', name: 'Microsoft Azure', target: 'https://azure.microsoft.com', protocol: 'HTTPS'),
    MonitoredService(code: 'DC', name: 'Discord', target: 'https://discord.com', protocol: 'HTTPS'),
    MonitoredService(code: 'CL', name: 'Claude', target: 'https://claude.ai', protocol: 'HTTPS'),
    MonitoredService(code: 'NP', name: 'NPM Registry', target: 'https://registry.npmjs.org', protocol: 'HTTPS'),
    MonitoredService(code: 'DH', name: 'Docker Hub', target: 'https://hub.docker.com', protocol: 'HTTPS'),
    MonitoredService(code: 'GH', name: 'GitHub', target: 'https://github.com', protocol: 'HTTPS'),
    MonitoredService(code: 'AW', name: 'AWS', target: 'https://aws.amazon.com', protocol: 'HTTPS'),
    MonitoredService(code: 'CG', name: 'ChatGPT', target: 'https://chatgpt.com', protocol: 'HTTPS'),
  ];

  bool _paused = false;
  bool _probing = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _probeAll();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_paused && !_probing) {
        _probeAll();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _probeAll() async {
    if (_probing || !mounted) return;
    _probing = true;
    final diag = ref.read(diagnosticsRepositoryProvider);
    final dio = ref.read(dioProvider);

    try {
      await Future.wait(_services.map((svc) async {
        try {
          if (svc.protocol == 'ICMP') {
            final res = await diag.pingOnce(svc.target, 1, timeoutMs: 1500);
            svc.rttMs = res.success ? res.rttMs : null;
            svc.error = res.success ? null : (res.error ?? 'Timeout');
          } else {
            final sw = Stopwatch()..start();
            await dio.head<dynamic>(svc.target);
            sw.stop();
            svc.rttMs = sw.elapsedMilliseconds.toDouble();
            svc.error = null;
          }
        } catch (_) {
          svc.rttMs = null;
          svc.error = 'Timeout';
        }
      }));
    } finally {
      _probing = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _addCustomService() async {
    final nameCtrl = TextEditingController();
    final targetCtrl = TextEditingController();
    String proto = 'ICMP';

    final added = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Add Endpoint'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Label (e.g. My Server)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: targetCtrl,
                decoration: const InputDecoration(labelText: 'IP, Host, or https://URL'),
              ),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'ICMP', label: Text('ICMP')),
                  ButtonSegment(value: 'HTTPS', label: Text('HTTPS')),
                ],
                selected: {proto},
                onSelectionChanged: (s) => setModalState(() => proto = s.first),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final t = targetCtrl.text.trim();
                if (t.isEmpty) return;
                if (proto == 'ICMP' && !HostValidator.isValidHostOrIp(t)) return;
                Navigator.of(ctx).pop(true);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    if (added == true) {
      final label = nameCtrl.text.trim().isEmpty ? targetCtrl.text.trim() : nameCtrl.text.trim();
      var target = targetCtrl.text.trim();
      if (proto == 'HTTPS' && !target.startsWith('http://') && !target.startsWith('https://')) {
        target = 'https://$target';
      }
      final code = label.length >= 2 ? label.substring(0, 2).toUpperCase() : label.toUpperCase();
      setState(() {
        _services.add(MonitoredService(code: code, name: label, target: target, protocol: proto));
      });
      _probeAll();
    }
  }

  void _shareResults() {
    final buf = StringBuffer('Network Tools — Service Latency\n');
    for (final s in _services) {
      final rtt = s.rttMs != null ? '${s.rttMs!.toStringAsFixed(0)} ms' : (s.error ?? 'Pending');
      buf.writeln('${s.name} [${s.protocol} ${s.target}]: $rtt');
    }
    Share.share(buf.toString(), subject: 'Service Latency Report');
  }

  Color _dotColor(double? ms, BuildContext context) {
    if (ms == null) return Theme.of(context).colorScheme.error;
    if (ms < 60) return const Color(0xFF198038);
    if (ms < 200) return const Color(0xFFB28600);
    return const Color(0xFFDA1E28);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Service Latency'),
        actions: [
          IconButton(
            tooltip: _paused ? 'Resume (2s)' : 'Pause (2s)',
            icon: Icon(_paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
            onPressed: () => setState(() => _paused = !_paused),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'share') _shareResults();
              if (v == 'refresh') _probeAll();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'refresh', child: Text('Probe Now')),
              PopupMenuItem(value: 'share', child: Text('Share Results')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _addCustomService,
        tooltip: 'Add Endpoint',
        child: const Icon(Icons.add_rounded),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
        itemCount: _services.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final svc = _services[index];
          final dot = _dotColor(svc.rttMs, context);
          return Card(
            child: ListTile(
              leading: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      svc.code,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(
                        color: dot,
                        shape: BoxShape.circle,
                        border: Border.all(color: Theme.of(context).cardColor, width: 1.5),
                      ),
                    ),
                  ),
                ],
              ),
              title: Text(svc.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Row(
                children: [
                  StatusBadge(label: svc.protocol, tone: BadgeTone.neutral),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      svc.target,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                  ),
                ],
              ),
              trailing: Text(
                svc.rttMs != null ? '${svc.rttMs!.toStringAsFixed(0)} ms' : (svc.error ?? '…'),
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: dot,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
