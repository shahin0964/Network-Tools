import 'dart:async';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/permissions/permission_service.dart';
import '../../../core/utils/oui_lookup.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_badge.dart';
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Wi-Fi Analyzer'),
        actions: [
          IconButton(
            tooltip: 'Scan Nearby APs',
            icon: _scanning
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.radar_rounded),
            onPressed: _scanning ? null : _triggerScan,
          ),
        ],
      ),
      body: _loading
          ? const StateLoadingView(message: 'Reading Wi-Fi state...')
          : _error != null && _details == null
              ? StateErrorView(message: _error!, onRetry: _loadInitial)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
                  children: [
                    _buildConnectionCard(),
                    const SizedBox(height: 12),
                    if (_rssiHistory.length >= 2) ...[
                      _buildSignalHistoryCard(),
                      const SizedBox(height: 12),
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
                      if (_scanBatch != null) _buildChannelOverlapCard(_scanBatch!),
                      const SizedBox(height: 12),
                      _buildNearbyApsCard(),
                    ],
                  ],
                ),
    );
  }

  Widget _buildConnectionCard() {
    final d = _details!;
    final String ssidDisplay;
    if (d.ssid != null) {
      ssidDisplay = d.ssid!;
    } else if (!d.isConnected) {
      ssidDisplay = 'Not connected';
    } else if (!d.hasLocationPermission) {
      ssidDisplay = 'Connected (Grant Location for SSID)';
    } else if (!d.isLocationEnabled) {
      ssidDisplay = 'Connected (Turn on Device GPS/Location)';
    } else {
      ssidDisplay = 'Connected (SSID Hidden)';
    }

    return InfoCard(
      title: 'Active Wi-Fi Connection',
      trailing: StatusBadge(
        label: d.isConnected ? (d.ssid ?? 'Connected') : (d.isWifiEnabled ? 'Wi-Fi On' : 'Wi-Fi Off'),
        tone: d.isConnected ? BadgeTone.success : BadgeTone.warning,
      ),
      children: [
        KeyValueRow(label: 'SSID', value: ssidDisplay),
        KeyValueRow(
          label: 'BSSID',
          value: d.bssid != null
              ? (OuiLookup.lookup(d.bssid) != null ? '${d.bssid} (${OuiLookup.lookup(d.bssid)})' : d.bssid!)
              : 'Unavailable',
          monospace: true,
        ),
        KeyValueRow(label: 'Signal (RSSI)', value: d.rssiDbm != null ? '${d.rssiDbm} dBm' : 'Unavailable', monospace: true),
        KeyValueRow(label: 'Frequency / Channel', value: d.frequencyMhz != null ? '${d.frequencyMhz} MHz (Ch ${d.channel ?? "?"})' : 'Unavailable', monospace: true),
        KeyValueRow(label: 'Link Speed', value: d.linkSpeedMbps != null ? '${d.linkSpeedMbps} Mbps' : 'Unavailable', monospace: true),
        if (d.wifiStandard != null) KeyValueRow(label: 'Standard', value: d.wifiStandard!),
        KeyValueRow(label: 'Device MAC', value: d.macAddressNote ?? 'Restricted by Android OS', copyable: false),
      ],
    );
  }

  Widget _buildSignalHistoryCard() {
    final spots = [
      for (var i = 0; i < _rssiHistory.length; i++) FlSpot(i.toDouble(), _rssiHistory[i]),
    ];
    return InfoCard(
      title: 'Live Signal History (dBm)',
      children: [
        SizedBox(
          height: 150,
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
                leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 38, interval: 20)),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: spots,
                  isCurved: true,
                  dotData: const FlDotData(show: false),
                  barWidth: 2.5,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ],
            ),
          ),
        ),
      ],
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

    return InfoCard(
      title: '$_selectedBand GHz Channel Graph (Live)',
      trailing: StatusBadge(label: 'Best: Ch $bestChannel', tone: BadgeTone.info),
      children: [
        Row(
          children: [
            for (final band in const ['2.4', '5', '6'])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ChoiceChip(
                    showCheckmark: false,
                    label: Center(child: Text('$band GHz')),
                    selected: _selectedBand == band,
                    onSelected: (_) => setState(() => _selectedBand = band),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 190,
          child: bars.isEmpty
              ? Center(
                  child: Text(
                    'No $_selectedBand GHz access points in the latest Android scan.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted),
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
                          reservedSize: 36,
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
                          reservedSize: 22,
                          getTitlesWidget: (val, meta) {
                            final v = val.round();
                            if ((val - v).abs() > 0.01 || !axisChannels.contains(v)) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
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
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < shown.length; i++)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: _apColors[i % _apColors.length].withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _apColors[i % _apColors.length].withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    '${shown[i].ssid} \u2022 Ch ${shown[i].channel} \u2022 ${(connectedBssid != null && shown[i].bssid.toLowerCase() == connectedBssid && liveRssi != null) ? liveRssi : shown[i].rssiDbm} dBm',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _apColors[i % _apColors.length]),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 6),
        Text(
          'Connected AP curve updates every 2 s. Other APs refresh on each Android Wi-Fi scan (Android allows ~4 scans per 2 min; disable "Wi-Fi scan throttling" in Developer Options for faster updates).',
          style: TextStyle(fontSize: 10.5, color: muted),
        ),
      ],
    );
  }

  Widget _buildNearbyApsCard() {
    final batch = _scanBatch;
    if (batch == null) {
      return InfoCard(
        title: 'Nearby Access Points',
        children: [
          FilledButton.icon(
            onPressed: _triggerScan,
            icon: const Icon(Icons.radar_rounded),
            label: const Text('Scan Nearby Networks'),
          ),
        ],
      );
    }

    final timeStr = DateFormat('HH:mm:ss').format(batch.timestamp);
    return InfoCard(
      title: 'Nearby Access Points (${batch.networks.length})',
      trailing: StatusBadge(
        label: batch.throttled ? 'OS Throttled (Cached)' : 'Updated $timeStr',
        tone: batch.throttled ? BadgeTone.warning : BadgeTone.neutral,
      ),
      children: [
        if (batch.throttled)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Android limits Wi-Fi scans to 4 times per 2 minutes. Showing latest cached scan results.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        if (batch.networks.isEmpty)
          const Text('No nearby access points returned by Android Wi-Fi scanner.')
        else
          for (final ap in batch.networks)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                OuiLookup.lookup(ap.bssid) != null ? '${ap.ssid} • ${OuiLookup.lookup(ap.bssid)}' : ap.ssid,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text('${ap.bssid} • ${ap.band} Ch ${ap.channel ?? "?"} (${ap.channelWidthMhz} MHz) • ${ap.securityLabel}'),
              trailing: Text(
                '${ap.rssiDbm} dBm',
                style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700),
              ),
            ),
      ],
    );
  }
}
