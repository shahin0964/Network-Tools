import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/dio_client.dart';

class SpeedTestServer {
  const SpeedTestServer({
    required this.id,
    required this.name,
    required this.region,
    required this.downloadUrl,
    this.uploadUrl,
    required this.pingUrl,
    this.isFastCom = false,
    this.streams = 2,
  });

  final String id;
  final String name;
  final String region;
  final String downloadUrl;
  final String? uploadUrl;
  final String pingUrl;
  final bool isFastCom;
  final int streams;
}

class SpeedTestProgress {
  const SpeedTestProgress({
    required this.phase,
    this.latencyMs,
    this.jitterMs,
    this.downloadMbps,
    this.uploadMbps,
    this.uploadUnsupported = false,
    this.bytesTransferred = 0,
  });

  final String phase; // idle | latency | download | upload | done | cancelled
  final double? latencyMs;
  final double? jitterMs;
  final double? downloadMbps;
  final double? uploadMbps;
  final bool uploadUnsupported;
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
      name: 'Cloudflare Global CDN (Standard)',
      region: 'Global Anycast',
      downloadUrl: 'https://speed.cloudflare.com/__down?bytes=10000000',
      uploadUrl: 'https://speed.cloudflare.com/__up',
      pingUrl: 'https://speed.cloudflare.com/__down?bytes=0',
      streams: 2,
    ),
    SpeedTestServer(
      id: 'cloudflare_25m',
      name: 'Cloudflare Global CDN (High-Speed 50MB)',
      region: 'Global Anycast',
      downloadUrl: 'https://speed.cloudflare.com/__down?bytes=25000000',
      uploadUrl: 'https://speed.cloudflare.com/__up',
      pingUrl: 'https://speed.cloudflare.com/__down?bytes=0',
      streams: 2,
    ),
    SpeedTestServer(
      id: 'fast_com',
      name: 'Fast.com / Netflix OCA',
      region: 'Netflix Edge',
      downloadUrl: 'https://api.fast.com/netflix/speedtest/v2',
      uploadUrl: null,
      pingUrl: 'https://api.fast.com/netflix/speedtest/v2',
      isFastCom: true,
      streams: 1,
    ),
    SpeedTestServer(
      id: 'ovh',
      name: 'OVH Proof (proof.ovh.net)',
      region: 'France, EU',
      downloadUrl: 'https://proof.ovh.net/files/10Mb.dat',
      uploadUrl: null,
      pingUrl: 'https://proof.ovh.net/files/10Mb.dat',
      streams: 1,
    ),
  ];

  Future<String> _resolveFastComUrl(CancelToken cancelToken) async {
    final res = await _dio.get<dynamic>(
      'https://api.fast.com/netflix/speedtest/v2',
      queryParameters: {
        'https': 'true',
        'token': 'YXNkZmFzZGxmbnNkYWZoYXNkZmhrYWxm',
        'urlCount': 3,
      },
      cancelToken: cancelToken,
    );
    final raw = res.data is String ? jsonDecode(res.data as String) : res.data;
    final map = Map<String, dynamic>.from(raw as Map);
    final targets = map['targets'] as List<dynamic>? ?? const [];
    if (targets.isEmpty) {
      throw Exception('Fast.com returned no edge targets.');
    }
    final first = Map<String, dynamic>.from(targets.first as Map);
    return first['url'] as String;
  }

  Stream<SpeedTestProgress> runTest({
    required SpeedTestServer server,
    required CancelToken cancelToken,
  }) async* {
    String downloadUrl = server.downloadUrl;
    String pingUrl = server.pingUrl;

    if (server.isFastCom) {
      downloadUrl = await _resolveFastComUrl(cancelToken);
      pingUrl = downloadUrl;
    }

    // 1. Latency & Jitter (5 HTTPS probes)
    yield const SpeedTestProgress(phase: 'latency');
    final rtts = <double>[];
    for (var i = 0; i < 5; i++) {
      if (cancelToken.isCancelled) return;
      final sw = Stopwatch()..start();
      if (server.id.startsWith('cloudflare')) {
        await _dio.get<dynamic>(
          pingUrl,
          cancelToken: cancelToken,
          options: Options(responseType: ResponseType.bytes),
        );
      } else {
        await _dio.head<dynamic>(
          pingUrl,
          cancelToken: cancelToken,
          options: Options(headers: const {'Connection': 'close'}),
        );
      }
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

    // 2. Download
    yield SpeedTestProgress(phase: 'download', latencyMs: avgLatency, jitterMs: jitter);
    var dlBytes = 0;
    final dlSw = Stopwatch()..start();
    for (var stream = 0; stream < server.streams; stream++) {
      if (cancelToken.isCancelled) return;
      final res = await _dio.get<List<int>>(
        downloadUrl,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 45),
          headers: {
            if (server.isFastCom) 'Range': 'bytes=0-15728639',
            if (!server.id.startsWith('cloudflare')) 'Connection': 'close',
          },
        ),
      );
      dlBytes += res.data?.length ?? 0;
      final secs = max(dlSw.elapsedMilliseconds / 1000.0, 0.05);
      final mbps = (dlBytes * 8) / (secs * 1000000);
      yield SpeedTestProgress(
        phase: 'download',
        latencyMs: avgLatency,
        jitterMs: jitter,
        downloadMbps: mbps,
        bytesTransferred: dlBytes,
      );
    }
    dlSw.stop();
    final finalDlMbps = (dlBytes * 8) / (max(dlSw.elapsedMilliseconds / 1000.0, 0.05) * 1000000);

    // 3. Upload (4 MB payload if server supports upload)
    if (server.uploadUrl == null) {
      yield SpeedTestProgress(
        phase: 'done',
        latencyMs: avgLatency,
        jitterMs: jitter,
        downloadMbps: finalDlMbps,
        uploadMbps: null,
        uploadUnsupported: true,
        bytesTransferred: dlBytes,
      );
      return;
    }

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
      server.uploadUrl!,
      data: Stream.fromIterable([payload]),
      cancelToken: cancelToken,
      options: Options(
        sendTimeout: const Duration(seconds: 45),
        receiveTimeout: const Duration(seconds: 45),
        headers: {Headers.contentLengthHeader: payload.length},
      ),
    );
    ulSw.stop();
    final finalUlMbps = (payload.length * 8) / (max(ulSw.elapsedMilliseconds / 1000.0, 0.05) * 1000000);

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
