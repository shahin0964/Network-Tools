import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/network/host_validator.dart';
import '../../../shared/widgets/network_wave_scaffold.dart';
import '../data/diagnostics_repository.dart';

class _HostPingState {
  _HostPingState({required this.host});

  final String host;
  String? resolvedIp;
  IpGeoTag? geo;
  double? lastRttMs;
  bool lastSuccess = false;
  int sent = 0;
  int received = 0;
  double totalRttMs = 0;

  double? get avgMs => received > 0 ? totalRttMs / received : null;
  double get lossPct => sent > 0 ? ((sent - received) * 100.0) / sent : 0;
}

class LivePingScreen extends ConsumerStatefulWidget {
  const LivePingScreen({super.key});

  @override
  ConsumerState<LivePingScreen> createState() => _LivePingScreenState();
}

class _LivePingScreenState extends ConsumerState<LivePingScreen> {
  static const _kPrefsKey = 'live_ping_watchlist_v1';
  static const List<String> _defaultHosts = [
    '1.1.1.1',
    '8.8.8.8',
    'google.com',
    'facebook.com',
  ];

  static const List<String> _quickPresets = [
    '9.9.9.9',
    '208.67.222.222',
    'youtube.com',
    'cloudflare.com',
    'github.com',
  ];

  final List<_HostPingState> _hosts = [];
  bool _isLive = true;
  bool _inFlight = false;
  int _seq = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadHosts();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadHosts() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_kPrefsKey);
    final list = (saved != null && saved.isNotEmpty) ? saved : _defaultHosts;
    if (!mounted) return;
    setState(() {
      _hosts
        ..clear()
        ..addAll(list.map((h) => _HostPingState(host: h)));
    });
    _startLoop();
  }

  Future<void> _saveHosts() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kPrefsKey, _hosts.map((e) => e.host).toList());
  }

  void _startLoop() {
    _timer?.cancel();
    if (!_isLive) return;
    _pingAllOnce();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _pingAllOnce());
  }

  Future<void> _pingAllOnce() async {
    if (!_isLive || _inFlight || _hosts.isEmpty || !mounted) return;
    _inFlight = true;
    _seq++;
    final currentSeq = _seq;
    final repo = ref.read(diagnosticsRepositoryProvider);
    final snapshot = List<_HostPingState>.from(_hosts);

    try {
      await Future.wait(
        snapshot.map((item) async {
          try {
            final sample = await repo.pingOnce(item.host, currentSeq, timeoutMs: 1500);
            item.sent++;
            item.lastSuccess = sample.success;
            if (sample.ip.isNotEmpty) {
              item.resolvedIp = sample.ip;
            }
            if (sample.success && sample.rttMs != null) {
              item.received++;
              item.lastRttMs = sample.rttMs;
              item.totalRttMs += sample.rttMs!;
            } else {
              item.lastRttMs = null;
            }
            if (item.geo == null && item.resolvedIp != null && item.resolvedIp!.isNotEmpty) {
              item.geo = await repo.lookupIpGeoTag(item.resolvedIp!);
            }
          } catch (_) {
            item.sent++;
            item.lastSuccess = false;
            item.lastRttMs = null;
          }
        }),
      );
      if (mounted) setState(() {});
    } finally {
      _inFlight = false;
    }
  }

  Future<void> _addHost(String raw) async {
    final host = raw.trim();
    if (host.isEmpty) return;
    if (!HostValidator.isValidHostOrIp(host)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter a valid IP address or domain name.')),
        );
      }
      return;
    }
    final exists = _hosts.any((h) => h.host.toLowerCase() == host.toLowerCase());
    if (exists) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$host is already in your Live Ping list.')),
        );
      }
      return;
    }
    setState(() {
      _hosts.insert(0, _HostPingState(host: host));
    });
    await _saveHosts();
    if (_isLive) {
      _pingAllOnce();
    }
  }

  Future<void> _removeHost(String host) async {
    setState(() {
      _hosts.removeWhere((h) => h.host == host);
    });
    await _saveHosts();
  }

  Future<void> _showAddDialog() async {
    final controller = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.viewInsetsOf(ctx).bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Add IP or Domain',
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'IP Address or Domain',
                hintText: 'e.g. 1.1.1.1 or pubgmobile.com',
                prefixIcon: Icon(Icons.dns_rounded),
              ),
              onSubmitted: (val) {
                Navigator.of(ctx).pop();
                _addHost(val);
              },
            ),
            const SizedBox(height: 12),
            Text(
              'Quick Add Presets',
              style: Theme.of(ctx).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final preset in _quickPresets)
                  ActionChip(
                    label: Text(preset, style: const TextStyle(fontSize: 12)),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _addHost(preset);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  final text = controller.text;
                  Navigator.of(ctx).pop();
                  _addHost(text);
                },
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add to Live Ping'),
              ),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
  }

  Color _rttColor(double? rtt, bool hasSent) {
    if (!hasSent) return AppBrandColors.muted;
    if (rtt == null) return const Color(0xFFDA1E28);
    if (rtt < 60) return const Color(0xFF13C978);
    if (rtt <= 140) return const Color(0xFFFF9E19);
    return const Color(0xFFDA1E28);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF161B22) : Colors.white;
    final borderColor = isDark ? const Color(0xFF28303D) : Colors.white;

    return Scaffold(
      extendBody: true,
      body: AppWaveBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              NetworkPageHeader(
                icon: Icons.network_ping_rounded,
                titleFirst: 'Live',
                titleSecond: 'Ping',
                subtitle: 'Real-time multi-host latency & country flags',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Material(
                      color: _isLive ? const Color(0xFF13C978).withValues(alpha: 0.16) : cardBg,
                      shape: const StadiumBorder(),
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: () {
                          setState(() => _isLive = !_isLive);
                          if (_isLive) {
                            _startLoop();
                          } else {
                            _timer?.cancel();
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _isLive ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                size: 16,
                                color: _isLive ? const Color(0xFF13C978) : AppBrandColors.blue,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _isLive ? 'LIVE' : 'PAUSED',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: _isLive ? const Color(0xFF13C978) : AppBrandColors.blue,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Material(
                      color: AppBrandColors.blue,
                      shape: const CircleBorder(),
                      elevation: 3,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _showAddDialog,
                        child: const SizedBox(
                          height: 36,
                          width: 36,
                          child: Icon(Icons.add_rounded, color: Colors.white, size: 22),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _hosts.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.network_ping_rounded, size: 46, color: AppBrandColors.blue),
                            const SizedBox(height: 10),
                            const Text('No IPs or domains added yet.', style: TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            FilledButton.icon(
                              onPressed: _showAddDialog,
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('Add IP / Domain'),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 110),
                        itemCount: _hosts.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, index) {
                          final item = _hosts[index];
                          final flag = item.geo?.flag ?? '🌐';
                          final rttColor = _rttColor(item.lastRttMs, item.sent > 0);
                          final rttText = item.sent == 0
                              ? '...'
                              : (item.lastSuccess && item.lastRttMs != null
                                  ? '${item.lastRttMs!.toStringAsFixed(1)} ms'
                                  : 'TIMEOUT');

                          final subtitleParts = <String>[
                            if (item.resolvedIp != null && item.resolvedIp != item.host) item.resolvedIp!,
                            if (item.geo != null)
                              item.geo!.isp != null && item.geo!.isp!.isNotEmpty
                                  ? '${item.geo!.country} • ${item.geo!.isp}'
                                  : item.geo!.country,
                          ];
                          final statsText = item.sent > 0
                              ? 'avg ${item.avgMs?.toStringAsFixed(1) ?? "—"} ms • loss ${item.lossPct.toStringAsFixed(0)}%'
                              : 'Probing...';

                          return Container(
                            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: borderColor, width: 1.5),
                              boxShadow: [
                                BoxShadow(
                                  color: AppBrandColors.blue.withValues(alpha: isDark ? 0.08 : 0.10),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  height: 40,
                                  width: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: AppBrandColors.blue.withValues(alpha: 0.08),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(flag, style: const TextStyle(fontSize: 22)),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.host,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14,
                                          color: isDark ? Colors.white : AppBrandColors.navy,
                                        ),
                                      ),
                                      if (subtitleParts.isNotEmpty)
                                        Text(
                                          subtitleParts.join(' • '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted,
                                          ),
                                        ),
                                      Text(
                                        statsText,
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 10.5,
                                          color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: rttColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: rttColor.withValues(alpha: 0.5)),
                                  ),
                                  child: Text(
                                    rttText,
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w900,
                                      color: rttColor,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remove',
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted,
                                  ),
                                  onPressed: () => _removeHost(item.host),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
