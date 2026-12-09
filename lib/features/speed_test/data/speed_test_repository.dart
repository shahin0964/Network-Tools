import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/dio_client.dart';
import '../../diagnostics/data/diagnostics_repository.dart';

class LiveSpeedSample {
  const LiveSpeedSample({
    required this.phase, // idle | latency | download | upload | done
    this.routerLatencyMs,
    this.internetLatencyMs,
    this.jitterMs,
    this.liveMbps = 0.0,
    this.downloadAvgMbps,
    this.uploadAvgMbps,
    this.bytesTransferred = 0,
    this.progressFraction = 0.0,
  });

  final String phase;
  final double? routerLatencyMs;
  final double? internetLatencyMs;
  final double? jitterMs;
  final double liveMbps;
  final double? downloadAvgMbps;
  final double? uploadAvgMbps;
  final int bytesTransferred;
  final double progressFraction;
}

final speedTestRepositoryProvider = Provider<SpeedTestRepository>((ref) {
  return SpeedTestRepository(
    ref.watch(dioProvider),
    ref.watch(diagnosticsRepositoryProvider),
  );
});

class SpeedTestRepository {
  SpeedTestRepository(this._dio, this._diagnostics);

  final Dio _dio;
  final DiagnosticsRepository _diagnostics;

  static const String _pingUrl = 'https://speed.cloudflare.com/__down?bytes=0';
  static const String _downloadUrl = 'https://speed.cloudflare.com/__down?bytes=10000000';
  static const String _uploadUrl = 'https://speed.cloudflare.com/__up';

  static const int _downloadDurationMs = 10000;
  static const int _uploadDurationMs = 8000;
  static const int _downloadStreams = 4;
  static const int _uploadStreams = 3;

  /// Runs a 100% real-time, time-based multi-stream speed test with a 1-second sliding window
  /// for smooth, accurate Mbps and MB/s readings.
  Stream<LiveSpeedSample> runRealtimeTest({
    String? gatewayIp,
    required CancelToken cancelToken,
  }) {
    final controller = StreamController<LiveSpeedSample>();

    () async {
      Timer? ticker;
      try {
        controller.add(const LiveSpeedSample(phase: 'latency', progressFraction: 0.04));

        // 1A. Real Router/Gateway Latency
        double? routerMs;
        if (gatewayIp != null && gatewayIp.isNotEmpty) {
          try {
            final ping = await _diagnostics.pingOnce(gatewayIp, 1, timeoutMs: 1200);
            if (ping.success) {
              routerMs = ping.rttMs;
            }
          } catch (_) {}
        }

        // 1B. Real Internet Latency & Jitter (6 HTTPS probes, discard first TLS handshake warmup)
        final rtts = <double>[];
        for (var i = 0; i < 6; i++) {
          if (cancelToken.isCancelled) {
            await controller.close();
            return;
          }
          final sw = Stopwatch()..start();
          await _dio.get<dynamic>(
            _pingUrl,
            cancelToken: cancelToken,
            options: Options(responseType: ResponseType.bytes),
          );
          sw.stop();
          if (i > 0) {
            rtts.add(sw.elapsedMicroseconds / 1000.0);
          }
        }

        final avgLatency = rtts.reduce((a, b) => a + b) / rtts.length;
        var jitter = 0.0;
        if (rtts.length > 1) {
          var diffs = 0.0;
          for (var i = 1; i < rtts.length; i++) {
            diffs += (rtts[i] - rtts[i - 1]).abs();
          }
          jitter = diffs / (rtts.length - 1);
        }

        // 2. Time-based 10s Multi-Stream Download (ResponseType.stream + 1s sliding window)
        final dlSw = Stopwatch()..start();
        var dlTotalBytes = 0;
        final dlHistory = <({int ms, int bytes})>[];
        final dlStopToken = CancelToken();
        cancelToken.whenCancel.then((_) {
          if (!dlStopToken.isCancelled) dlStopToken.cancel('User cancelled');
        });

        // dart:io streaming client: counts bytes chunk-by-chunk without buffering the body in memory.
        final dlClient = HttpClient()
          ..connectionTimeout = const Duration(seconds: 10)
          ..autoUncompress = false;
        cancelToken.whenCancel.then((_) => dlClient.close(force: true));

        ticker = Timer.periodic(const Duration(milliseconds: 200), (t) {
          final elapsed = dlSw.elapsedMilliseconds;
          if (elapsed >= _downloadDurationMs) {
            if (!dlStopToken.isCancelled) dlStopToken.cancel('Duration elapsed');
            // Force-close sockets so stalled streams cannot hang the test.
            dlClient.close(force: true);
            t.cancel();
            return;
          }
          dlHistory.add((ms: elapsed, bytes: dlTotalBytes));
          while (dlHistory.length > 1 && elapsed - dlHistory.first.ms > 1000) {
            dlHistory.removeAt(0);
          }
          final winMs = max(elapsed - dlHistory.first.ms, 1);
          final winBytes = max(dlTotalBytes - dlHistory.first.bytes, 0);
          final liveMbps = (winBytes * 8) / (winMs * 1000.0);
          final avgMbps = (dlTotalBytes * 8) / (max(elapsed, 1) * 1000.0);

          if (!controller.isClosed) {
            controller.add(
              LiveSpeedSample(
                phase: 'download',
                routerLatencyMs: routerMs,
                internetLatencyMs: avgLatency,
                jitterMs: jitter,
                liveMbps: liveMbps,
                downloadAvgMbps: avgMbps,
                bytesTransferred: dlTotalBytes,
                progressFraction: 0.10 + 0.45 * (elapsed / _downloadDurationMs).clamp(0.0, 1.0),
              ),
            );
          }
        });

        Future<void> runDlWorker() async {
          while (!dlStopToken.isCancelled && dlSw.elapsedMilliseconds < _downloadDurationMs) {
            try {
              final req = await dlClient.getUrl(
                Uri.parse('$_downloadUrl&r=${DateTime.now().microsecondsSinceEpoch}'),
              );
              req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
              req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
              req.headers.set(HttpHeaders.userAgentHeader, 'NetworkTools-Android/1.0');
              final resp = await req.close();
              await for (final chunk in resp) {
                if (dlStopToken.isCancelled) break;
                dlTotalBytes += chunk.length;
              }
            } catch (_) {
              if (dlStopToken.isCancelled || cancelToken.isCancelled) break;
              await Future<void>.delayed(const Duration(milliseconds: 200));
            }
          }
        }

        await Future.wait(List.generate(_downloadStreams, (_) => runDlWorker()));
        ticker.cancel();
        dlClient.close(force: true);
        dlSw.stop();
        final finalDlMbps = (dlTotalBytes * 8) / (max(dlSw.elapsedMilliseconds, 1) * 1000.0);

        if (cancelToken.isCancelled) {
          await controller.close();
          return;
        }

        // 3. Time-based 8s Multi-Stream Upload (1s sliding window)
        final ulSw = Stopwatch()..start();
        var ulTotalBytes = 0;
        final ulHistory = <({int ms, int bytes})>[];
        final ulStopToken = CancelToken();
        cancelToken.whenCancel.then((_) {
          if (!ulStopToken.isCancelled) ulStopToken.cancel('User cancelled');
        });
        final uploadChunk = Uint8List(2 * 1024 * 1024);

        ticker = Timer.periodic(const Duration(milliseconds: 200), (t) {
          final elapsed = ulSw.elapsedMilliseconds;
          if (elapsed >= _uploadDurationMs) {
            if (!ulStopToken.isCancelled) ulStopToken.cancel('Duration elapsed');
            t.cancel();
            return;
          }
          ulHistory.add((ms: elapsed, bytes: ulTotalBytes));
          while (ulHistory.length > 1 && elapsed - ulHistory.first.ms > 1000) {
            ulHistory.removeAt(0);
          }
          final winMs = max(elapsed - ulHistory.first.ms, 1);
          final winBytes = max(ulTotalBytes - ulHistory.first.bytes, 0);
          final liveMbps = (winBytes * 8) / (winMs * 1000.0);
          final avgMbps = (ulTotalBytes * 8) / (max(elapsed, 1) * 1000.0);

          if (!controller.isClosed) {
            controller.add(
              LiveSpeedSample(
                phase: 'upload',
                routerLatencyMs: routerMs,
                internetLatencyMs: avgLatency,
                jitterMs: jitter,
                liveMbps: liveMbps,
                downloadAvgMbps: finalDlMbps,
                uploadAvgMbps: avgMbps,
                bytesTransferred: dlTotalBytes + ulTotalBytes,
                progressFraction: 0.55 + 0.45 * (elapsed / _uploadDurationMs).clamp(0.0, 1.0),
              ),
            );
          }
        });

        Future<void> runUlWorker() async {
          while (!ulStopToken.isCancelled && ulSw.elapsedMilliseconds < _uploadDurationMs) {
            var workerLastSent = 0;
            try {
              await _dio.post<dynamic>(
                _uploadUrl,
                data: Stream.fromIterable([uploadChunk]),
                cancelToken: ulStopToken,
                options: Options(
                  sendTimeout: const Duration(seconds: 15),
                  receiveTimeout: const Duration(seconds: 15),
                  headers: {Headers.contentLengthHeader: uploadChunk.length},
                ),
                onSendProgress: (sent, _) {
                  final delta = sent - workerLastSent;
                  if (delta > 0) {
                    ulTotalBytes += delta;
                    workerLastSent = sent;
                  }
                },
              );
            } on DioException catch (e) {
              if (CancelToken.isCancel(e)) break;
            } catch (_) {
              break;
            }
          }
        }

        await Future.wait(List.generate(_uploadStreams, (_) => runUlWorker()));
        ticker.cancel();
        ulSw.stop();
        final finalUlMbps = (ulTotalBytes * 8) / (max(ulSw.elapsedMilliseconds, 1) * 1000.0);

        if (!cancelToken.isCancelled && !controller.isClosed) {
          controller.add(
            LiveSpeedSample(
              phase: 'done',
              routerLatencyMs: routerMs,
              internetLatencyMs: avgLatency,
              jitterMs: jitter,
              liveMbps: 0.0,
              downloadAvgMbps: finalDlMbps,
              uploadAvgMbps: finalUlMbps,
              bytesTransferred: dlTotalBytes + ulTotalBytes,
              progressFraction: 1.0,
            ),
          );
        }
      } catch (e) {
        if (!controller.isClosed) {
          controller.addError(e);
        }
      } finally {
        ticker?.cancel();
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    }();

    return controller.stream;
  }
}
