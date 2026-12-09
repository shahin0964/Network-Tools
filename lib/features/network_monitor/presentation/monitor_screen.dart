import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/platform/native_channel.dart';
import '../../../core/storage/database_helper.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../shared/widgets/network_wave_scaffold.dart';
import '../data/vpn_monitor_repository.dart';
import '../domain/vpn_monitor_models.dart';

class MonitorScreen extends ConsumerStatefulWidget {
  const MonitorScreen({super.key});

  @override
  ConsumerState<MonitorScreen> createState() => _MonitorScreenState();
}

class _MonitorScreenState extends ConsumerState<MonitorScreen> {
  String _tab = 'overview'; // overview | game | all_apps | sessions

  // Existing Overview state
  StreamSubscription<Map<String, dynamic>>? _sub;
  Map<String, dynamic>? _latest;
  String? _lastNetworkType;
  final List<({DateTime time, String event, String type})> _events = [];

  // Game & All Apps filters
  InstalledAppInfo? _selectedGame;
  String _searchQuery = '';
  String _protoFilter = 'ALL'; // ALL | TCP | UDP
  String _sortBy = 'traffic'; // traffic | latency

  @override
  void initState() {
    super.initState();
    _sub = ref.read(nativeChannelProvider).monitorStream().listen((data) {
      if (!mounted) return;
      final eventType = (data['eventType'] as String?) ?? 'TICK';
      final netType = (data['networkType'] as String?) ?? 'Unknown';
      final ts = DateTime.fromMillisecondsSinceEpoch((data['timestampMs'] as int?) ?? 0);

      final isTransition = eventType != 'STATS_TICK' || (_lastNetworkType != null && _lastNetworkType != netType);
      if (isTransition) {
        _events.insert(0, (time: ts, event: eventType, type: netType));
        if (_events.length > 40) _events.removeLast();
        _persistTransition(eventType, netType, ts.millisecondsSinceEpoch);
      }
      _lastNetworkType = netType;
      setState(() => _latest = data);
    });
  }

  Future<void> _persistTransition(String eventType, String networkType, int tsMs) async {
    try {
      final db = await ref.read(databaseHelperProvider).database;
      await db.insert('monitor_events', {
        'event_type': eventType,
        'network_type': networkType,
        'details': '',
        'created_at': tsMs,
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  String _formatBytes(Object? raw) {
    final bytes = raw as int?;
    if (bytes == null) return 'Unavailable';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final vpnState = ref.watch(vpnMonitorControllerProvider);

    return Scaffold(
      extendBody: true,
      body: AppWaveBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              NetworkPageHeader(
                icon: Icons.monitor_heart_rounded,
                titleFirst: 'Network',
                titleSecond: 'Monitor',
                subtitle: 'Live traffic, Game VPN & All Apps monitor',
                trailing: vpnState.isRunning
                    ? StatusBadge(
                        label: vpnState.mode == 'GAME' ? 'GAME VPN ON' : 'ALL APPS VPN ON',
                        tone: BadgeTone.success,
                      )
                    : null,
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'overview', label: Text('Overview')),
                    ButtonSegment(value: 'game', label: Text('Game Monitor')),
                    ButtonSegment(value: 'all_apps', label: Text('All Apps')),
                    ButtonSegment(value: 'sessions', label: Text('Sessions')),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) => setState(() => _tab = s.first),
                ),
              ),
              if (vpnState.errorMessage != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: StatusBadge(label: vpnState.errorMessage!, tone: BadgeTone.error),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 90),
                  child: switch (_tab) {
                    'game' => _buildGameMonitor(vpnState),
                    'all_apps' => _buildAllAppsMonitor(vpnState),
                    'sessions' => _buildSessionsTab(),
                    _ => _buildOverviewTab(),
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverviewTab() {
    final l = _latest;
    final connected = l?['isConnected'] as bool? ?? false;
    final netType = (l?['networkType'] as String?) ?? 'Listening...';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        InfoCard(
          title: 'Real-Time Connection State',
          trailing: StatusBadge(
            label: netType,
            tone: connected ? BadgeTone.success : BadgeTone.error,
          ),
          children: [
            KeyValueRow(label: 'Validated Internet', value: (l?['isValidated'] == true) ? 'Yes' : 'No'),
            KeyValueRow(label: 'Total Device RX', value: _formatBytes(l?['totalRxBytes']), monospace: true),
            KeyValueRow(label: 'Total Device TX', value: _formatBytes(l?['totalTxBytes']), monospace: true),
            KeyValueRow(label: 'Mobile RX', value: _formatBytes(l?['mobileRxBytes']), monospace: true),
            KeyValueRow(label: 'Mobile TX', value: _formatBytes(l?['mobileTxBytes']), monospace: true),
          ],
        ),
        const SizedBox(height: 12),
        InfoCard(
          title: 'Connection Event Log',
          children: [
            if (_events.isEmpty)
              const Text('Waiting for network transitions...')
            else
              for (final e in _events)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('${e.event} → ${e.type}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  trailing: Text(DateFormat('HH:mm:ss').format(e.time), style: const TextStyle(fontFamily: 'monospace')),
                ),
          ],
        ),
      ],
    );
  }

  Widget _buildGameMonitor(VpnMonitorState vpnState) {
    final controller = ref.read(vpnMonitorControllerProvider.notifier);
    final isThisModeActive = vpnState.isRunning && vpnState.mode == 'GAME';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        InfoCard(
          title: 'Mode A — Game IP Tracker',
          trailing: StatusBadge(
            label: isThisModeActive ? 'Monitoring' : 'Idle',
            tone: isThisModeActive ? BadgeTone.success : BadgeTone.neutral,
          ),
          children: [
            Text(
              'Uses Android VpnService per-app allowlisting to capture only the selected game\'s connections. Android allows one active VPN at a time.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: _selectedGame?.iconBytes != null
                  ? Image.memory(_selectedGame!.iconBytes!, width: 36, height: 36)
                  : const Icon(Icons.sports_esports_rounded),
              title: Text(_selectedGame?.appLabel ?? vpnState.targetLabel ?? 'No game/app selected'),
              subtitle: Text(_selectedGame?.packageName ?? vpnState.targetPackage ?? 'Tap to choose an installed game or app'),
              trailing: OutlinedButton(
                onPressed: vpnState.isRunning ? null : _pickApp,
                child: const Text('Select'),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: (vpnState.isRunning || _selectedGame == null)
                        ? null
                        : () => controller.startGameMonitor(_selectedGame!),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Start Game Monitor'),
                  ),
                ),
                if (isThisModeActive) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: controller.stopMonitor,
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('Stop'),
                  ),
                ],
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildFilterBar(),
        const SizedBox(height: 12),
        _buildRemoteIpGroupedList(vpnState),
      ],
    );
  }

  Widget _buildAllAppsMonitor(VpnMonitorState vpnState) {
    final controller = ref.read(vpnMonitorControllerProvider.notifier);
    final isThisModeActive = vpnState.isRunning && vpnState.mode == 'ALL_APPS';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        InfoCard(
          title: 'Mode B — All Apps Network Monitor',
          trailing: StatusBadge(
            label: isThisModeActive ? 'Monitoring' : 'Idle',
            tone: isThisModeActive ? BadgeTone.success : BadgeTone.neutral,
          ),
          children: [
            Text(
              'Captures device-wide connections and attributes ownership via Android ConnectivityManager UID APIs (API 29+). Unattributable flows appear as Unknown App.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: vpnState.isRunning ? null : controller.startAllAppsMonitor,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Start All Apps Monitor'),
                  ),
                ),
                if (isThisModeActive) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: controller.stopMonitor,
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('Stop'),
                  ),
                ],
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildFilterBar(),
        const SizedBox(height: 12),
        _buildAppGroupedList(vpnState),
      ],
    );
  }

  Widget _buildFilterBar() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Filter by app or IP...',
              prefixIcon: Icon(Icons.search_rounded),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
          ),
        ),
        const SizedBox(width: 8),
        DropdownButton<String>(
          value: _protoFilter,
          items: const [
            DropdownMenuItem(value: 'ALL', child: Text('All')),
            DropdownMenuItem(value: 'TCP', child: Text('TCP')),
            DropdownMenuItem(value: 'UDP', child: Text('UDP')),
          ],
          onChanged: (v) => setState(() => _protoFilter = v ?? 'ALL'),
        ),
        const SizedBox(width: 4),
        DropdownButton<String>(
          value: _sortBy,
          items: const [
            DropdownMenuItem(value: 'traffic', child: Text('Traffic')),
            DropdownMenuItem(value: 'latency', child: Text('Latency')),
          ],
          onChanged: (v) => setState(() => _sortBy = v ?? 'traffic'),
        ),
      ],
    );
  }

  List<VpnFlowRecord> _filteredFlows(VpnMonitorState vpnState) {
    return vpnState.flows.where((f) {
      if (_protoFilter != 'ALL' && f.protocol != _protoFilter) return false;
      if (_searchQuery.isNotEmpty) {
        final matchIp = f.dstIp.toLowerCase().contains(_searchQuery);
        final matchApp = f.appLabel.toLowerCase().contains(_searchQuery) ||
            f.packageName.toLowerCase().contains(_searchQuery);
        if (!matchIp && !matchApp) return false;
      }
      return true;
    }).toList();
  }

  Widget _buildRemoteIpGroupedList(VpnMonitorState vpnState) {
    final flows = _filteredFlows(vpnState);
    if (flows.isEmpty) {
      return const InfoCard(
        title: 'Remote IPs & Latency',
        children: [Text('No active or captured flows yet. Launch the selected game after starting.')],
      );
    }

    final grouped = <String, List<VpnFlowRecord>>{};
    for (final f in flows) {
      grouped.putIfAbsent(f.dstIp, () => []).add(f);
    }

    final entries = grouped.entries.toList()
      ..sort((a, b) {
        if (_sortBy == 'latency') {
          final la = vpnState.latencies[a.key]?.currentMs ?? 999999;
          final lb = vpnState.latencies[b.key]?.currentMs ?? 999999;
          return la.compareTo(lb);
        }
        final ta = a.value.fold<int>(0, (s, f) => s + f.totalBytes);
        final tb = b.value.fold<int>(0, (s, f) => s + f.totalBytes);
        return tb.compareTo(ta);
      });

    return InfoCard(
      title: 'Remote IPs (${entries.length})',
      children: [
        for (final entry in entries)
          _buildRemoteIpTile(entry.key, entry.value, vpnState.latencies[entry.key]),
      ],
    );
  }

  Widget _buildRemoteIpTile(String ip, List<VpnFlowRecord> flows, RemoteIpLatency? lat) {
    final totalBytes = flows.fold<int>(0, (s, f) => s + f.totalBytes);
    final protos = flows.map((f) => f.protocol).toSet().join('/');
    final latText = lat?.currentMs != null
        ? '${lat!.currentMs!.toStringAsFixed(1)} ms (${lat.measurementType})'
        : (lat?.status ?? 'Probing...');

    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(ip, style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700)),
      subtitle: Text('$protos • ${flows.length} flows • ${_formatBytes(totalBytes)}'),
      trailing: Text(latText, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
      onTap: () => _showRemoteIpDetails(ip, flows, lat),
    );
  }

  Widget _buildAppGroupedList(VpnMonitorState vpnState) {
    final flows = _filteredFlows(vpnState);
    if (flows.isEmpty) {
      return const InfoCard(
        title: 'Applications',
        children: [Text('No flows captured yet.')],
      );
    }

    final grouped = <String, List<VpnFlowRecord>>{};
    for (final f in flows) {
      grouped.putIfAbsent('${f.appLabel}|${f.packageName}', () => []).add(f);
    }

    final entries = grouped.entries.toList()
      ..sort((a, b) {
        final ta = a.value.fold<int>(0, (s, f) => s + f.totalBytes);
        final tb = b.value.fold<int>(0, (s, f) => s + f.totalBytes);
        return tb.compareTo(ta);
      });

    return InfoCard(
      title: 'Apps (${entries.length})',
      children: [
        for (final entry in entries) ...[
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(entry.value.first.appLabel, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              '${entry.value.map((f) => f.dstIp).toSet().length} IPs • ${_formatBytes(entry.value.fold<int>(0, (s, f) => s + f.totalBytes))}',
            ),
            children: [
              for (final f in entry.value)
                ListTile(
                  dense: true,
                  title: Text('${f.dstIp}:${f.dstPort} (${f.protocol})', style: const TextStyle(fontFamily: 'monospace')),
                  subtitle: Text('${f.state} • TX ${_formatBytes(f.bytesTx)} / RX ${_formatBytes(f.bytesRx)}'),
                  trailing: Text(
                    vpnState.latencies[f.dstIp]?.currentMs != null
                        ? '${vpnState.latencies[f.dstIp]!.currentMs!.toStringAsFixed(1)} ms'
                        : (vpnState.latencies[f.dstIp]?.status ?? '—'),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                  onTap: () => _showRemoteIpDetails(f.dstIp, [f], vpnState.latencies[f.dstIp]),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildSessionsTab() {
    final sessionsAsync = ref.watch(vpnSessionsProvider);
    return sessionsAsync.when(
      loading: () => const StateLoadingView(message: 'Loading monitoring sessions...'),
      error: (e, _) => StateErrorView(message: e.toString()),
      data: (sessions) {
        if (sessions.isEmpty) {
          return const StateEmptyView(
            icon: Icons.history_toggle_off_rounded,
            title: 'No Monitoring Sessions',
            subtitle: 'Completed Game Monitor or All Apps Monitor sessions will appear here.',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: sessions.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final s = sessions[i];
            return Card(
              child: ListTile(
                title: Text(
                  s.mode == 'GAME' ? 'Game: ${s.targetLabel ?? s.targetPackage}' : 'All Apps Monitor',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '${DateFormat('MMM d, HH:mm').format(s.startedAt)} • ${s.uniqueIps} IPs • TX ${_formatBytes(s.totalTxBytes)} / RX ${_formatBytes(s.totalRxBytes)}',
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _pickApp() async {
    final selected = await showModalBottomSheet<InstalledAppInfo>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (ctx) => const _InstalledAppPickerSheet(),
    );
    if (selected != null && mounted) {
      setState(() => _selectedGame = selected);
    }
  }

  void _showRemoteIpDetails(String ip, List<VpnFlowRecord> flows, RemoteIpLatency? lat) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: ListView(
          shrinkWrap: true,
          children: [
            Text('Remote IP: $ip', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontFamily: 'monospace', fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (lat != null) ...[
              KeyValueRow(label: 'Measurement Type', value: lat.measurementType),
              KeyValueRow(label: 'Status', value: lat.status),
              KeyValueRow(label: 'Current RTT', value: lat.currentMs != null ? '${lat.currentMs!.toStringAsFixed(2)} ms' : 'Not Measurable', monospace: true),
              KeyValueRow(label: 'Min / Avg / Max', value: lat.minMs != null ? '${lat.minMs!.toStringAsFixed(1)} / ${lat.avgMs!.toStringAsFixed(1)} / ${lat.maxMs!.toStringAsFixed(1)} ms' : '—', monospace: true),
              KeyValueRow(label: 'Jitter', value: lat.jitterMs != null ? '${lat.jitterMs!.toStringAsFixed(2)} ms' : '—', monospace: true),
              KeyValueRow(label: 'Packet Loss', value: '${lat.lossPercent.toStringAsFixed(1)}%', monospace: true),
              const Divider(height: 20),
            ],
            Text('Connections (${flows.length})', style: Theme.of(ctx).textTheme.titleSmall),
            const SizedBox(height: 6),
            for (final f in flows)
              KeyValueRow(
                label: '${f.protocol} :${f.srcPort} → :${f.dstPort}',
                value: '${f.state} • TX ${_formatBytes(f.bytesTx)} / RX ${_formatBytes(f.bytesRx)}',
                monospace: true,
              ),
          ],
        ),
      ),
    );
  }
}

class _InstalledAppPickerSheet extends ConsumerStatefulWidget {
  const _InstalledAppPickerSheet();

  @override
  ConsumerState<_InstalledAppPickerSheet> createState() => _InstalledAppPickerSheetState();
}

class _InstalledAppPickerSheetState extends ConsumerState<_InstalledAppPickerSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final appsAsync = ref.watch(installedAppsProvider);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      builder: (_, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Search installed games & apps...',
                prefixIcon: Icon(Icons.search_rounded),
              ),
              onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: appsAsync.when(
              loading: () => const StateLoadingView(message: 'Loading installed apps...'),
              error: (e, _) => StateErrorView(message: e.toString()),
              data: (apps) {
                final filtered = _q.isEmpty
                    ? apps
                    : apps.where((a) => a.appLabel.toLowerCase().contains(_q) || a.packageName.toLowerCase().contains(_q)).toList();
                return ListView.builder(
                  controller: scrollCtrl,
                  itemCount: filtered.length,
                  itemBuilder: (_, i) {
                    final app = filtered[i];
                    return ListTile(
                      leading: app.iconBytes != null
                          ? Image.memory(app.iconBytes!, width: 36, height: 36)
                          : const Icon(Icons.android_rounded),
                      title: Text(app.appLabel),
                      subtitle: Text(app.packageName),
                      trailing: app.isGame ? const StatusBadge(label: 'GAME', tone: BadgeTone.info) : null,
                      onTap: () => Navigator.of(context).pop(app),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
