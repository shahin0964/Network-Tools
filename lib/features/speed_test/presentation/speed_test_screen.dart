import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../shared/widgets/network_wave_scaffold.dart';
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

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF161B22) : Colors.white;
    final borderColor = isDark ? const Color(0xFF28303D) : Colors.white;

    final allPoints = [..._dlPoints, ..._ulPoints];
    final rawMax = allPoints.isEmpty ? 100.0 : allPoints.reduce((a, b) => a > b ? a : b);
    final chartMaxY = rawMax <= 10
        ? 10.0
        : rawMax <= 50
            ? ((rawMax / 10).ceil() * 10).toDouble()
            : ((rawMax / 50).ceil() * 50).toDouble();

    return Scaffold(
      extendBody: true,
      body: AppWaveBackground(
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 114),
            child: Column(
              children: [
                // Compact Header matching Home style
                Row(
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
                            TextSpan(text: 'Real-Time '),
                            TextSpan(text: 'Speed Test', style: TextStyle(color: AppBrandColors.blue)),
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
                        onTap: _running ? null : () => ref.invalidate(_activeNetworkProvider),
                        child: const SizedBox(
                          height: 38,
                          width: 38,
                          child: Icon(Icons.refresh_rounded, color: AppBrandColors.blue, size: 20),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Compact Active Connection Card
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderColor, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: AppBrandColors.blue.withValues(alpha: isDark ? 0.08 : 0.10),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Active Connection',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: isDark ? Colors.white : AppBrandColors.navy,
                            ),
                          ),
                          const Spacer(),
                          StatusBadge(
                            label: net == null ? 'Checking...' : (net.isConnected ? net.networkType : 'Offline'),
                            tone: (net?.isConnected ?? false) ? BadgeTone.success : BadgeTone.error,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: _compactStat(
                              isDark,
                              'SSID / Signal',
                              (wifi != null && wifi.isConnected)
                                  ? '${wifi.ssid ?? 'Wi-Fi'}${wifi.rssiDbm != null ? ' (${wifi.rssiDbm} dBm)' : ''}'
                                  : (net?.networkType ?? 'Offline'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _compactStat(
                              isDark,
                              'Router BSSID (MAC)',
                              (wifi != null && wifi.isConnected && wifi.bssid != null)
                                  ? wifi.bssid!
                                  : 'Unavailable',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(child: _compactStat(isDark, 'Local IPv4', net?.localIpv4 ?? 'Unavailable')),
                          const SizedBox(width: 10),
                          Expanded(child: _compactStat(isDark, 'Gateway IP', net?.gateway ?? 'Unavailable')),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // Live Throughput Card (Expanded to fit remaining space cleanly)
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: borderColor, width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: AppBrandColors.blue.withValues(alpha: isDark ? 0.08 : 0.10),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Text(
                              'Live Throughput',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: isDark ? Colors.white : AppBrandColors.navy,
                              ),
                            ),
                            const Spacer(),
                            StatusBadge(
                              label: _sample.phase.toUpperCase(),
                              tone: _sample.phase == 'done' ? BadgeTone.success : BadgeTone.info,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              liveHeadline,
                              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w900,
                                    color: AppBrandColors.blue,
                                  ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              liveByteSub,
                              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                    fontFamily: 'monospace',
                                    color: Theme.of(context).colorScheme.secondary,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ),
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
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: _livePill(
                                isDark,
                                Icons.arrow_downward_rounded,
                                'Download',
                                _sample.phase == 'download' ? _sample.liveMbps : _sample.downloadAvgMbps,
                                AppBrandColors.blue,
                                active: _sample.phase == 'download',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _livePill(
                                isDark,
                                Icons.arrow_upward_rounded,
                                'Upload',
                                _sample.phase == 'upload' ? _sample.liveMbps : _sample.uploadAvgMbps,
                                Theme.of(context).colorScheme.secondary,
                                active: _sample.phase == 'upload',
                              ),
                            ),
                          ],
                        ),
                        if (_running) ...[
                          const SizedBox(height: 6),
                          LinearProgressIndicator(value: _sample.progressFraction > 0 ? _sample.progressFraction : null),
                        ],
                        Expanded(
                          child: (_dlPoints.length >= 2 || _ulPoints.length >= 2)
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                                  child: LineChart(
                                    LineChartData(
                                      minY: 0,
                                      maxY: chartMaxY,
                                      gridData: const FlGridData(show: true, drawVerticalLine: false),
                                      borderData: FlBorderData(show: false),
                                      titlesData: FlTitlesData(
                                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                        bottomTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                        leftTitles: AxisTitles(
                                          sideTitles: SideTitles(
                                            showTitles: true,
                                            reservedSize: 40,
                                            getTitlesWidget: (value, meta) => Text(
                                              value.toInt().toString(),
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      lineBarsData: [
                                        if (_dlPoints.length >= 2)
                                          LineChartBarData(
                                            spots: [for (var i = 0; i < _dlPoints.length; i++) FlSpot(i.toDouble(), _dlPoints[i])],
                                            isCurved: true,
                                            dotData: const FlDotData(show: false),
                                            barWidth: 2.5,
                                            color: AppBrandColors.blue,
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
                                )
                              : Center(
                                  child: Icon(
                                    Icons.show_chart_rounded,
                                    size: 42,
                                    color: AppBrandColors.blue.withValues(alpha: 0.25),
                                  ),
                                ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                ),
                                onPressed: _running || !(net?.isConnected ?? false) ? null : () => _confirmAndRun(net),
                                icon: const Icon(Icons.speed_rounded, size: 18),
                                label: Text(_running ? 'Testing...' : 'Start Real-Time Test'),
                              ),
                            ),
                            if (_running) ...[
                              const SizedBox(width: 8),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                ),
                                onPressed: () => _cancelToken?.cancel('Cancelled by user'),
                                child: const Text('Stop'),
                              ),
                            ],
                          ],
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 6),
                          StatusBadge(label: _error!, tone: BadgeTone.error),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                // Compact 3x2 Measured Summary Card
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderColor, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: AppBrandColors.blue.withValues(alpha: isDark ? 0.08 : 0.10),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Measured Summary',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: isDark ? Colors.white : AppBrandColors.navy,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: _compactStat(
                              isDark,
                              'Download (Avg)',
                              _sample.downloadAvgMbps != null ? _formatSpeedPair(_sample.downloadAvgMbps!) : '—',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _compactStat(
                              isDark,
                              'Upload (Avg)',
                              _sample.uploadAvgMbps != null ? _formatSpeedPair(_sample.uploadAvgMbps!) : '—',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: _compactStat(
                              isDark,
                              'Router Latency',
                              _sample.routerLatencyMs != null ? '${_sample.routerLatencyMs!.toStringAsFixed(1)} ms' : '—',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _compactStat(
                              isDark,
                              'Internet Latency',
                              _sample.internetLatencyMs != null ? '${_sample.internetLatencyMs!.toStringAsFixed(1)} ms' : '—',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: _compactStat(
                              isDark,
                              'Jitter',
                              _sample.jitterMs != null ? '${_sample.jitterMs!.toStringAsFixed(1)} ms' : '—',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: _compactStat(isDark, 'Data Used', '$mbUsed MB')),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _livePill(bool isDark, IconData icon, String label, double? mbps, Color color, {bool active = false}) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: active ? 0.18 : 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: active ? 0.7 : 0.25), width: 1.2),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted),
          ),
          const Spacer(),
          Text(
            mbps != null ? '${mbps.toStringAsFixed(1)} Mbps' : '\u2014',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, fontFamily: 'monospace', color: color),
          ),
        ],
      ),
    );
  }

  Widget _compactStat(bool isDark, String label, String value) {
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
          maxLines: 2,
          softWrap: true,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            fontFamily: 'monospace',
            color: isDark ? Colors.white : AppBrandColors.navy,
          ),
        ),
      ],
    );
  }
}
