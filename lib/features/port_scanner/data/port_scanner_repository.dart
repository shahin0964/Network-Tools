import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class PortScanResult {
  const PortScanResult({
    required this.port,
    required this.service,
    required this.rttMs,
    this.banner,
  });

  final int port;
  final String service;
  final int rttMs;
  final String? banner;
}

final portScannerRepositoryProvider = Provider<PortScannerRepository>(
  (ref) => PortScannerRepository(),
);

class PortScannerRepository {
  static const Map<int, String> commonServices = {
    21: 'FTP',
    22: 'SSH',
    23: 'Telnet',
    25: 'SMTP',
    53: 'DNS',
    80: 'HTTP',
    110: 'POP3',
    143: 'IMAP',
    443: 'HTTPS',
    445: 'SMB',
    587: 'SMTP/Submission',
    993: 'IMAPS',
    995: 'POP3S',
    1433: 'MSSQL',
    3306: 'MySQL',
    3389: 'RDP',
    5432: 'PostgreSQL',
    6379: 'Redis',
    8080: 'HTTP-Alt',
    8443: 'HTTPS-Alt',
  };

  static const Map<String, String> presets = {
    'Common (Top 16)': '21,22,23,25,53,80,110,143,443,445,587,993,3306,3389,5432,8080',
    'Web & Proxy': '80,443,3000,5000,8000,8080,8443,8888',
    'Databases': '1433,1521,3306,5432,6379,27017',
  };

  Stream<({int scanned, int total, PortScanResult? open})> scanPorts({
    required String host,
    required List<int> ports,
    required int timeoutMs,
    required bool Function() isCancelled,
  }) async* {
    final total = ports.length;
    var scanned = 0;
    const batchSize = 20;

    for (var i = 0; i < ports.length; i += batchSize) {
      if (isCancelled()) break;
      final end = (i + batchSize).clamp(0, ports.length);
      final chunk = ports.sublist(i, end);

      final results = await Future.wait(
        chunk.map((p) => _checkPort(host, p, timeoutMs)),
      );

      for (final res in results) {
        scanned++;
        yield (scanned: scanned, total: total, open: res);
      }
    }
  }

  Future<PortScanResult?> _checkPort(String host, int port, int timeoutMs) async {
    final sw = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: Duration(milliseconds: timeoutMs));
      sw.stop();

      String? banner;
      try {
        final chunk = await socket.first.timeout(const Duration(milliseconds: 250));
        final text = utf8.decode(chunk, allowMalformed: true).trim();
        if (text.isNotEmpty) {
          banner = text.length > 80 ? '${text.substring(0, 80)}...' : text;
        }
      } catch (_) {}

      return PortScanResult(
        port: port,
        service: commonServices[port] ?? 'TCP/$port',
        rttMs: sw.elapsedMilliseconds,
        banner: banner,
      );
    } catch (_) {
      return null;
    } finally {
      await socket?.close();
    }
  }
}
