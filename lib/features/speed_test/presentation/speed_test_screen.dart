import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../../history/data/history_repository.dart';
import '../../settings/data/settings_repository.dart';
import '../data/speed_test_repository.dart';

class SpeedTestScreen extends ConsumerStatefulWidget {
  const SpeedTestScreen({super.key});

  @override
  ConsumerState<SpeedTestScreen> createState() => _SpeedTestScreenState();
}

class _SpeedTestScreenState extends ConsumerState<SpeedTestScreen> {
  SpeedTestServer _server = SpeedTestRepository.servers.first;
  SpeedTestProgress _progress = const SpeedTestProgress(phase: 'idle');
  CancelToken? _cancelToken;
  bool _running = false;
  String? _error;

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _confirmAndRun() async {
    final settings = ref.read(settingsNotifierProvider);
    if (!settings.speedTestConsentAccepted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Data Usage Warning'),
          content: const Text(
            'Running a speed test transfers ~24 MB of data (20 MB download + 4 MB upload). '
            'If you are on a metered cellular plan, carrier data charges may apply.\n\nProceed?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Run Test')),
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
      _progress = const SpeedTestProgress(phase: 'latency');
    });

    try {
      final repo = ref.read(speedTestRepositoryProvider);
      await for (final p in repo.runTest(server: _server, cancelToken: token)) {
        if (!mounted) break;
        setState(() => _progress = p);
      }
      if (_progress.phase == 'done') {
        await ref.read(historyRepositoryProvider).record(
          toolType: 'Speed Test',
          target: _server.id,
          summary:
              'DL ${_progress.downloadMbps?.toStringAsFixed(1)} Mbps • UL ${_progress.uploadMbps?.toStringAsFixed(1)} Mbps • ${_progress.latencyMs?.toStringAsFixed(0)} ms',
          payload: {
            'downloadMbps': _progress.downloadMbps,
            'uploadMbps': _progress.uploadMbps,
            'latencyMs': _progress.latencyMs,
            'jitterMs': _progress.jitterMs,
            'bytes': _progress.bytesTransferred,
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

  @override
  Widget build(BuildContext context) {
    final mbUsed = (_progress.bytesTransferred / (1024 * 1024)).toStringAsFixed(1);
    return Scaffold(
      appBar: AppBar(title: const Text('Internet Speed Test')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          InfoCard(
            title: 'Test Server',
            children: [
              DropdownButtonFormField<SpeedTestServer>(
                initialValue: _server,
                isExpanded: true,
                items: SpeedTestRepository.servers
                    .map((s) => DropdownMenuItem(
                          value: s,
                          child: Text(
                            '${s.name} • ${s.region}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ))
                    .toList(),
                onChanged: _running ? null : (s) => setState(() => _server = s ?? _server),
              ),
              const SizedBox(height: 8),
              Text(
                _server.uploadUrl == null
                    ? 'Data notice: Transfers ~10–20 MB (Download & Latency only for this CDN).'
                    : 'Data notice: Transfers ~24 MB per test (Download, Upload & Latency).',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _running ? null : _confirmAndRun,
                      icon: const Icon(Icons.speed_rounded),
                      label: Text(_running ? 'Testing (${_progress.phase})...' : 'Start Speed Test'),
                    ),
                  ),
                  if (_running) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => _cancelToken?.cancel('Cancelled by user'),
                      child: const Text('Cancel'),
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
            title: 'Measured Results',
            trailing: StatusBadge(
              label: _progress.phase.toUpperCase(),
              tone: _progress.phase == 'done' ? BadgeTone.success : BadgeTone.info,
            ),
            children: [
              KeyValueRow(
                label: 'Download',
                value: _progress.downloadMbps != null ? '${_progress.downloadMbps!.toStringAsFixed(2)} Mbps' : '—',
                monospace: true,
              ),
              KeyValueRow(
                label: 'Upload',
                value: _progress.uploadUnsupported
                    ? 'N/A (Download-only CDN)'
                    : (_progress.uploadMbps != null ? '${_progress.uploadMbps!.toStringAsFixed(2)} Mbps' : '—'),
                monospace: true,
              ),
              KeyValueRow(
                label: 'Latency (RTT)',
                value: _progress.latencyMs != null ? '${_progress.latencyMs!.toStringAsFixed(1)} ms' : '—',
                monospace: true,
              ),
              KeyValueRow(
                label: 'Jitter',
                value: _progress.jitterMs != null ? '${_progress.jitterMs!.toStringAsFixed(1)} ms' : '—',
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
