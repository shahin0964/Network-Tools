import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/utils/ip_utils.dart';

class LanHostResult {
  const LanHostResult({
    required this.ip,
    required this.rttMs,
    this.hostname,
    this.openPorts = const [],
  });

  final String ip;
  final int rttMs;
  final String? hostname;
  final List<int> openPorts;
}

final lanRepositoryProvider = Provider<LanRepository>((ref) => LanRepository());

class LanRepository {
  static const List<int> _probePorts = [80, 443, 22, 445, 53, 8080];

  /// Probes an authorized CIDR or IP range using bounded concurrent TCP probes
  /// and reverse-DNS hostname resolution.
  Stream<({int scanned, int total, LanHostResult? found})> scanRange({
    required String cidr,
    required int timeoutMs,
    required bool Function() isCancelled,
  }) async* {
    final hosts = IpUtils.enumerateHosts(cidr, maxHosts: 512);
    final total = hosts.length;
    var scanned = 0;

    // Process in batches of 24 for safe concurrency without exhausting file descriptors
    const batchSize = 24;
    for (var i = 0; i < hosts.length; i += batchSize) {
      if (isCancelled()) break;
      final end = (i + batchSize).clamp(0, hosts.length);
      final chunk = hosts.sublist(i, end);

      final results = await Future.wait(
        chunk.map((ip) => _probeHost(ip, timeoutMs)),
      );

      for (final res in results) {
        scanned++;
        yield (scanned: scanned, total: total, found: res);
      }
    }
  }

  Future<LanHostResult?> _probeHost(String ip, int timeoutMs) async {
    final sw = Stopwatch()..start();
    final openPorts = <int>[];
    for (final port in _probePorts) {
      Socket? s;
      try {
        s = await Socket.connect(ip, port, timeout: Duration(milliseconds: timeoutMs));
        openPorts.add(port);
        break; // One responsive port confirms host is alive
      } catch (_) {
      } finally {
        await s?.close();
      }
    }
    sw.stop();
    if (openPorts.isEmpty) return null;

    String? hostname;
    try {
      final rev = await InternetAddress(ip).reverse().timeout(const Duration(milliseconds: 500));
      if (rev.host != ip) hostname = rev.host;
    } catch (_) {}

    return LanHostResult(
      ip: ip,
      rttMs: sw.elapsedMilliseconds,
      hostname: hostname,
      openPorts: openPorts,
    );
  }

  /// Sends a Wake-on-LAN magic packet (6x 0xFF + 16x MAC) via UDP broadcast.
  Future<void> sendWakeOnLan({
    required String macAddress,
    String broadcastIp = '255.255.255.255',
    int port = 9,
  }) async {
    final normalized = IpUtils.normalizeMac(macAddress);
    final macBytes = normalized.split(':').map((h) => int.parse(h, radix: 16)).toList();

    final packet = Uint8List(6 + 16 * 6);
    for (var i = 0; i < 6; i++) {
      packet[i] = 0xFF;
    }
    for (var i = 0; i < 16; i++) {
      for (var j = 0; j < 6; j++) {
        packet[6 + i * 6 + j] = macBytes[j];
      }
    }

    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    try {
      socket.broadcastEnabled = true;
      socket.send(packet, InternetAddress(broadcastIp), port);
    } finally {
      socket.close();
    }
  }
}
