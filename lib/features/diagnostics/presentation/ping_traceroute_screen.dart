import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/network/host_validator.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../../history/data/history_repository.dart';
import '../../settings/data/settings_repository.dart';
import '../data/diagnostics_repository.dart';

class PingTracerouteScreen extends ConsumerStatefulWidget {
  const PingTracerouteScreen({super.key, this.initialHost});
  final String? initialHost;

  @override
  ConsumerState<PingTracerouteScreen> createState() => _PingTracerouteScreenState();
}

class _PingTracerouteScreenState extends ConsumerState<PingTracerouteScreen> {
  late final TextEditingController _hostCtrl = TextEditingController(
    text: (widget.initialHost != null && widget.initialHost!.isNotEmpty) ? widget.initialHost! : '1.1.1.1',
  );
  final _portCtrl = TextEditingController(text: '443');
  String _mode = 'ping'; // ping | tcp | traceroute
  bool _running = false;
  bool _cancelRequested = false;
  final List<String> _lines = [];
  final List<PingSample> _pingSamples = [];
  IpGeoTag? _targetGeo;
  String? _error;

  // Per-tool configurable probe settings (accessible via top-right 3-dot button)
  int? _pingCountOverride; // null = use global default, 0 = continuous
  int _intervalMs = 500;
  int? _timeoutMsOverride;
  int _maxHops = 20;
  bool _spikeAlert = false;

  static const _kSavedTargetsKey = 'ping_saved_targets_v1';
  static const List<String> _defaultSavedTargets = ['1.1.1.1', '8.8.8.8', 'google.com', 'facebook.com'];
  List<String> _savedTargets = List<String>.from(_defaultSavedTargets);

  @override
  void initState() {
    super.initState();
    _loadSavedTargets();
  }

  Future<void> _loadSavedTargets() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_kSavedTargetsKey);
    if (saved != null && saved.isNotEmpty && mounted) {
      setState(() => _savedTargets = saved);
    }
  }

  Future<void> _toggleSaveCurrentHost() async {
    final host = _hostCtrl.text.trim();
    if (host.isEmpty || !HostValidator.isValidHostOrIp(host)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid IP or domain to save.')),
      );
      return;
    }
    final existsIdx = _savedTargets.indexWhere((e) => e.toLowerCase() == host.toLowerCase());
    setState(() {
      if (existsIdx >= 0) {
        _savedTargets.removeAt(existsIdx);
      } else {
        _savedTargets.insert(0, host);
      }
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kSavedTargetsKey, _savedTargets);
  }

  Future<void> _removeSavedTarget(String host) async {
    setState(() => _savedTargets.remove(host));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kSavedTargetsKey, _savedTargets);
  }

  @override
  void dispose() {
    _cancelRequested = true;
    _hostCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  Future<void> _showProbeSettings() async {
    final globalSettings = ref.read(settingsNotifierProvider);
    int selectedCount = _pingCountOverride ?? globalSettings.defaultPingCount;
    int selectedInterval = _intervalMs;
    int selectedTimeout = _timeoutMsOverride ?? globalSettings.defaultTimeoutMs;
    int selectedHops = _maxHops;
    bool selectedSpikeAlert = _spikeAlert;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ping & Probe Settings',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Ping Count'),
                  DropdownButton<int>(
                    value: selectedCount,
                    items: const [
                      DropdownMenuItem(value: 4, child: Text('4 packets')),
                      DropdownMenuItem(value: 10, child: Text('10 packets')),
                      DropdownMenuItem(value: 20, child: Text('20 packets')),
                      DropdownMenuItem(value: 50, child: Text('50 packets')),
                      DropdownMenuItem(value: 0, child: Text('Continuous (∞)')),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedCount = v);
                    },
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Ping Interval'),
                  DropdownButton<int>(
                    value: selectedInterval,
                    items: const [
                      DropdownMenuItem(value: 250, child: Text('250 ms')),
                      DropdownMenuItem(value: 500, child: Text('500 ms')),
                      DropdownMenuItem(value: 1000, child: Text('1000 ms')),
                      DropdownMenuItem(value: 2000, child: Text('2000 ms')),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedInterval = v);
                    },
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Timeout per Probe'),
                  DropdownButton<int>(
                    value: selectedTimeout,
                    items: const [
                      DropdownMenuItem(value: 1000, child: Text('1000 ms')),
                      DropdownMenuItem(value: 2000, child: Text('2000 ms')),
                      DropdownMenuItem(value: 3000, child: Text('3000 ms')),
                      DropdownMenuItem(value: 5000, child: Text('5000 ms')),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedTimeout = v);
                    },
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Traceroute Max Hops'),
                  DropdownButton<int>(
                    value: selectedHops,
                    items: const [
                      DropdownMenuItem(value: 15, child: Text('15 hops')),
                      DropdownMenuItem(value: 20, child: Text('20 hops')),
                      DropdownMenuItem(value: 30, child: Text('30 hops')),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedHops = v);
                    },
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Vibrate on Ping > 150ms / Loss'),
                value: selectedSpikeAlert,
                onChanged: (v) => setModalState(() => selectedSpikeAlert = v),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    setState(() {
                      _pingCountOverride = selectedCount;
                      _intervalMs = selectedInterval;
                      _timeoutMsOverride = selectedTimeout;
                      _maxHops = selectedHops;
                      _spikeAlert = selectedSpikeAlert;
                    });
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Apply'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
      _pingSamples.clear();
      _targetGeo = null;
      _error = null;
    });

    final repo = ref.read(diagnosticsRepositoryProvider);
    final settings = ref.read(settingsNotifierProvider);
    final pingCount = _pingCountOverride ?? settings.defaultPingCount;
    final timeoutMs = _timeoutMsOverride ?? settings.defaultTimeoutMs;

    try {
      if (_mode == 'ping') {
        final rtts = <double>[];
        var seq = 1;
        while (!_cancelRequested && mounted && (pingCount == 0 || seq <= pingCount)) {
          final sample = await repo.pingOnce(host, seq, timeoutMs: timeoutMs);
          if (_targetGeo == null && sample.ip.isNotEmpty) {
            final geo = await repo.lookupIpGeoTag(sample.ip);
            if (mounted && geo != null) {
              setState(() => _targetGeo = geo);
            }
          }
          if (!mounted) break;
          final flagPrefix = _targetGeo != null ? '${_targetGeo!.flag} ' : '';
          setState(() {
            _pingSamples.add(sample);
            if (sample.success && sample.rttMs != null) {
              rtts.add(sample.rttMs!);
              _lines.add('seq=$seq $flagPrefix${sample.ip} [${sample.method}] time=${sample.rttMs!.toStringAsFixed(2)} ms');
              if (_spikeAlert && sample.rttMs! > 150.0) {
                HapticFeedback.heavyImpact();
              }
            } else {
              if (_spikeAlert) HapticFeedback.heavyImpact();
              _lines.add('seq=$seq $flagPrefix${sample.ip} [${sample.method}] FAILED (${sample.error ?? "timeout"})');
            }
          });
          if ((pingCount == 0 || seq < pingCount) && !_cancelRequested) {
            await Future<void>.delayed(Duration(milliseconds: _intervalMs));
          }
          seq++;
        }
        final sent = seq - 1;
        final avg = rtts.isEmpty ? null : rtts.reduce((a, b) => a + b) / rtts.length;
        await ref.read(historyRepositoryProvider).record(
          toolType: 'Ping',
          target: host,
          summary: avg != null
              ? '${rtts.length}/$sent ok • avg ${avg.toStringAsFixed(1)} ms'
              : '0/$sent ok',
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
        final res = await repo.testTcpPort(host, port, timeoutMs: timeoutMs);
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
        for (var ttl = 1; ttl <= _maxHops; ttl++) {
          if (_cancelRequested || !mounted) break;
          final sample = await repo.pingOnce(host, ttl, timeoutMs: timeoutMs, ttl: ttl);
          IpGeoTag? hopGeo;
          if (sample.success && sample.ip.isNotEmpty) {
            hopGeo = await repo.lookupIpGeoTag(sample.ip);
          }
          if (!mounted) break;
          final hopFlag = hopGeo != null ? '${hopGeo.flag} ' : '';
          setState(() {
            if (sample.success) {
              _lines.add('$ttl  $hopFlag${sample.ip}  ${sample.rttMs?.toStringAsFixed(2) ?? "?"} ms');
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
    final settings = ref.watch(settingsNotifierProvider);
    final activeCount = _pingCountOverride ?? settings.defaultPingCount;
    final activeTimeout = _timeoutMsOverride ?? settings.defaultTimeoutMs;
    final countLabel = activeCount == 0 ? 'Continuous' : '$activeCount pkts';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ping, TCP & Traceroute'),
        actions: [
          IconButton(
            tooltip: 'Ping & Probe Settings',
            icon: const Icon(Icons.more_vert_rounded),
            onPressed: _running ? null : _showProbeSettings,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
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
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Host or IP',
                    suffixIcon: IconButton(
                      tooltip: _savedTargets.any((e) => e.toLowerCase() == _hostCtrl.text.trim().toLowerCase())
                          ? 'Remove from Saved IPs'
                          : 'Save IP / Domain',
                      icon: Icon(
                        _savedTargets.any((e) => e.toLowerCase() == _hostCtrl.text.trim().toLowerCase())
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color: _savedTargets.any((e) => e.toLowerCase() == _hostCtrl.text.trim().toLowerCase())
                            ? const Color(0xFFFF9E19)
                            : null,
                      ),
                      onPressed: _running ? null : _toggleSaveCurrentHost,
                    ),
                  ),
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
          const SizedBox(height: 8),
          if (_savedTargets.isNotEmpty) ...[
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _savedTargets.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, index) {
                  final target = _savedTargets[index];
                  final selected = _hostCtrl.text.trim().toLowerCase() == target.toLowerCase();
                  return InputChip(
                    selected: selected,
                    label: Text(target, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    onPressed: _running
                        ? null
                        : () {
                            setState(() => _hostCtrl.text = target);
                            FocusScope.of(context).unfocus();
                          },
                    onDeleted: _running ? null : () => _removeSavedTarget(target),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
          Text(
            _mode == 'ping'
                ? 'Config: $countLabel • $_intervalMs ms interval • $activeTimeout ms timeout (tap ⋮ to change)'
                : _mode == 'traceroute'
                    ? 'Config: max $_maxHops hops • $activeTimeout ms timeout. Without root, OEM kernels may show "*" for intermediate hops.'
                    : 'Config: $activeTimeout ms connect timeout (tap ⋮ to change)',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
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
            trailing: _targetGeo != null
                ? StatusBadge(label: _targetGeo!.displayLabel, tone: BadgeTone.info)
                : null,
            children: [
              if (_mode == 'ping' && _pingSamples.isNotEmpty)
                _buildPingTable()
              else if (_lines.isEmpty)
                const Text('No output yet.')
              else
                SelectableText(
                  _lines.join('\n'),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                ),
            ],
          ),
          if (_mode == 'ping' && _pingSamples.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildPingStatsCard(),
          ],
        ],
      ),
    );
  }

  Widget _buildPingTable() {
    final flag = _targetGeo != null ? '${_targetGeo!.flag} ' : '';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Expanded(flex: 5, child: Text('FROM', style: Theme.of(context).textTheme.labelSmall)),
              Expanded(flex: 2, child: Text('METHOD', style: Theme.of(context).textTheme.labelSmall)),
              Expanded(flex: 1, child: Text('SEQ', style: Theme.of(context).textTheme.labelSmall, textAlign: TextAlign.end)),
              Expanded(flex: 2, child: Text('RTT', style: Theme.of(context).textTheme.labelSmall, textAlign: TextAlign.end)),
            ],
          ),
        ),
        const SizedBox(height: 4),
        for (final s in _pingSamples)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF1C2536)
                  : const Color(0xFFEEF4FF),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF2A364F)
                    : const Color(0xFFD6E5FF),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    '$flag${s.ip}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    s.method,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                  ),
                ),
                Expanded(
                  flex: 1,
                  child: Text(
                    '${s.seq}',
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    s.success && s.rttMs != null ? '${s.rttMs!.toStringAsFixed(1)} ms' : 'ERR',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: s.success ? const Color(0xFF198038) : Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPingStatsCard() {
    final sent = _pingSamples.length;
    final rtts = _pingSamples.where((s) => s.success && s.rttMs != null).map((s) => s.rttMs!).toList();
    final recv = rtts.length;
    final loss = sent == 0 ? 0.0 : ((sent - recv) * 100.0) / sent;
    final min = rtts.isEmpty ? null : rtts.reduce((a, b) => a < b ? a : b);
    final max = rtts.isEmpty ? null : rtts.reduce((a, b) => a > b ? a : b);
    final avg = rtts.isEmpty ? null : rtts.reduce((a, b) => a + b) / rtts.length;
    double? jitter;
    if (rtts.length > 1) {
      var diffs = 0.0;
      for (var i = 1; i < rtts.length; i++) {
        diffs += (rtts[i] - rtts[i - 1]).abs();
      }
      jitter = diffs / (rtts.length - 1);
    }

    return InfoCard(
      title: 'Statistics',
      children: [
        KeyValueRow(label: 'Sent / Recv', value: '$sent / $recv (${loss.toStringAsFixed(0)}% loss)', monospace: true),
        KeyValueRow(
          label: 'Min / Avg / Max',
          value: min != null
              ? '${min.toStringAsFixed(1)} / ${avg!.toStringAsFixed(1)} / ${max!.toStringAsFixed(1)} ms'
              : '—',
          monospace: true,
        ),
        KeyValueRow(
          label: 'Jitter (MDEV)',
          value: jitter != null ? '${jitter.toStringAsFixed(2)} ms' : '—',
          monospace: true,
        ),
      ],
    );
  }
}
