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
  bool _loading = true;
  bool _scanning = false;
  String? _error;
  bool _permissionDenied = false;
  bool _permanentlyDenied = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _loadInitial();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => _pollConnectionOnly());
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

  Future<void> _pollConnectionOnly() async {
    try {
      final details = await ref.read(wifiRepositoryProvider).getConnectionDetails();
      if (!mounted) return;
      setState(() {
        _details = details;
        if (details.rssiDbm != null) {
          _pushRssi(details.rssiDbm!.toDouble());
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
                  padding: const EdgeInsets.all(16),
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

  Widget _buildChannelOverlapCard(WifiScanBatch batch) {
    final overlap = WifiRepository.compute24GhzOverlap(batch.networks);
    final bestChannel = [1, 6, 11].reduce((a, b) => (overlap[a] ?? 99) <= (overlap[b] ?? 99) ? a : b);

    return InfoCard(
      title: '2.4 GHz Channel Congestion',
      trailing: StatusBadge(label: 'Best: Ch $bestChannel', tone: BadgeTone.info),
      children: [
        SizedBox(
          height: 140,
          child: BarChart(
            BarChartData(
              borderData: FlBorderData(show: false),
              gridData: const FlGridData(show: true, drawVerticalLine: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 28)),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (val, _) => Text('${val.toInt()}', style: const TextStyle(fontSize: 10)),
                  ),
                ),
              ),
              barGroups: overlap.entries
                  .map((e) => BarChartGroupData(
                        x: e.key,
                        barRods: [
                          BarChartRodData(
                            toY: e.value.toDouble(),
                            width: 10,
                            color: e.value <= 1
                                ? const Color(0xFF198038)
                                : e.value <= 3
                                    ? const Color(0xFFB28600)
                                    : const Color(0xFFDA1E28),
                          ),
                        ],
                      ))
                  .toList(),
            ),
          ),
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
