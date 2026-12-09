import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/platform/native_channel.dart';

final diagnosticsRepositoryProvider = Provider<DiagnosticsRepository>((ref) {
  return DiagnosticsRepository(
    ref.watch(nativeChannelProvider),
    ref.watch(dioProvider),
  );
});

class PingSample {
  const PingSample({
    required this.seq,
    required this.ip,
    required this.success,
    required this.method,
    this.rttMs,
    this.error,
  });

  final int seq;
  final String ip;
  final bool success;
  final String method;
  final double? rttMs;
  final String? error;
}

class DnsAnswer {
  const DnsAnswer({
    required this.provider,
    required this.recordType,
    required this.values,
    this.error,
  });

  final String provider;
  final String recordType;
  final List<String> values;
  final String? error;
}

class HttpInspectResult {
  const HttpInspectResult({
    required this.statusCode,
    required this.statusMessage,
    required this.elapsedMs,
    required this.headers,
    required this.bodyPreview,
    required this.redirectLocation,
  });

  final int statusCode;
  final String statusMessage;
  final int elapsedMs;
  final Map<String, List<String>> headers;
  final String bodyPreview;
  final String? redirectLocation;
}

class TlsCertificateResult {
  const TlsCertificateResult({
    required this.host,
    required this.port,
    required this.subject,
    required this.issuer,
    required this.validFrom,
    required this.validUntil,
    required this.daysRemaining,
    required this.sha1Fingerprint,
  });

  final String host;
  final int port;
  final String subject;
  final String issuer;
  final DateTime validFrom;
  final DateTime validUntil;
  final int daysRemaining;
  final String sha1Fingerprint;
}

class IpGeoTag {
  const IpGeoTag({
    required this.ip,
    required this.flag,
    required this.country,
    this.isp,
  });

  final String ip;
  final String flag;
  final String country;
  final String? isp;

  String get displayLabel =>
      isp != null && isp!.isNotEmpty ? '$flag $country ($isp)' : '$flag $country';
}

class DiagnosticsRepository {
  DiagnosticsRepository(this._native, this._dio);

  final NativeChannelService _native;
  final Dio _dio;
  final Map<String, IpGeoTag> _geoCache = {};

  static String countryCodeToFlag(String? code) {
    if (code == null || code.length != 2) return '🌐';
    final upper = code.toUpperCase();
    final a = upper.codeUnitAt(0);
    final b = upper.codeUnitAt(1);
    if (a < 65 || a > 90 || b < 65 || b > 90) return '🌐';
    return String.fromCharCode(0x1F1E6 + a - 65) +
        String.fromCharCode(0x1F1E6 + b - 65);
  }

  static bool _isPrivateOrLocalIp(String ip) {
    final addr = InternetAddress.tryParse(ip);
    if (addr == null) return false;
    if (addr.isLoopback || addr.isLinkLocal) return true;
    if (addr.type == InternetAddressType.IPv4) {
      final b = addr.rawAddress;
      if (b[0] == 10) return true;
      if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true;
      if (b[0] == 192 && b[1] == 168) return true;
    }
    return false;
  }

  /// Resolves country flag and ISP for an IP address (cached in-memory per IP).
  Future<IpGeoTag?> lookupIpGeoTag(String ip) async {
    final clean = ip.trim();
    if (clean.isEmpty) return null;
    if (_geoCache.containsKey(clean)) return _geoCache[clean];
    if (_isPrivateOrLocalIp(clean)) {
      const localTag = IpGeoTag(ip: '', flag: '🏠', country: 'Local LAN');
      _geoCache[clean] = localTag;
      return localTag;
    }
    try {
      final res = await _dio.get<Map<String, dynamic>>('https://ipwho.is/$clean');
      final data = res.data;
      if (data != null && data['success'] == true) {
        final code = data['country_code'] as String?;
        final country = (data['country'] as String?) ?? 'Unknown';
        final conn = data['connection'] as Map<String, dynamic>?;
        final isp = conn?['isp'] as String?;
        final tag = IpGeoTag(
          ip: clean,
          flag: countryCodeToFlag(code),
          country: country,
          isp: isp,
        );
        _geoCache[clean] = tag;
        return tag;
      }
    } catch (_) {}
    return null;
  }

  Future<PingSample> pingOnce(String host, int seq, {int timeoutMs = 2000, int? ttl}) async {
    final m = await _native.invokeMap('pingOnce', {
      'host': host,
      'seq': seq,
      'timeoutMs': timeoutMs,
      if (ttl != null) 'ttl': ttl,
    });
    return PingSample(
      seq: (m['seq'] as int?) ?? seq,
      ip: (m['ip'] as String?) ?? host,
      success: (m['success'] as bool?) ?? false,
      method: (m['method'] as String?) ?? 'UNKNOWN',
      rttMs: (m['rttMs'] as num?)?.toDouble(),
      error: m['error'] as String?,
    );
  }

  Future<({bool reachable, int? rttMs, String? error})> testTcpPort(
    String host,
    int port, {
    int timeoutMs = 2500,
  }) async {
    final sw = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: Duration(milliseconds: timeoutMs));
      sw.stop();
      return (reachable: true, rttMs: sw.elapsedMilliseconds, error: null);
    } catch (e) {
      sw.stop();
      return (reachable: false, rttMs: null, error: e.toString());
    } finally {
      await socket?.close();
    }
  }

  Future<DnsAnswer> queryDoh({
    required String domain,
    required String recordType,
    required String providerName,
    required String endpointUrl,
  }) async {
    try {
      final res = await _dio.get<dynamic>(
        endpointUrl,
        queryParameters: {'name': domain, 'type': recordType},
        options: Options(headers: {'Accept': 'application/dns-json'}),
      );
      final raw = res.data is String ? jsonDecode(res.data as String) : res.data;
      final map = Map<String, dynamic>.from(raw as Map);
      final answers = (map['Answer'] as List<dynamic>? ?? const [])
          .map((a) => (a as Map)['data']?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .toList();
      return DnsAnswer(provider: providerName, recordType: recordType, values: answers);
    } catch (e) {
      return DnsAnswer(
        provider: providerName,
        recordType: recordType,
        values: const [],
        error: e.toString(),
      );
    }
  }

  Future<List<DnsAnswer>> checkDnsPropagation(String domain, String recordType) {
    return Future.wait([
      queryDoh(
        domain: domain,
        recordType: recordType,
        providerName: 'Cloudflare (1.1.1.1)',
        endpointUrl: 'https://cloudflare-dns.com/dns-query',
      ),
      queryDoh(
        domain: domain,
        recordType: recordType,
        providerName: 'Google (8.8.8.8)',
        endpointUrl: 'https://dns.google/resolve',
      ),
      queryDoh(
        domain: domain,
        recordType: recordType,
        providerName: 'Quad9 (9.9.9.9)',
        endpointUrl: 'https://dns.quad9.net:5053/dns-query',
      ),
    ]);
  }

  Future<List<String>> reverseDns(String ip) async {
    final addr = InternetAddress.tryParse(ip.trim());
    if (addr == null) throw FormatException('Invalid IP address: $ip');
    final reversed = await addr.reverse();
    return [reversed.host];
  }

  Future<String> lookupRdapOrWhois(String query) async {
    final clean = query.trim();
    final isIp = InternetAddress.tryParse(clean) != null;
    final rdapUrl = isIp ? 'https://rdap.org/ip/$clean' : 'https://rdap.org/domain/$clean';
    try {
      final res = await _dio.get<dynamic>(rdapUrl);
      if (res.statusCode == 200 && res.data != null) {
        return const JsonEncoder.withIndent('  ').convert(res.data);
      }
    } catch (_) {}

    // Fallback to standard IANA WHOIS port 43
    final socket = await Socket.connect('whois.iana.org', 43, timeout: const Duration(seconds: 8));
    try {
      socket.write('$clean\r\n');
      await socket.flush();
      final chunks = await socket.timeout(const Duration(seconds: 8)).toList();
      return utf8.decode(chunks.expand((e) => e).toList(), allowMalformed: true);
    } finally {
      await socket.close();
    }
  }

  Future<HttpInspectResult> inspectHttp({
    required String url,
    required String method,
  }) async {
    final sw = Stopwatch()..start();
    final res = await _dio.request<dynamic>(
      url,
      options: Options(method: method, responseType: ResponseType.plain),
    );
    sw.stop();
    final bodyStr = res.data?.toString() ?? '';
    final preview = bodyStr.length > 2000 ? '${bodyStr.substring(0, 2000)}\n...(truncated)' : bodyStr;
    return HttpInspectResult(
      statusCode: res.statusCode ?? 0,
      statusMessage: res.statusMessage ?? '',
      elapsedMs: sw.elapsedMilliseconds,
      headers: res.headers.map,
      bodyPreview: preview,
      redirectLocation: res.headers.value('location'),
    );
  }

  Future<TlsCertificateResult> inspectTlsCertificate(String host, {int port = 443}) async {
    final socket = await SecureSocket.connect(
      host.trim(),
      port,
      timeout: const Duration(seconds: 10),
    );
    try {
      final cert = socket.peerCertificate;
      if (cert == null) {
        throw const SocketException('Server did not present an X.509 certificate.');
      }
      final days = cert.endValidity.difference(DateTime.now()).inDays;
      final sha1Hex = cert.sha1
          .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
          .join(':');
      return TlsCertificateResult(
        host: host.trim(),
        port: port,
        subject: cert.subject,
        issuer: cert.issuer,
        validFrom: cert.startValidity,
        validUntil: cert.endValidity,
        daysRemaining: days,
        sha1Fingerprint: sha1Hex,
      );
    } finally {
      await socket.close();
    }
  }

  /// Queries a real SNTP server (UDP port 123) and returns round-trip delay & clock offset in ms.
  Future<({String server, DateTime serverTime, double offsetMs, double delayMs})> checkNtpTimeSync({
    String server = 'time.google.com',
  }) async {
    final addrs = await InternetAddress.lookup(server);
    if (addrs.isEmpty) throw SocketException('Could not resolve $server');
    final target = addrs.first;

    final packet = List<int>.filled(48, 0);
    packet[0] = 0x1B; // LI=0, VN=3, Mode=3 (Client)

    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    try {
      final t1 = DateTime.now().toUtc();
      socket.send(packet, target, 123);

      final completer = Completer<List<int>>();
      final timer = Timer(const Duration(seconds: 4), () {
        if (!completer.isCompleted) {
          completer.completeError(TimeoutException('NTP request to $server timed out.'));
        }
      });

      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final dg = socket.receive();
          if (dg != null && dg.data.length >= 48 && !completer.isCompleted) {
            completer.complete(dg.data);
          }
        }
      });

      final resp = await completer.future;
      final t4 = DateTime.now().toUtc();
      timer.cancel();
      await sub.cancel();

      // NTP Transmit Timestamp (bytes 40..47): seconds since 1900-01-01 + fraction
      const ntpEpochOffsetSec = 2208988800;
      final sec = (resp[40] << 24) | (resp[41] << 16) | (resp[42] << 8) | resp[43];
      final frac = (resp[44] << 24) | (resp[45] << 16) | (resp[46] << 8) | resp[47];
      final unixMs = ((sec - ntpEpochOffsetSec) * 1000.0) + ((frac / 4294967296.0) * 1000.0);
      final serverTime = DateTime.fromMillisecondsSinceEpoch(unixMs.round(), isUtc: true);

      final delayMs = t4.difference(t1).inMicroseconds / 1000.0;
      final midpointMs = (t1.millisecondsSinceEpoch + t4.millisecondsSinceEpoch) / 2.0;
      final offsetMs = unixMs - midpointMs;

      return (
        server: server,
        serverTime: serverTime.toLocal(),
        offsetMs: offsetMs,
        delayMs: delayMs,
      );
    } finally {
      socket.close();
    }
  }
}
