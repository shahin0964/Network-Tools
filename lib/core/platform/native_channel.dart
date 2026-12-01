import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../errors/app_failure.dart';

final nativeChannelProvider = Provider<NativeChannelService>((ref) {
  return NativeChannelService();
});

/// Typed wrapper over MethodChannel('com.network.tools/native') and EventChannel('com.network.tools/monitor').
class NativeChannelService {
  static const _method = MethodChannel('com.network.tools/native');
  static const _monitor = EventChannel('com.network.tools/monitor');
  static const _vpnEvents = EventChannel('com.network.tools/vpn_events');

  int? _cachedSdkInt;

  Future<int> getSdkInt() async {
    if (_cachedSdkInt != null) return _cachedSdkInt!;
    final info = await invokeMap('getSdkInfo');
    final sdk = (info['sdkInt'] as int?) ?? 26;
    _cachedSdkInt = sdk;
    return sdk;
  }

  Future<Map<String, dynamic>> invokeMap(String method, [Map<String, dynamic>? args]) async {
    try {
      final result = await _method.invokeMapMethod<String, dynamic>(method, args);
      return result ?? <String, dynamic>{};
    } on PlatformException catch (e) {
      if (e.code == 'PERMISSION_DENIED') {
        throw PermissionFailure(e.message ?? 'Required Android permission not granted.');
      }
      if (e.code == 'UNSUPPORTED') {
        throw UnsupportedFeatureFailure(e.message ?? 'Feature unsupported on this device.');
      }
      throw NetworkFailure(e.message ?? 'Native platform error (${e.code}).');
    } on MissingPluginException {
      throw const UnsupportedFeatureFailure('Native Android channel unavailable in this runtime.');
    }
  }

  Future<List<Map<String, dynamic>>> invokeList(String method, [Map<String, dynamic>? args]) async {
    try {
      final raw = await _method.invokeMethod<List<dynamic>>(method, args);
      if (raw == null) return const [];
      return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } on PlatformException catch (e) {
      if (e.code == 'PERMISSION_DENIED') {
        throw PermissionFailure(e.message ?? 'Required Android permission not granted.');
      }
      throw NetworkFailure(e.message ?? 'Native platform error (${e.code}).');
    } on MissingPluginException {
      throw const UnsupportedFeatureFailure('Native Android channel unavailable in this runtime.');
    }
  }

  Stream<Map<String, dynamic>> monitorStream() {
    return _monitor.receiveBroadcastStream().map(
          (event) => Map<String, dynamic>.from(event as Map),
        );
  }

  Stream<Map<String, dynamic>> vpnEventStream() {
    return _vpnEvents.receiveBroadcastStream().map(
          (event) => Map<String, dynamic>.from(event as Map),
        );
  }
}
