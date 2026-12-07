import 'dart:async';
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
  static const String _downloadUrl = 'https://speed.cloudflare.com/__down?bytes=25000000';
  static const String _uploadUrl = 'https://speed.cloudflare.com/__up';

  /// Runs a 100% real-time speed test on the active network interface:
  /// 1) Router/Gateway RTT (if available) + Internet RTT & Jitter
  /// 2) Live streaming Download Mbps (ticked every ~200ms from real received bytes)
  /// 3) Live streaming Upload Mbps (ticked every ~200ms from real sent bytes)
  Stream<LiveSpeedSample> runRealtimeTest({
    String? gatewayIp,
    required CancelToken cancelToken,
  }) {
    final controller = StreamController<LiveSpeedSample>();

    () async {
      try {
        controller.add(const LiveSpeedSample(phase: 'latency', progressFraction: 0.05));

        // 1A. Real Router/Gateway Latency (local Wi-Fi / LAN hop)
        double? routerMs;
        if (gatewayIp != null && gatewayIp.isNotEmpty) {
          try {
            final ping = await _diagnostics.pingOnce(gatewayIp, 1, timeoutMs: 1200);
            if (ping.success) {
              routerMs = ping.rttMs;
            }
          } catch (_) {}
        }

        // 1B. Real Internet Latency & Jitter (5 HTTPS probes)
        final rtts = <double>[];
        for (var i = 0; i < 5; i++) {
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
          rtts.add(sw.elapsedMicroseconds / 1000.0);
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

        // 2. Real-time Download (25 MB stream with live progress callbacks)
        controller.add(
          LiveSpeedSample(
            phase: 'download',
            routerLatencyMs: routerMs,
            internetLatencyMs: avgLatency,
            jitterMs: jitter,
            progressFraction: 0.15,
          ),
        );

        final dlSw = Stopwatch()..start();
        var lastTickMs = 0;
        var lastBytes = 0;
        var totalDlBytes = 0;

        await _dio.get<List<int>>(
          _downloadUrl,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.bytes,
            receiveTimeout: const Duration(seconds: 30),
          ),
          onReceiveProgress: (received, total) {
            totalDlBytes = received;
            final nowMs = dlSw.elapsedMilliseconds;
            final deltaMs = nowMs - lastTickMs;
            if (deltaMs >= 180) {
              final deltaBytes = received - lastBytes;
              final instMbps = (deltaBytes * 8) / (max(deltaMs, 1) * 1000.0);
              final avgMbps = (received * 8) / (max(nowMs, 1) * 1000.0);
              final frac = total > 0 ? 0.15 + 0.45 * (received / total).clamp(0.0, 1.0) : 0.35;
              lastTickMs = nowMs;
              lastBytes = received;
              if (!controller.isClosed) {
                controller.add(
                  LiveSpeedSample(
                    phase: 'download',
                    routerLatencyMs: routerMs,
                    internetLatencyMs: avgLatency,
                    jitterMs: jitter,
                    liveMbps: instMbps,
                    downloadAvgMbps: avgMbps,
                    bytesTransferred: received,
                    progressFraction: frac,
                  ),
                );
              }
            }
          },
        );
        dlSw.stop();
        final finalDlMbps = (totalDlBytes * 8) / (max(dlSw.elapsedMilliseconds, 1) * 1000.0);

        if (cancelToken.isCancelled) {
          await controller.close();
          return;
        }

        // 3. Real-time Upload (8 MB stream with live send progress)
        controller.add(
          LiveSpeedSample(
            phase: 'upload',
            routerLatencyMs: routerMs,
            internetLatencyMs: avgLatency,
            jitterMs: jitter,
            downloadAvgMbps: finalDlMbps,
            bytesTransferred: totalDlBytes,
            progressFraction: 0.60,
          ),
        );

        const uploadSize = 8 * 1024 * 1024;
        final payload = Uint8List(uploadSize);
        final ulSw = Stopwatch()..start();
        var lastUlTickMs = 0;
        var lastUlBytes = 0;
        var totalUlBytes = 0;

        await _dio.post<dynamic>(
          _uploadUrl,
          data: Stream.fromIterable([payload]),
          cancelToken: cancelToken,
          options: Options(
            sendTimeout: const Duration(seconds: 30),
            receiveTimeout: const Duration(seconds: 30),
            headers: {Headers.contentLengthHeader: payload.length},
          ),
          onSendProgress: (sent, total) {
            totalUlBytes = sent;
            final nowMs = ulSw.elapsedMilliseconds;
            final deltaMs = nowMs - lastUlTickMs;
            if (deltaMs >= 180) {
              final deltaBytes = sent - lastUlBytes;
              final instMbps = (deltaBytes * 8) / (max(deltaMs, 1) * 1000.0);
              final avgMbps = (sent * 8) / (max(nowMs, 1) * 1000.0);
              final frac = total > 0 ? 0.60 + 0.40 * (sent / total).clamp(0.0, 1.0) : 0.80;
              lastUlTickMs = nowMs;
              lastUlBytes = sent;
              if (!controller.isClosed) {
                controller.add(
                  LiveSpeedSample(
                    phase: 'upload',
                    routerLatencyMs: routerMs,
                    internetLatencyMs: avgLatency,
                    jitterMs: jitter,
                    liveMbps: instMbps,
                    downloadAvgMbps: finalDlMbps,
                    uploadAvgMbps: avgMbps,
                    bytesTransferred: totalDlBytes + sent,
                    progressFraction: frac,
                  ),
                );
              }
            }
          },
        );
        ulSw.stop();
        final finalUlMbps = (max(totalUlBytes, uploadSize) * 8) / (max(ulSw.elapsedMilliseconds, 1) * 1000.0);

        if (!controller.isClosed) {
          controller.add(
            LiveSpeedSample(
              phase: 'done',
              routerLatencyMs: routerMs,
              internetLatencyMs: avgLatency,
              jitterMs: jitter,
              liveMbps: 0.0,
              downloadAvgMbps: finalDlMbps,
              uploadAvgMbps: finalUlMbps,
              bytesTransferred: totalDlBytes + uploadSize,
              progressFraction: 1.0,
            ),
          );
        }
      } catch (e) {
        if (!controller.isClosed) {
          controller.addError(e);
        }
      } finally {
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    }();

    return controller.stream;
  }
}
