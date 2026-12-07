import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../../history/data/history_repository.dart';
import '../../network_info/data/network_info_repository.dart';
import '../../network_info/domain/network_info_models.dart';
import '../../settings/data/settings_repository.dart';
import '../../wifi/data/wifi_repository.dart';
import '../../wifi/domain/wifi_models.dart';
import '../data/speed_test_repository.dart';

final _activeNetworkProvider = FutureProvider.autoDispose((ref) async {
  final net = await ref.watch(networkInfoRepositoryProvider).fetchFullSnapshot(includePublicIp: false);
  WifiConnectionDetails? wifi;
  try {
    wifi = await ref.watch(wifiRepositoryProvider).getConnectionDetails();
  } catch (_) {}
  return (net: net, wifi: wifi);
});

class SpeedTestScreen extends ConsumerStatefulWidget {
  const SpeedTestScreen({super.key});

  @override
  ConsumerState<SpeedTestScreen> createState() => _SpeedTestScreenState();
}

class _SpeedTestScreenState extends ConsumerState<SpeedTestScreen> {
  LiveSpeedSample _sample = const LiveSpeedSample(phase: 'idle');
  final List<double> _dlPoints = [];
  final List<double> _ulPoints = [];
  CancelToken? _cancelToken;
  bool _running = false;
  String? _error;

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _confirmAndRun(NetworkInfoSnapshot? net) async {
    final settings = ref.read(settingsNotifierProvider);
    if (!settings.speedTestConsentAccepted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Data Usage Warning'),
          content: const Text(
            'Running a 10s Download + 8s Upload multi-stream speed test transfers variable data '
            'depending on your connection speed (e.g. ~20–250 MB on fast Wi-Fi). '
            'Carrier data charges may apply on cellular networks.\n\nProceed?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Start Test')),
          ],
        ),
      );
      if (ok != true) return;
      await ref.read(settingsNotifierProvider.notifier).setSpeedTestConsent(true);
    }

    final token = CancelToken();
    setState(() {
      _cancelToken = token;
      _running = true;
      _error = null;
      _dlPoints.clear();
      _ulPoints.clear();
      _sample = const LiveSpeedSample(phase: 'latency');
    });

    try {
      final repo = ref.read(speedTestRepositoryProvider);
      await for (final s in repo.runRealtimeTest(
        gatewayIp: net?.gateway,
        cancelToken: token,
      )) {
        if (!mounted) break;
        setState(() {
          _sample = s;
          if (s.phase == 'download' && s.liveMbps > 0) {
            _dlPoints.add(s.liveMbps);
          } else if (s.phase == 'upload' && s.liveMbps > 0) {
            _ulPoints.add(s.liveMbps);
          }
        });
      }

      if (_sample.phase == 'done') {
        await ref.read(historyRepositoryProvider).record(
          toolType: 'Real-Time Speed Test',
          target: net?.networkType ?? 'Active Network',
          summary:
              'DL ${_sample.downloadAvgMbps?.toStringAsFixed(1)} Mbps • UL ${_sample.uploadAvgMbps?.toStringAsFixed(1)} Mbps • ${_sample.internetLatencyMs?.toStringAsFixed(0)} ms',
          payload: {
            'downloadMbps': _sample.downloadAvgMbps,
            'uploadMbps': _sample.uploadAvgMbps,
            'internetLatencyMs': _sample.internetLatencyMs,
            'routerLatencyMs': _sample.routerLatencyMs,
            'jitterMs': _sample.jitterMs,
            'bytes': _sample.bytesTransferred,
          },
        );
      }
    } on DioException catch (e) {
      if (!CancelToken.isCancel(e) && mounted) {
        setState(() => _error = e.message ?? 'Speed test network error');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  String _formatSpeedPair(double mbps) {
    final mbPerSec = mbps / 8.0;
    final byteUnit = mbPerSec >= 1.0
        ? '${mbPerSec.toStringAsFixed(2)} MB/s'
        : '${(mbPerSec * 1024).toStringAsFixed(0)} KB/s';
    return '${mbps.toStringAsFixed(2)} Mbps ($byteUnit)';
  }

  @override
  Widget build(BuildContext context) {
    final activeAsync = ref.watch(_activeNetworkProvider);
    final net = activeAsync.valueOrNull?.net;
    final wifi = activeAsync.valueOrNull?.wifi;
    final mbUsed = (_sample.bytesTransferred / (1024 * 1024)).toStringAsFixed(1);

    final String liveHeadline;
    final String liveByteSub;
    if (_sample.phase == 'download' || _sample.phase == 'upload') {
      liveHeadline = '${_sample.liveMbps.toStringAsFixed(2)} Mbps';
      final mbs = _sample.liveMbps / 8.0;
      liveByteSub = mbs >= 1.0
          ? '${mbs.toStringAsFixed(2)} MB/s'
          : '${(mbs * 1024).toStringAsFixed(0)} KB/s';
    } else if (_sample.phase == 'done' && _sample.downloadAvgMbps != null) {
      liveHeadline = '${_sample.downloadAvgMbps!.toStringAsFixed(2)} Mbps';
      final mbs = _sample.downloadAvgMbps! / 8.0;
      liveByteSub = '${mbs.toStringAsFixed(2)} MB/s avg';
    } else {
      liveHeadline = '0.00 Mbps';
      liveByteSub = '0 KB/s';
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Real-Time Speed Test'),
        actions: [
          IconButton(
            tooltip: 'Refresh Network Info',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _running ? null : () => ref.invalidate(_activeNetworkProvider),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          InfoCard(
            title: 'Active Connection',
            trailing: StatusBadge(
              label: net == null ? 'Checking...' : (net.isConnected ? net.networkType : 'Offline'),
              tone: (net?.isConnected ?? false) ? BadgeTone.success : BadgeTone.error,
            ),
            children: [
              if (wifi != null && wifi.isConnected) ...[
                KeyValueRow(label: 'Wi-Fi SSID', value: wifi.ssid ?? 'Connected (Location/GPS needed for SSID)'),
                if (wifi.bssid != null) KeyValueRow(label: 'Router BSSID', value: wifi.bssid!, monospace: true),
                if (wifi.rssiDbm != null) KeyValueRow(label: 'Signal', value: '${wifi.rssiDbm} dBm', monospace: true),
              ],
              KeyValueRow(label: 'Local IPv4', value: net?.localIpv4 ?? 'Unavailable', monospace: true),
              KeyValueRow(label: 'Gateway IP', value: net?.gateway ?? 'Unavailable', monospace: true),
              const KeyValueRow(label: 'Device MAC', value: 'Restricted by Android OS', copyable: false),
            ],
          ),
          const SizedBox(height: 12),
          InfoCard(
            title: 'Live Throughput',
            trailing: StatusBadge(
              label: _sample.phase.toUpperCase(),
              tone: _sample.phase == 'done' ? BadgeTone.success : BadgeTone.info,
            ),
            children: [
              Center(
                child: Column(
                  children: [
                    Text(
                      liveHeadline,
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                    ),
                    Text(
                      liveByteSub,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontFamily: 'monospace',
                            color: Theme.of(context).colorScheme.secondary,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _sample.phase == 'download'
                          ? 'Live Download Stream (10s • 4x parallel)'
                          : _sample.phase == 'upload'
                              ? 'Live Upload Stream (8s • 3x parallel)'
                              : _sample.phase == 'latency'
                                  ? 'Measuring Router & Internet Latency...'
                                  : _sample.phase == 'done'
                                      ? 'Test Complete'
                                      : 'Ready to test active connection',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (_running) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: _sample.progressFraction > 0 ? _sample.progressFraction : null),
              ],
              if (_dlPoints.length >= 2 || _ulPoints.length >= 2) ...[
                const SizedBox(height: 14),
                SizedBox(
                  height: 140,
                  child: LineChart(
                    LineChartData(
                      minY: 0,
                      gridData: const FlGridData(show: true, drawVerticalLine: false),
                      borderData: FlBorderData(show: false),
                      titlesData: const FlTitlesData(
                        topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 40)),
                      ),
                      lineBarsData: [
                        if (_dlPoints.length >= 2)
                          LineChartBarData(
                            spots: [for (var i = 0; i < _dlPoints.length; i++) FlSpot(i.toDouble(), _dlPoints[i])],
                            isCurved: true,
                            dotData: const FlDotData(show: false),
                            barWidth: 2.5,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        if (_ulPoints.length >= 2)
                          LineChartBarData(
                            spots: [for (var i = 0; i < _ulPoints.length; i++) FlSpot(i.toDouble(), _ulPoints[i])],
                            isCurved: true,
                            dotData: const FlDotData(show: false),
                            barWidth: 2.5,
                            color: Theme.of(context).colorScheme.secondary,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _running || !(net?.isConnected ?? false) ? null : () => _confirmAndRun(net),
                      icon: const Icon(Icons.speed_rounded),
                      label: Text(_running ? 'Testing...' : 'Start Real-Time Test'),
                    ),
                  ),
                  if (_running) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => _cancelToken?.cancel('Cancelled by user'),
                      child: const Text('Stop'),
                    ),
                  ],
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                StatusBadge(label: _error!, tone: BadgeTone.error),
              ],
            ],
          ),
          const SizedBox(height: 12),
          InfoCard(
            title: 'Measured Summary',
            children: [
              KeyValueRow(
                label: 'Download (Avg)',
                value: _sample.downloadAvgMbps != null ? _formatSpeedPair(_sample.downloadAvgMbps!) : '—',
                monospace: true,
              ),
              KeyValueRow(
                label: 'Upload (Avg)',
                value: _sample.uploadAvgMbps != null ? _formatSpeedPair(_sample.uploadAvgMbps!) : '—',
                monospace: true,
              ),
              KeyValueRow(
                label: 'Router Latency',
                value: _sample.routerLatencyMs != null ? '${_sample.routerLatencyMs!.toStringAsFixed(1)} ms' : '—',
                monospace: true,
              ),
              KeyValueRow(
                label: 'Internet Latency',
                value: _sample.internetLatencyMs != null ? '${_sample.internetLatencyMs!.toStringAsFixed(1)} ms' : '—',
                monospace: true,
              ),
              KeyValueRow(
                label: 'Jitter',
                value: _sample.jitterMs != null ? '${_sample.jitterMs!.toStringAsFixed(1)} ms' : '—',
                monospace: true,
              ),
              KeyValueRow(label: 'Data Transferred', value: '$mbUsed MB', monospace: true),
            ],
          ),
        ],
      ),
    );
  }
}
