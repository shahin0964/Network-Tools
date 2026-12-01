import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/host_validator.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../../history/data/history_repository.dart';
import '../../settings/data/settings_repository.dart';
import '../data/diagnostics_repository.dart';

class PingTracerouteScreen extends ConsumerStatefulWidget {
  const PingTracerouteScreen({super.key});

  @override
  ConsumerState<PingTracerouteScreen> createState() => _PingTracerouteScreenState();
}

class _PingTracerouteScreenState extends ConsumerState<PingTracerouteScreen> {
  final _hostCtrl = TextEditingController(text: '1.1.1.1');
  final _portCtrl = TextEditingController(text: '443');
  String _mode = 'ping'; // ping | tcp | traceroute
  bool _running = false;
  bool _cancelRequested = false;
  final List<String> _lines = [];
  String? _error;

  @override
  void dispose() {
    _cancelRequested = true;
    _hostCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final host = _hostCtrl.text.trim();
    if (!HostValidator.isValidHostOrIp(host)) {
      setState(() => _error = 'Enter a valid hostname or IPv4/IPv6 address.');
      return;
    }

    setState(() {
      _running = true;
      _cancelRequested = false;
      _lines.clear();
      _error = null;
    });

    final repo = ref.read(diagnosticsRepositoryProvider);
    final settings = ref.read(settingsNotifierProvider);

    try {
      if (_mode == 'ping') {
        final rtts = <double>[];
        for (var seq = 1; seq <= settings.defaultPingCount; seq++) {
          if (_cancelRequested || !mounted) break;
          final sample = await repo.pingOnce(host, seq, timeoutMs: settings.defaultTimeoutMs);
          if (!mounted) break;
          setState(() {
            if (sample.success && sample.rttMs != null) {
              rtts.add(sample.rttMs!);
              _lines.add('seq=$seq ${sample.ip} [${sample.method}] time=${sample.rttMs!.toStringAsFixed(2)} ms');
            } else {
              _lines.add('seq=$seq ${sample.ip} [${sample.method}] FAILED (${sample.error ?? "timeout"})');
            }
          });
          if (seq < settings.defaultPingCount && !_cancelRequested) {
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }
        }
        final avg = rtts.isEmpty ? null : rtts.reduce((a, b) => a + b) / rtts.length;
        await ref.read(historyRepositoryProvider).record(
          toolType: 'Ping',
          target: host,
          summary: avg != null
              ? '${rtts.length}/${settings.defaultPingCount} ok • avg ${avg.toStringAsFixed(1)} ms'
              : '0/${settings.defaultPingCount} ok',
          payload: {'lines': _lines},
          status: rtts.isNotEmpty ? 'success' : 'failed',
        );
      } else if (_mode == 'tcp') {
        final port = int.tryParse(_portCtrl.text.trim());
        if (port == null || !HostValidator.isValidPort(port)) {
          setState(() {
            _error = 'Enter a valid TCP port (1–65535).';
            _running = false;
          });
          return;
        }
        final res = await repo.testTcpPort(host, port, timeoutMs: settings.defaultTimeoutMs);
        if (!mounted) return;
        final msg = res.reachable
            ? 'TCP $host:$port OPEN (${res.rttMs} ms)'
            : 'TCP $host:$port CLOSED/TIMEOUT (${res.error})';
        setState(() => _lines.add(msg));
        await ref.read(historyRepositoryProvider).record(
          toolType: 'TCP Test',
          target: '$host:$port',
          summary: msg,
          payload: {'reachable': res.reachable, 'rttMs': res.rttMs},
          status: res.reachable ? 'success' : 'failed',
        );
      } else {
        // Traceroute (TTL 1..20)
        for (var ttl = 1; ttl <= 20; ttl++) {
          if (_cancelRequested || !mounted) break;
          final sample = await repo.pingOnce(host, ttl, timeoutMs: 1500, ttl: ttl);
          if (!mounted) break;
          setState(() {
            if (sample.success) {
              _lines.add('$ttl  ${sample.ip}  ${sample.rttMs?.toStringAsFixed(2) ?? "?"} ms');
            } else {
              _lines.add('$ttl  *  (${sample.error ?? "timeout / OS-restricted"})');
            }
          });
          if (sample.success && sample.ip == host) break;
        }
        await ref.read(historyRepositoryProvider).record(
          toolType: 'Traceroute',
          target: host,
          summary: '${_lines.length} hops probed',
          payload: {'lines': _lines},
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ping, TCP & Traceroute')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'ping', label: Text('Ping')),
              ButtonSegment(value: 'tcp', label: Text('TCP Test')),
              ButtonSegment(value: 'traceroute', label: Text('Traceroute')),
            ],
            selected: {_mode},
            onSelectionChanged: _running ? null : (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _hostCtrl,
                  decoration: const InputDecoration(labelText: 'Host or IP'),
                  enabled: !_running,
                ),
              ),
              if (_mode == 'tcp') ...[
                const SizedBox(width: 8),
                Expanded(
                  flex: 1,
                  child: TextField(
                    controller: _portCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Port'),
                    enabled: !_running,
                  ),
                ),
              ],
            ],
          ),
          if (_mode == 'traceroute') ...[
            const SizedBox(height: 8),
            Text(
              'Note: Without root, Android uses unprivileged ICMP sockets. Some OEM kernels drop intermediate TTL-exceeded replies and show "*".',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _running ? null : _run,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(_running ? 'Running...' : 'Start'),
                ),
              ),
              if (_running) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _cancelRequested = true),
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('Stop'),
                ),
              ],
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            StatusBadge(label: _error!, tone: BadgeTone.error),
          ],
          const SizedBox(height: 16),
          InfoCard(
            title: 'Output',
            children: [
              if (_lines.isEmpty)
                const Text('No output yet.')
              else
                SelectableText(
                  _lines.join('\n'),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
