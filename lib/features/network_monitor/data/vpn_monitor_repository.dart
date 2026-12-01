import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/platform/native_channel.dart';
import '../../../core/storage/database_helper.dart';
import '../domain/vpn_monitor_models.dart';

class VpnMonitorState {
  const VpnMonitorState({
    this.isRunning = false,
    this.mode = 'NONE',
    this.targetPackage,
    this.targetLabel,
    this.startedAtMs,
    this.flows = const [],
    this.latencies = const {},
    this.errorMessage,
  });

  final bool isRunning;
  final String mode; // NONE | GAME | ALL_APPS
  final String? targetPackage;
  final String? targetLabel;
  final int? startedAtMs;
  final List<VpnFlowRecord> flows;
  final Map<String, RemoteIpLatency> latencies;
  final String? errorMessage;

  VpnMonitorState copyWith({
    bool? isRunning,
    String? mode,
    String? targetPackage,
    String? targetLabel,
    int? startedAtMs,
    List<VpnFlowRecord>? flows,
    Map<String, RemoteIpLatency>? latencies,
    String? errorMessage,
  }) {
    return VpnMonitorState(
      isRunning: isRunning ?? this.isRunning,
      mode: mode ?? this.mode,
      targetPackage: targetPackage ?? this.targetPackage,
      targetLabel: targetLabel ?? this.targetLabel,
      startedAtMs: startedAtMs ?? this.startedAtMs,
      flows: flows ?? this.flows,
      latencies: latencies ?? this.latencies,
      errorMessage: errorMessage,
    );
  }
}

final installedAppsProvider = FutureProvider.autoDispose<List<InstalledAppInfo>>((ref) async {
  final raw = await ref.watch(nativeChannelProvider).invokeList(
    'getInstalledApps',
    {'includeIcons': true},
  );
  return raw.map(InstalledAppInfo.fromMap).toList();
});

final vpnSessionsProvider = FutureProvider.autoDispose<List<VpnSessionRecord>>((ref) async {
  final db = await ref.watch(databaseHelperProvider).database;
  final rows = await db.query('vpn_sessions', orderBy: 'started_at DESC', limit: 30);
  return rows.map((r) {
    final rawFlows = jsonDecode((r['flows_json'] as String?) ?? '[]') as List<dynamic>;
    final flows = rawFlows.map((e) => VpnFlowRecord.fromMap(Map<String, dynamic>.from(e as Map))).toList();
    return VpnSessionRecord(
      id: r['id'] as int,
      mode: r['mode'] as String,
      targetPackage: r['target_package'] as String?,
      targetLabel: r['target_label'] as String?,
      startedAt: DateTime.fromMillisecondsSinceEpoch(r['started_at'] as int),
      endedAt: r['ended_at'] != null ? DateTime.fromMillisecondsSinceEpoch(r['ended_at'] as int) : null,
      totalTxBytes: (r['total_tx_bytes'] as int?) ?? 0,
      totalRxBytes: (r['total_rx_bytes'] as int?) ?? 0,
      uniqueIps: (r['unique_ips'] as int?) ?? 0,
      flows: flows,
    );
  }).toList();
});

final vpnMonitorControllerProvider = NotifierProvider<VpnMonitorController, VpnMonitorState>(
  VpnMonitorController.new,
);

class VpnMonitorController extends Notifier<VpnMonitorState> {
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  VpnMonitorState build() {
    _sub?.cancel();
    _sub = ref.read(nativeChannelProvider).vpnEventStream().listen(_onEvent);
    ref.onDispose(() => _sub?.cancel());
    _syncStatus();
    return const VpnMonitorState();
  }

  Future<void> _syncStatus() async {
    try {
      final status = await ref.read(nativeChannelProvider).invokeMap('getVpnStatus');
      state = state.copyWith(
        isRunning: status['running'] as bool? ?? false,
        mode: (status['mode'] as String?) ?? 'NONE',
        targetPackage: status['targetPackage'] as String?,
      );
    } catch (_) {}
  }

  void _onEvent(Map<String, dynamic> event) {
    final type = event['event'] as String?;
    if (type == 'SNAPSHOT') {
      final rawFlows = event['flows'] as List<dynamic>? ?? const [];
      final rawLat = event['latencies'] as List<dynamic>? ?? const [];
      final flows = rawFlows
          .map((e) => VpnFlowRecord.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      final latMap = <String, RemoteIpLatency>{};
      for (final item in rawLat) {
        final l = RemoteIpLatency.fromMap(Map<String, dynamic>.from(item as Map));
        if (l.remoteIp.isNotEmpty) latMap[l.remoteIp] = l;
      }
      state = state.copyWith(
        isRunning: true,
        mode: (event['mode'] as String?) ?? state.mode,
        targetPackage: (event['targetPackage'] as String?) ?? state.targetPackage,
        flows: flows,
        latencies: latMap,
      );
    } else if (type == 'STATE_CHANGED') {
      final running = event['running'] as bool? ?? false;
      if (!running && state.isRunning) {
        _saveSessionToDb();
      }
      state = state.copyWith(
        isRunning: running,
        mode: running ? ((event['mode'] as String?) ?? state.mode) : 'NONE',
      );
    } else if (type == 'VPN_REVOKED') {
      if (state.isRunning) _saveSessionToDb();
      state = state.copyWith(
        isRunning: false,
        mode: 'NONE',
        errorMessage: 'VPN permission revoked by system or another VPN app.',
      );
    } else if (type == 'PERMISSION_DENIED' || type == 'ERROR') {
      state = state.copyWith(
        isRunning: false,
        mode: 'NONE',
        errorMessage: (event['message'] as String?) ?? 'VPN monitoring error.',
      );
    }
  }

  Future<void> startGameMonitor(InstalledAppInfo app) async {
    state = state.copyWith(
      mode: 'GAME',
      targetPackage: app.packageName,
      targetLabel: app.appLabel,
      startedAtMs: DateTime.now().millisecondsSinceEpoch,
      flows: const [],
      latencies: const {},
      errorMessage: null,
    );
    try {
      await ref.read(nativeChannelProvider).invokeMap('startVpnMonitor', {
        'mode': 'GAME',
        'targetPackage': app.packageName,
        'targetLabel': app.appLabel,
      });
      state = state.copyWith(isRunning: true);
    } catch (e) {
      state = state.copyWith(isRunning: false, mode: 'NONE', errorMessage: e.toString());
    }
  }

  Future<void> startAllAppsMonitor() async {
    state = state.copyWith(
      mode: 'ALL_APPS',
      targetPackage: null,
      targetLabel: null,
      startedAtMs: DateTime.now().millisecondsSinceEpoch,
      flows: const [],
      latencies: const {},
      errorMessage: null,
    );
    try {
      await ref.read(nativeChannelProvider).invokeMap('startVpnMonitor', {
        'mode': 'ALL_APPS',
      });
      state = state.copyWith(isRunning: true);
    } catch (e) {
      state = state.copyWith(isRunning: false, mode: 'NONE', errorMessage: e.toString());
    }
  }

  Future<void> stopMonitor() async {
    try {
      await ref.read(nativeChannelProvider).invokeMap('stopVpnMonitor');
    } catch (_) {}
    if (state.isRunning) {
      await _saveSessionToDb();
    }
    state = state.copyWith(isRunning: false, mode: 'NONE');
  }

  Future<void> _saveSessionToDb() async {
    if (state.startedAtMs == null) return;
    try {
      final db = await ref.read(databaseHelperProvider).database;
      final tx = state.flows.fold<int>(0, (s, f) => s + f.bytesTx);
      final rx = state.flows.fold<int>(0, (s, f) => s + f.bytesRx);
      final ips = state.flows.map((f) => f.dstIp).toSet().length;
      await db.insert('vpn_sessions', {
        'mode': state.mode,
        'target_package': state.targetPackage,
        'target_label': state.targetLabel,
        'started_at': state.startedAtMs,
        'ended_at': DateTime.now().millisecondsSinceEpoch,
        'total_tx_bytes': tx,
        'total_rx_bytes': rx,
        'unique_ips': ips,
        'flows_json': jsonEncode(state.flows.take(100).map((f) => f.toMap()).toList()),
      });
      ref.invalidate(vpnSessionsProvider);
    } catch (_) {}
  }
}
