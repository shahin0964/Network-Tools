import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../../../core/storage/database_helper.dart';
import '../../../core/utils/ip_utils.dart';

class UpnpDevice {
  const UpnpDevice({
    required this.ip,
    required this.server,
    required this.location,
  });

  final String ip;
  final String server;
  final String location;
}

class MdnsServiceRecord {
  const MdnsServiceRecord({
    required this.ip,
    required this.serviceType,
  });

  final String ip;
  final String serviceType;
}

class SavedLanNetwork {
  const SavedLanNetwork({
    required this.cidr,
    this.ssid,
    this.gateway,
    required this.hostsFound,
    required this.lastScannedAt,
  });

  final String cidr;
  final String? ssid;
  final String? gateway;
  final int hostsFound;
  final DateTime lastScannedAt;
}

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

final lanRepositoryProvider = Provider<LanRepository>(
  (ref) => LanRepository(ref.watch(databaseHelperProvider)),
);

class LanRepository {
  LanRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;
  static const List<int> _probePorts = [80, 443, 22, 445, 53, 8080];

  Future<void> saveScannedNetwork({
    required String cidr,
    String? ssid,
    String? gateway,
    required int hostsFound,
  }) async {
    final db = await _dbHelper.database;
    await db.insert(
      'lan_networks',
      {
        'cidr': cidr,
        'ssid': ssid,
        'gateway': gateway,
        'hosts_found': hostsFound,
        'last_scanned_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<SavedLanNetwork>> fetchSavedNetworks() async {
    final db = await _dbHelper.database;
    final rows = await db.query('lan_networks', orderBy: 'last_scanned_at DESC', limit: 20);
    return rows
        .map((r) => SavedLanNetwork(
              cidr: r['cidr'] as String,
              ssid: r['ssid'] as String?,
              gateway: r['gateway'] as String?,
              hostsFound: (r['hosts_found'] as int?) ?? 0,
              lastScannedAt: DateTime.fromMillisecondsSinceEpoch(r['last_scanned_at'] as int),
            ))
        .toList();
  }

  /// Discovers local UPnP/SSDP devices (routers, smart TVs, media servers) via multicast.
  Future<List<UpnpDevice>> discoverUpnpDevices({Duration timeout = const Duration(seconds: 2)}) async {
    final found = <String, UpnpDevice>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      const request = 'M-SEARCH * HTTP/1.1\r\n'
          'HOST: 239.255.255.250:1900\r\n'
          'MAN: "ssdp:discover"\r\n'
          'MX: 2\r\n'
          'ST: ssdp:all\r\n\r\n';
      socket.send(utf8.encode(request), InternetAddress('239.255.255.250'), 1900);

      final completer = Completer<void>();
      final timer = Timer(timeout, () {
        if (!completer.isCompleted) completer.complete();
      });

      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final dg = socket?.receive();
          if (dg == null) return;
          final ip = dg.address.address;
          final text = utf8.decode(dg.data, allowMalformed: true);
          String server = 'UPnP Device';
          String location = '';
          for (final line in text.split('\n')) {
            final lower = line.toLowerCase();
            if (lower.startsWith('server:')) {
              server = line.substring(7).trim();
            } else if (lower.startsWith('location:')) {
              location = line.substring(9).trim();
            }
          }
          found[ip] = UpnpDevice(ip: ip, server: server, location: location);
        }
      });

      await completer.future;
      timer.cancel();
      await sub.cancel();
    } catch (_) {
    } finally {
      socket?.close();
    }
    return found.values.toList();
  }

  /// Discovers mDNS / Bonjour services on the local subnet via UDP multicast 224.0.0.251:5353.
  Future<List<MdnsServiceRecord>> discoverMdnsServices({Duration timeout = const Duration(seconds: 2)}) async {
    final found = <String, MdnsServiceRecord>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      // Standard DNS-SD PTR query for _services._dns-sd._udp.local
      final query = <int>[
        0x00, 0x00, // Transaction ID
        0x00, 0x00, // Flags: standard query
        0x00, 0x01, // Questions: 1
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        9, 95, 115, 101, 114, 118, 105, 99, 101, 115, // _services
        7, 95, 100, 110, 115, 45, 115, 100, // _dns-sd
        4, 95, 117, 100, 112, // _udp
        5, 108, 111, 99, 97, 108, // local
        0x00,
        0x00, 0x0C, // Type PTR
        0x00, 0x01, // Class IN
      ];
      socket.send(query, InternetAddress('224.0.0.251'), 5353);

      final completer = Completer<void>();
      final timer = Timer(timeout, () {
        if (!completer.isCompleted) completer.complete();
      });

      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final dg = socket?.receive();
          if (dg == null) return;
          final ip = dg.address.address;
          final ascii = utf8.decode(dg.data, allowMalformed: true);
          final match = RegExp(r'_[a-zA-Z0-9-]+\._(?:tcp|udp)').firstMatch(ascii);
          final svc = match?.group(0) ?? 'mDNS Responder';
          found['$ip|$svc'] = MdnsServiceRecord(ip: ip, serviceType: svc);
        }
      });

      await completer.future;
      timer.cancel();
      await sub.cancel();
    } catch (_) {
    } finally {
      socket?.close();
    }
    return found.values.toList();
  }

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
