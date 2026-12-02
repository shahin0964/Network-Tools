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
  });

  final String id;
  final String name;
  final String region;
  final String downloadUrl;
  final String? uploadUrl;
  final String pingUrl;
  final bool isFastCom;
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
      name: 'Cloudflare Global CDN (speed.cloudflare.com)',
      region: 'Global Anycast',
      downloadUrl: 'https://speed.cloudflare.com/__down?bytes=10000000',
      uploadUrl: 'https://speed.cloudflare.com/__up',
      pingUrl: 'https://speed.cloudflare.com/__down?bytes=0',
    ),
    SpeedTestServer(
      id: 'fast_com',
      name: 'Fast.com / Netflix OCA (Download & Ping)',
      region: 'Netflix Edge',
      downloadUrl: 'https://api.fast.com/netflix/speedtest/v2',
      uploadUrl: null,
      pingUrl: 'https://api.fast.com/netflix/speedtest/v2',
      isFastCom: true,
    ),
    SpeedTestServer(
      id: 'tele2',
      name: 'Tele2 Speedtest (speedtest.tele2.net)',
      region: 'Europe',
      downloadUrl: 'https://speedtest.tele2.net/10MB.zip',
      uploadUrl: 'https://speedtest.tele2.net/upload.php',
      pingUrl: 'https://speedtest.tele2.net/1KB.zip',
    ),
    SpeedTestServer(
      id: 'hetzner_de',
      name: 'Hetzner Falkenstein (fsn1-speed.hetzner.com)',
      region: 'Germany, EU',
      downloadUrl: 'https://fsn1-speed.hetzner.com/10MB.bin',
      uploadUrl: null,
      pingUrl: 'https://fsn1-speed.hetzner.com/',
    ),
    SpeedTestServer(
      id: 'hetzner_fi',
      name: 'Hetzner Helsinki (hel1-speed.hetzner.com)',
      region: 'Finland, EU',
      downloadUrl: 'https://hel1-speed.hetzner.com/10MB.bin',
      uploadUrl: null,
      pingUrl: 'https://hel1-speed.hetzner.com/',
    ),
    SpeedTestServer(
      id: 'hetzner_us',
      name: 'Hetzner Ashburn (ash-speed.hetzner.com)',
      region: 'Virginia, US',
      downloadUrl: 'https://ash-speed.hetzner.com/10MB.bin',
      uploadUrl: null,
      pingUrl: 'https://ash-speed.hetzner.com/',
    ),
    SpeedTestServer(
      id: 'ovh',
      name: 'OVH Proof (proof.ovh.net)',
      region: 'France, EU',
      downloadUrl: 'https://proof.ovh.net/files/10Mb.dat',
      uploadUrl: null,
      pingUrl: 'https://proof.ovh.net/',
    ),
    SpeedTestServer(
      id: 'cachefly',
      name: 'CacheFly Global CDN (cachefly.net)',
      region: 'Global CDN',
      downloadUrl: 'https://cachefly.cachefly.net/10mb.test',
      uploadUrl: null,
      pingUrl: 'https://cachefly.cachefly.net/100kb.test',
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
      if (server.isFastCom) {
        await _dio.head<dynamic>(pingUrl, cancelToken: cancelToken);
      } else {
        await _dio.get<dynamic>(
          pingUrl,
          cancelToken: cancelToken,
          options: Options(responseType: ResponseType.bytes),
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

    // 2. Download (2 x 10 MB streams, or 1 Fast.com stream capped at 15 MB)
    yield SpeedTestProgress(phase: 'download', latencyMs: avgLatency, jitterMs: jitter);
    var dlBytes = 0;
    final dlSw = Stopwatch()..start();
    final streamCount = server.isFastCom ? 1 : 2;
    for (var stream = 0; stream < streamCount; stream++) {
      if (cancelToken.isCancelled) return;
      final res = await _dio.get<List<int>>(
        downloadUrl,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.bytes,
          headers: server.isFastCom ? {'Range': 'bytes=0-15728639'} : null,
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
