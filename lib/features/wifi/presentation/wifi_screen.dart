import 'dart:async';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/permissions/permission_service.dart';
import '../../../core/utils/oui_lookup.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../shared/widgets/network_wave_scaffold.dart';
import '../data/wifi_repository.dart';
import '../domain/wifi_models.dart';

class WifiScreen extends ConsumerStatefulWidget {
  const WifiScreen({super.key});

  @override
  ConsumerState<WifiScreen> createState() => _WifiScreenState();
}

class _WifiScreenState extends ConsumerState<WifiScreen> {
  WifiConnectionDetails? _details;
  WifiScanBatch? _scanBatch;
  final List<double> _rssiHistory = [];
  String _selectedBand = '2.4'; // 2.4 | 5 | 6
  bool _loading = true;
  bool _scanning = false;
  String? _error;
  bool _permissionDenied = false;
  bool _permanentlyDenied = false;
  Timer? _pollTimer;
  int _pollTicks = 0;

  @override
  void initState() {
    super.initState();
    _loadInitial();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => _pollLive());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ref.read(wifiRepositoryProvider);
      final details = await repo.getConnectionDetails();
      if (details.rssiDbm != null) {
        _pushRssi(details.rssiDbm!.toDouble());
      }
      WifiScanBatch? batch;
      if (details.hasLocationPermission) {
        batch = await repo.scanNearby(triggerNewScan: false);
      } else {
        _permissionDenied = true;
      }
      if (!mounted) return;
      setState(() {
        _details = details;
        _scanBatch = batch;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _pollLive() async {
    _pollTicks++;
    try {
      final repo = ref.read(wifiRepositoryProvider);
      final details = await repo.getConnectionDetails();
      WifiScanBatch? batch;
      if (details.hasLocationPermission && _pollTicks % 2 == 0) {
        // Refresh cached scan results every 4s; trigger an OS scan every 32s (Android foreground limit: 4 per 2 min).
        final trigger = _pollTicks % 16 == 0;
        batch = await repo.scanNearby(triggerNewScan: trigger);
      }
      if (!mounted) return;
      setState(() {
        _details = details;
        if (details.rssiDbm != null) {
          _pushRssi(details.rssiDbm!.toDouble());
        }
        if (batch != null) {
          _scanBatch = batch;
        }
      });
    } catch (_) {}
  }

  void _pushRssi(double rssi) {
    _rssiHistory.add(rssi);
    if (_rssiHistory.length > 30) {
      _rssiHistory.removeAt(0);
    }
  }

  Future<void> _requestPermissionAndScan() async {
    final permResult = await ref.read(permissionServiceProvider).requestWifiPermissions();
    if (!mounted) return;
    if (permResult == AppPermissionResult.granted) {
      setState(() {
        _permissionDenied = false;
        _permanentlyDenied = false;
      });
      await _triggerScan();
    } else {
      setState(() {
        _permissionDenied = true;
        _permanentlyDenied = permResult == AppPermissionResult.permanentlyDenied;
      });
    }
  }

  Future<void> _triggerScan() async {
    setState(() {
      _scanning = true;
      _error = null;
    });
    try {
      final repo = ref.read(wifiRepositoryProvider);
      final details = await repo.getConnectionDetails();
      final batch = await repo.scanNearby(triggerNewScan: true);
      if (!mounted) return;
      setState(() {
        _details = details;
        _scanBatch = batch;
        _scanning = false;
      });
    } on PermissionFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _permissionDenied = true;
        _error = e.message;
        _scanning = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _scanning = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF161B22) : Colors.white;

    return Scaffold(
      extendBody: true,
      body: AppWaveBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                child: Row(
                  children: [
                    Material(
                      color: cardBg,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => context.canPop() ? context.pop() : context.go('/tools'),
                        child: const SizedBox(
                          height: 38,
                          width: 38,
                          child: Icon(Icons.arrow_back_rounded, color: AppBrandColors.blue, size: 20),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: RichText(
                        text: TextSpan(
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: isDark ? Colors.white : AppBrandColors.navy,
                          ),
                          children: const [
                            TextSpan(text: 'Wi-Fi '),
                            TextSpan(text: 'Analyzer', style: TextStyle(color: AppBrandColors.blue)),
                          ],
                        ),
                      ),
                    ),
                    Material(
                      color: cardBg,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _scanning ? null : _triggerScan,
                        child: SizedBox(
                          height: 38,
                          width: 38,
                          child: _scanning
                              ? const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.radar_rounded, color: AppBrandColors.blue, size: 20),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const StateLoadingView(message: 'Reading Wi-Fi state...')
                    : _error != null && _details == null
                        ? StateErrorView(message: _error!, onRetry: _loadInitial)
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(14, 4, 14, 108),
                            children: [
                              _buildConnectionCard(isDark),
                              const SizedBox(height: 8),
                              if (_rssiHistory.length >= 2) ...[
                                _buildSignalHistoryCard(isDark),
                                const SizedBox(height: 8),
                              ],
                              if (_permissionDenied)
                                Card(
                                  child: StatePermissionDeniedView(
                                    title: 'Location / Nearby Wi-Fi Permission Required',
                                    rationale:
                                        'Android requires Location (and Nearby Wi-Fi on Android 13+) to read SSID, BSSID, and scan nearby access points.',
                                    isPermanentlyDenied: _permanentlyDenied,
                                    onRequestPermission: _requestPermissionAndScan,
                                    onOpenSettings: () => ref.read(permissionServiceProvider).openSystemSettings(),
                                  ),
                                )
                              else ...[
                                if (_scanBatch != null) ...[
                                  _buildChannelOverlapCard(_scanBatch!),
                                  const SizedBox(height: 8),
                                ],
                                _buildNearbyApsTriggerCard(isDark),
                              ],
                            ],
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _compactCard({required bool isDark, required Widget child}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161B22) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: isDark ? const Color(0xFF28303D) : Colors.white, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppBrandColors.blue.withValues(alpha: isDark ? 0.08 : 0.10),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _kvCell(bool isDark, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted,
          ),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            fontFamily: 'monospace',
            color: isDark ? Colors.white : AppBrandColors.navy,
          ),
        ),
      ],
    );
  }

  Widget _buildConnectionCard(bool isDark) {
    final d = _details!;
    final String ssidDisplay;
    if (d.ssid != null) {
      ssidDisplay = d.ssid!;
    } else if (!d.isConnected) {
      ssidDisplay = 'Not connected';
    } else if (!d.hasLocationPermission) {
      ssidDisplay = 'Grant Location for SSID';
    } else if (!d.isLocationEnabled) {
      ssidDisplay = 'Turn on Device GPS';
    } else {
      ssidDisplay = 'SSID Hidden';
    }

    final bssidStr = d.bssid != null
        ? (OuiLookup.lookup(d.bssid) != null ? '${d.bssid} (${OuiLookup.lookup(d.bssid)})' : d.bssid!)
        : 'Unavailable';
    final freqStr = d.frequencyMhz != null ? '${d.frequencyMhz} MHz (Ch ${d.channel ?? "?"})' : 'Unavailable';
    final speedStr = [
      if (d.linkSpeedMbps != null) '${d.linkSpeedMbps} Mbps',
      if (d.wifiStandard != null) d.wifiStandard!,
    ].join(' • ');

    return _compactCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Active Wi-Fi Connection',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : AppBrandColors.navy,
                ),
              ),
              const Spacer(),
              StatusBadge(
                label: d.isConnected ? (d.ssid ?? 'Connected') : (d.isWifiEnabled ? 'Wi-Fi On' : 'Wi-Fi Off'),
                tone: d.isConnected ? BadgeTone.success : BadgeTone.warning,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: _kvCell(isDark, 'SSID', ssidDisplay)),
              const SizedBox(width: 10),
              Expanded(child: _kvCell(isDark, 'Signal (RSSI)', d.rssiDbm != null ? '${d.rssiDbm} dBm' : 'Unavailable')),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: _kvCell(isDark, 'Frequency / Ch', freqStr)),
              const SizedBox(width: 10),
              Expanded(child: _kvCell(isDark, 'Link Speed / Std', speedStr.isNotEmpty ? speedStr : 'Unavailable')),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: _kvCell(isDark, 'Router BSSID', bssidStr)),
              const SizedBox(width: 10),
              Expanded(child: _kvCell(isDark, 'Device MAC', 'Restricted by OS')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSignalHistoryCard(bool isDark) {
    final spots = [
      for (var i = 0; i < _rssiHistory.length; i++) FlSpot(i.toDouble(), _rssiHistory[i]),
    ];
    return _compactCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Live Signal History (dBm)',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: isDark ? Colors.white : AppBrandColors.navy,
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 86,
            child: LineChart(
              LineChartData(
                minY: -100,
                maxY: -20,
                gridData: const FlGridData(show: true, horizontalInterval: 20),
                borderData: FlBorderData(show: false),
                titlesData: const FlTitlesData(
                  topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 34, interval: 20)),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    dotData: const FlDotData(show: false),
                    barWidth: 2.5,
                    color: AppBrandColors.blue,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const List<Color> _apColors = [
    Color(0xFF0878F9), Color(0xFF13C978), Color(0xFFFF9E19), Color(0xFFE5484D),
    Color(0xFF8C49F5), Color(0xFF00B8D9), Color(0xFFFFC53D), Color(0xFFEC4899),
    Color(0xFF84CC16), Color(0xFF64748B),
  ];

  Widget _buildChannelOverlapCard(WifiScanBatch batch) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Map<int, int> overlap;
    final int bestChannel;
    final double minX;
    final double maxX;
    final List<int> axisChannels;
    bool inBand(NearbyWifiAp ap) {
      if (_selectedBand == '6') return ap.frequencyMhz >= 5925;
      if (_selectedBand == '5') return ap.frequencyMhz >= 4900 && ap.frequencyMhz < 5925;
      return ap.frequencyMhz > 0 && ap.frequencyMhz < 4900;
    }

    if (_selectedBand == '5') {
      overlap = WifiRepository.compute5GhzOverlap(batch.networks);
      bestChannel = overlap.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
      minX = 28;
      maxX = 173;
      axisChannels = const [36, 52, 64, 100, 116, 132, 149, 165];
    } else if (_selectedBand == '6') {
      overlap = WifiRepository.compute6GhzOverlap(batch.networks);
      bestChannel = overlap.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
      minX = 0;
      maxX = 235;
      axisChannels = const [5, 37, 69, 101, 133, 165, 197, 229];
    } else {
      overlap = WifiRepository.compute24GhzOverlap(batch.networks);
      bestChannel = [1, 6, 11].reduce((a, b) => (overlap[a] ?? 99) <= (overlap[b] ?? 99) ? a : b);
      minX = -1;
      maxX = 15;
      axisChannels = const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13];
    }

    final connectedBssid = _details?.bssid?.toLowerCase();
    final liveRssi = _details?.rssiDbm;
    final aps = batch.networks.where((ap) => inBand(ap) && ap.channel != null).toList()
      ..sort((a, b) => b.rssiDbm.compareTo(a.rssiDbm));
    final shown = aps.take(10).toList();

    final bars = <LineChartBarData>[];
    for (var i = 0; i < shown.length; i++) {
      final ap = shown[i];
      final isConnected = connectedBssid != null && ap.bssid.toLowerCase() == connectedBssid;
      // The connected AP uses the live 2-second RSSI; others use the latest OS scan value.
      final rssi = (isConnected && liveRssi != null ? liveRssi : ap.rssiDbm).toDouble().clamp(-100.0, -20.0);
      final ch = ap.channel!.toDouble();
      final half = ap.channelWidthMhz / 10.0; // 1 channel number = 5 MHz
      final color = _apColors[i % _apColors.length];
      bars.add(
        LineChartBarData(
          spots: [
            FlSpot(ch - half, -100),
            FlSpot(ch - half * 0.6, rssi),
            FlSpot(ch, rssi),
            FlSpot(ch + half * 0.6, rssi),
            FlSpot(ch + half, -100),
          ],
          isCurved: true,
          curveSmoothness: 0.35,
          preventCurveOverShooting: true,
          barWidth: isConnected ? 3.2 : 1.8,
          color: color,
          dotData: const FlDotData(show: false),
          belowBarData: BarAreaData(show: true, color: color.withValues(alpha: isConnected ? 0.28 : 0.12)),
        ),
      );
    }

    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF697797);

    return _compactCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '$_selectedBand GHz Channel Graph (Live)',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : AppBrandColors.navy,
                ),
              ),
              const Spacer(),
              StatusBadge(label: 'Best: Ch $bestChannel', tone: BadgeTone.info),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final band in const ['2.4', '5', '6'])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ChoiceChip(
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      label: Center(child: Text('$band GHz', style: const TextStyle(fontSize: 12))),
                      selected: _selectedBand == band,
                      onSelected: (_) => setState(() => _selectedBand = band),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 135,
            child: bars.isEmpty
                ? Center(
                    child: Text(
                      'No $_selectedBand GHz access points in the latest Android scan.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  )
                : LineChart(
                    duration: const Duration(milliseconds: 600),
                    curve: Curves.easeOutCubic,
                    LineChartData(
                      minX: minX,
                      maxX: maxX,
                      minY: -100,
                      maxY: -20,
                      clipData: const FlClipData.all(),
                      lineTouchData: const LineTouchData(enabled: false),
                      borderData: FlBorderData(show: false),
                      gridData: const FlGridData(show: true, drawVerticalLine: false, horizontalInterval: 20),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            interval: 20,
                            reservedSize: 34,
                            getTitlesWidget: (val, meta) => Text(
                              val.toInt().toString(),
                              style: TextStyle(fontSize: 10, color: muted),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            interval: 1,
                            reservedSize: 20,
                            getTitlesWidget: (val, meta) {
                              final v = val.round();
                              if ((val - v).abs() > 0.01 || !axisChannels.contains(v)) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text('$v', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
                              );
                            },
                          ),
                        ),
                      ),
                      lineBarsData: bars,
                    ),
                  ),
          ),
          if (shown.isNotEmpty) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 26,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: shown.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final ap = shown[i];
                  final rssiVal = (connectedBssid != null && ap.bssid.toLowerCase() == connectedBssid && liveRssi != null)
                      ? liveRssi
                      : ap.rssiDbm;
                  final c = _apColors[i % _apColors.length];
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: c.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.withValues(alpha: 0.5)),
                    ),
                    child: Text(
                      '${ap.ssid} • Ch ${ap.channel} • $rssiVal dBm',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNearbyApsTriggerCard(bool isDark) {
    final batch = _scanBatch;
    if (batch == null) {
      return _compactCard(
        isDark: isDark,
        child: Row(
          children: [
            const Icon(Icons.wifi_find_rounded, color: AppBrandColors.blue),
            const SizedBox(width: 10),
            const Expanded(child: Text('Nearby Access Points', style: TextStyle(fontWeight: FontWeight.w700))),
            FilledButton.icon(
              onPressed: _triggerScan,
              icon: const Icon(Icons.radar_rounded, size: 16),
              label: const Text('Scan'),
            ),
          ],
        ),
      );
    }

    final timeStr = DateFormat('HH:mm:ss').format(batch.timestamp);
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () {
        Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute<void>(
            builder: (_) => NearbyApsScreen(initialBatch: batch),
          ),
        );
      },
      child: _compactCard(
        isDark: isDark,
        child: Row(
          children: [
            Container(
              height: 40,
              width: 40,
              decoration: BoxDecoration(
                color: AppBrandColors.blue.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.wifi_tethering_rounded, color: AppBrandColors.blue, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Nearby Access Points (${batch.networks.length})',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: isDark ? Colors.white : AppBrandColors.navy,
                    ),
                  ),
                  Text(
                    batch.throttled ? 'OS Throttled (Cached) • Tap to view all' : 'Updated $timeStr • Tap to view all',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppBrandColors.blue, size: 24),
          ],
        ),
      ),
    );
  }
}

class NearbyApsScreen extends ConsumerStatefulWidget {
  const NearbyApsScreen({super.key, required this.initialBatch});

  final WifiScanBatch initialBatch;

  @override
  ConsumerState<NearbyApsScreen> createState() => _NearbyApsScreenState();
}

class _NearbyApsScreenState extends ConsumerState<NearbyApsScreen> {
  late WifiScanBatch _batch;
  String _bandFilter = 'ALL'; // ALL | 2.4 GHz | 5 GHz | 6 GHz
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    _batch = widget.initialBatch;
  }

  Future<void> _rescan() async {
    setState(() => _scanning = true);
    try {
      final fresh = await ref.read(wifiRepositoryProvider).scanNearby(triggerNewScan: true);
      if (mounted) setState(() => _batch = fresh);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF161B22) : Colors.white;
    final timeStr = DateFormat('HH:mm:ss').format(_batch.timestamp);
    final filtered = _bandFilter == 'ALL'
        ? _batch.networks
        : _batch.networks.where((ap) => ap.band == _bandFilter).toList();

    return Scaffold(
      body: AppWaveBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
                child: Row(
                  children: [
                    Material(
                      color: cardBg,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).pop(),
                        child: const SizedBox(
                          height: 38,
                          width: 38,
                          child: Icon(Icons.arrow_back_rounded, color: AppBrandColors.blue, size: 20),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Nearby Access Points (${filtered.length})',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: isDark ? Colors.white : AppBrandColors.navy,
                            ),
                          ),
                          Text(
                            _batch.throttled ? 'OS Throttled (Cached) • $timeStr' : 'Updated $timeStr',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Material(
                      color: cardBg,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _scanning ? null : _rescan,
                        child: SizedBox(
                          height: 38,
                          width: 38,
                          child: _scanning
                              ? const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.radar_rounded, color: AppBrandColors.blue, size: 20),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Row(
                  children: [
                    for (final b in const ['ALL', '2.4 GHz', '5 GHz', '6 GHz'])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: ChoiceChip(
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            label: Center(child: Text(b == 'ALL' ? 'All' : b, style: const TextStyle(fontSize: 11.5))),
                            selected: _bandFilter == b,
                            onSelected: (_) => setState(() => _bandFilter = b),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          'No access points found in $_bandFilter.',
                          style: TextStyle(color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, index) {
                          final ap = filtered[index];
                          final vendor = OuiLookup.lookup(ap.bssid);
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: isDark ? const Color(0xFF28303D) : Colors.white,
                                width: 1.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppBrandColors.blue.withValues(alpha: isDark ? 0.06 : 0.08),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        vendor != null ? '${ap.ssid} • $vendor' : ap.ssid,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13.5,
                                          color: isDark ? Colors.white : AppBrandColors.navy,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${ap.bssid} • ${ap.band} Ch ${ap.channel ?? "?"} (${ap.channelWidthMhz} MHz) • ${ap.securityLabel}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${ap.rssiDbm} dBm',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w800,
                                    color: AppBrandColors.blue,
                                  ),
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
