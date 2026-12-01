class InterfaceDetail {
  const InterfaceDetail({
    required this.name,
    required this.addresses,
  });

  final String name;
  final List<String> addresses;
}

class PublicIpInfo {
  const PublicIpInfo({
    this.ipv4,
    this.ipv6,
    this.isp,
    this.asn,
    this.country,
    this.city,
    this.region,
    this.error,
  });

  final String? ipv4;
  final String? ipv6;
  final String? isp;
  final String? asn;
  final String? country;
  final String? city;
  final String? region;
  final String? error;
}

class NetworkInfoSnapshot {
  const NetworkInfoSnapshot({
    required this.isConnected,
    required this.networkType,
    required this.isMetered,
    required this.isValidated,
    this.localIpv4,
    this.localIpv6,
    this.gateway,
    this.dnsServers = const [],
    this.interfaceName,
    this.mtu,
    this.interfaces = const [],
    this.publicIp,
  });

  final bool isConnected;
  final String networkType;
  final bool isMetered;
  final bool isValidated;
  final String? localIpv4;
  final String? localIpv6;
  final String? gateway;
  final List<String> dnsServers;
  final String? interfaceName;
  final int? mtu;
  final List<InterfaceDetail> interfaces;
  final PublicIpInfo? publicIp;
}
