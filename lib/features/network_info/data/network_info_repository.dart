import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/platform/native_channel.dart';
import '../domain/network_info_models.dart';

final networkInfoRepositoryProvider = Provider<NetworkInfoRepository>((ref) {
  return NetworkInfoRepository(
    ref.watch(nativeChannelProvider),
    ref.watch(dioProvider),
  );
});

final networkInfoProvider = FutureProvider.autoDispose<NetworkInfoSnapshot>((ref) async {
  return ref.watch(networkInfoRepositoryProvider).fetchFullSnapshot(includePublicIp: true);
});

class NetworkInfoRepository {
  NetworkInfoRepository(this._native, this._dio);

  final NativeChannelService _native;
  final Dio _dio;

  Future<NetworkInfoSnapshot> fetchFullSnapshot({bool includePublicIp = false}) async {
    final link = await _native.invokeMap('getNetworkLinkInfo');
    final interfaces = await _readLocalInterfaces();

    PublicIpInfo? publicIp;
    if (includePublicIp && (link['isConnected'] as bool? ?? false)) {
      publicIp = await fetchPublicIpInfo();
    }

    return NetworkInfoSnapshot(
      isConnected: link['isConnected'] as bool? ?? false,
      networkType: (link['networkType'] as String?) ?? 'Unknown',
      isMetered: link['isMetered'] as bool? ?? false,
      isValidated: link['isValidated'] as bool? ?? false,
      localIpv4: link['localIpv4'] as String?,
      localIpv6: link['localIpv6'] as String?,
      gateway: link['gateway'] as String?,
      dnsServers: (link['dnsServers'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      interfaceName: link['interfaceName'] as String?,
      mtu: link['mtu'] as int?,
      interfaces: interfaces,
      publicIp: publicIp,
    );
  }

  Future<List<InterfaceDetail>> _readLocalInterfaces() async {
    try {
      final list = await NetworkInterface.list(
        includeLoopback: false,
        includeLinkLocal: false,
      );
      return list
          .map((ni) => InterfaceDetail(
                name: ni.name,
                addresses: ni.addresses.map((a) => a.address).toList(),
              ))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<PublicIpInfo> fetchPublicIpInfo() async {
    String? ipv4;
    String? ipv6;
    try {
      final res4 = await _dio.get<Map<String, dynamic>>('https://api.ipify.org?format=json');
      ipv4 = res4.data?['ip'] as String?;
    } catch (_) {}

    try {
      final res6 = await _dio.get<Map<String, dynamic>>('https://api64.ipify.org?format=json');
      final candidate = res6.data?['ip'] as String?;
      if (candidate != null && candidate.contains(':')) {
        ipv6 = candidate;
      }
    } catch (_) {}

    final targetIp = ipv4 ?? ipv6;
    if (targetIp == null) {
      return const PublicIpInfo(error: 'Unable to reach public IP lookup service.');
    }

    try {
      final geo = await _dio.get<Map<String, dynamic>>('https://ipwho.is/$targetIp');
      final data = geo.data;
      if (data != null && data['success'] == true) {
        final conn = data['connection'] as Map<String, dynamic>?;
        return PublicIpInfo(
          ipv4: ipv4,
          ipv6: ipv6,
          isp: conn?['isp'] as String?,
          asn: conn?['asn'] != null ? 'AS${conn!['asn']}' : null,
          country: data['country'] as String?,
          region: data['region'] as String?,
          city: data['city'] as String?,
        );
      }
    } catch (_) {}

    return PublicIpInfo(ipv4: ipv4, ipv6: ipv6);
  }
}
