import 'dart:math';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/dio_client.dart';

class SpeedTestServer {
  const SpeedTestServer({
    required this.id,
    required this.name,
    required this.downloadUrl,
    required this.uploadUrl,
    required this.pingUrl,
  });

  final String id;
  final String name;
  final String downloadUrl;
  final String uploadUrl;
  final String pingUrl;
}

class SpeedTestProgress {
  const SpeedTestProgress({
    required this.phase,
    this.latencyMs,
    this.jitterMs,
    this.downloadMbps,
    this.uploadMbps,
    this.bytesTransferred = 0,
  });

  final String phase; // idle | latency | download | upload | done | cancelled
  final double? latencyMs;
  final double? jitterMs;
  final double? downloadMbps;
  final double? uploadMbps;
  final int bytesTransferred;
}

final speedTestRepositoryProvider = Provider<SpeedTestRepository>((ref) {
  return SpeedTestRepository(ref.watch(dioProvider));
});

class SpeedTestRepository {
  SpeedTestRepository(this._dio);

  final Dio _dio;

  static const List<SpeedTestServer> servers = [
    SpeedTestServer(
      id: 'cloudflare',
      name: 'Cloudflare Global CDN (speed.cloudflare.com)',
      downloadUrl: 'https://speed.cloudflare.com/__down?bytes=10000000',
      uploadUrl: 'https://speed.cloudflare.com/__up',
      pingUrl: 'https://speed.cloudflare.com/__down?bytes=0',
    ),
  ];

  Stream<SpeedTestProgress> runTest({
    required SpeedTestServer server,
    required CancelToken cancelToken,
  }) async* {
    // 1. Latency & Jitter (5 HTTPS HEAD/GET probes)
    yield const SpeedTestProgress(phase: 'latency');
    final rtts = <double>[];
    for (var i = 0; i < 5; i++) {
      if (cancelToken.isCancelled) return;
      final sw = Stopwatch()..start();
      await _dio.get<dynamic>(
        server.pingUrl,
        cancelToken: cancelToken,
        options: Options(responseType: ResponseType.bytes),
      );
      sw.stop();
      rtts.add(sw.elapsedMicroseconds / 1000.0);
    }

    final avgLatency = rtts.reduce((a, b) => a + b) / rtts.length;
    double jitter = 0;
    if (rtts.length > 1) {
      var diffs = 0.0;
      for (var i = 1; i < rtts.length; i++) {
        diffs += (rtts[i] - rtts[i - 1]).abs();
      }
      jitter = diffs / (rtts.length - 1);
    }

    // 2. Download (2 x 10 MB streams)
    yield SpeedTestProgress(phase: 'download', latencyMs: avgLatency, jitterMs: jitter);
    var dlBytes = 0;
    final dlSw = Stopwatch()..start();
    for (var stream = 0; stream < 2; stream++) {
      if (cancelToken.isCancelled) return;
      final res = await _dio.get<List<int>>(
        server.downloadUrl,
        cancelToken: cancelToken,
        options: Options(responseType: ResponseType.bytes),
        onReceiveProgress: (received, _) {},
      );
      dlBytes += res.data?.length ?? 0;
      final secs = max(dlSw.elapsedMilliseconds / 1000.0, 0.05);
      final mbps = (dlBytes * 8) / (secs * 1_000_000);
      yield SpeedTestProgress(
        phase: 'download',
        latencyMs: avgLatency,
        jitterMs: jitter,
        downloadMbps: mbps,
        bytesTransferred: dlBytes,
      );
    }
    dlSw.stop();
    final finalDlMbps = (dlBytes * 8) / (max(dlSw.elapsedMilliseconds / 1000.0, 0.05) * 1_000_000);

    // 3. Upload (4 MB payload)
    yield SpeedTestProgress(
      phase: 'upload',
      latencyMs: avgLatency,
      jitterMs: jitter,
      downloadMbps: finalDlMbps,
      bytesTransferred: dlBytes,
    );
    final payload = Uint8List(4 * 1024 * 1024);
    final ulSw = Stopwatch()..start();
    await _dio.post<dynamic>(
      server.uploadUrl,
      data: Stream.fromIterable([payload]),
      cancelToken: cancelToken,
      options: Options(
        headers: {Headers.contentLengthHeader: payload.length},
      ),
    );
    ulSw.stop();
    final finalUlMbps = (payload.length * 8) / (max(ulSw.elapsedMilliseconds / 1000.0, 0.05) * 1_000_000);

    yield SpeedTestProgress(
      phase: 'done',
      latencyMs: avgLatency,
      jitterMs: jitter,
      downloadMbps: finalDlMbps,
      uploadMbps: finalUlMbps,
      bytesTransferred: dlBytes + payload.length,
    );
  }
}
