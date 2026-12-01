import 'dart:convert';
import 'dart:typed_data';

class InstalledAppInfo {
  const InstalledAppInfo({
    required this.packageName,
    required this.appLabel,
    required this.isGame,
    required this.uid,
    this.iconBytes,
  });

  final String packageName;
  final String appLabel;
  final bool isGame;
  final int uid;
  final Uint8List? iconBytes;

  factory InstalledAppInfo.fromMap(Map<String, dynamic> m) {
    final b64 = m['iconBase64'] as String?;
    return InstalledAppInfo(
      packageName: (m['packageName'] as String?) ?? '',
      appLabel: (m['appLabel'] as String?) ?? 'Unknown App',
      isGame: (m['isGame'] as bool?) ?? false,
      uid: (m['uid'] as int?) ?? -1,
      iconBytes: b64 != null && b64.isNotEmpty ? base64Decode(b64) : null,
    );
  }
}

class VpnFlowRecord {
  const VpnFlowRecord({
    required this.protocol,
    required this.srcIp,
    required this.srcPort,
    required this.dstIp,
    required this.dstPort,
    required this.uid,
    required this.packageName,
    required this.appLabel,
    required this.firstSeenMs,
    required this.lastSeenMs,
    required this.bytesTx,
    required this.bytesRx,
    required this.state,
    this.passiveTcpRttMs,
  });

  final String protocol;
  final String srcIp;
  final int srcPort;
  final String dstIp;
  final int dstPort;
  final int uid;
  final String packageName;
  final String appLabel;
  final int firstSeenMs;
  final int lastSeenMs;
  final int bytesTx;
  final int bytesRx;
  final String state;
  final double? passiveTcpRttMs;

  int get totalBytes => bytesTx + bytesRx;

  factory VpnFlowRecord.fromMap(Map<String, dynamic> m) => VpnFlowRecord(
        protocol: (m['protocol'] as String?) ?? 'TCP',
        srcIp: (m['srcIp'] as String?) ?? '',
        srcPort: (m['srcPort'] as int?) ?? 0,
        dstIp: (m['dstIp'] as String?) ?? '',
        dstPort: (m['dstPort'] as int?) ?? 0,
        uid: (m['uid'] as int?) ?? -1,
        packageName: (m['packageName'] as String?) ?? 'unknown',
        appLabel: (m['appLabel'] as String?) ?? 'Unknown App',
        firstSeenMs: (m['firstSeenMs'] as int?) ?? 0,
        lastSeenMs: (m['lastSeenMs'] as int?) ?? 0,
        bytesTx: (m['bytesTx'] as int?) ?? 0,
        bytesRx: (m['bytesRx'] as int?) ?? 0,
        state: (m['state'] as String?) ?? 'ACTIVE',
        passiveTcpRttMs: (m['passiveTcpRttMs'] as num?)?.toDouble(),
      );

  Map<String, dynamic> toMap() => {
        'protocol': protocol,
        'srcIp': srcIp,
        'srcPort': srcPort,
        'dstIp': dstIp,
        'dstPort': dstPort,
        'uid': uid,
        'packageName': packageName,
        'appLabel': appLabel,
        'firstSeenMs': firstSeenMs,
        'lastSeenMs': lastSeenMs,
        'bytesTx': bytesTx,
        'bytesRx': bytesRx,
        'state': state,
      };
}

class RemoteIpLatency {
  const RemoteIpLatency({
    required this.remoteIp,
    this.currentMs,
    this.minMs,
    this.avgMs,
    this.maxMs,
    this.jitterMs,
    required this.lossPercent,
    required this.measurementType,
    required this.status,
    required this.lastMeasuredMs,
  });

  final String remoteIp;
  final double? currentMs;
  final double? minMs;
  final double? avgMs;
  final double? maxMs;
  final double? jitterMs;
  final double lossPercent;
  final String measurementType;
  final String status;
  final int lastMeasuredMs;

  factory RemoteIpLatency.fromMap(Map<String, dynamic> m) => RemoteIpLatency(
        remoteIp: (m['remoteIp'] as String?) ?? '',
        currentMs: (m['currentMs'] as num?)?.toDouble(),
        minMs: (m['minMs'] as num?)?.toDouble(),
        avgMs: (m['avgMs'] as num?)?.toDouble(),
        maxMs: (m['maxMs'] as num?)?.toDouble(),
        jitterMs: (m['jitterMs'] as num?)?.toDouble(),
        lossPercent: (m['lossPercent'] as num?)?.toDouble() ?? 0.0,
        measurementType: (m['measurementType'] as String?) ?? 'Pending',
        status: (m['status'] as String?) ?? 'Probing',
        lastMeasuredMs: (m['lastMeasuredMs'] as int?) ?? 0,
      );
}

class VpnSessionRecord {
  const VpnSessionRecord({
    required this.id,
    required this.mode,
    this.targetPackage,
    this.targetLabel,
    required this.startedAt,
    this.endedAt,
    required this.totalTxBytes,
    required this.totalRxBytes,
    required this.uniqueIps,
    required this.flows,
  });

  final int id;
  final String mode;
  final String? targetPackage;
  final String? targetLabel;
  final DateTime startedAt;
  final DateTime? endedAt;
  final int totalTxBytes;
  final int totalRxBytes;
  final int uniqueIps;
  final List<VpnFlowRecord> flows;
}
