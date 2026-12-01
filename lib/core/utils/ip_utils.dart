import 'dart:io';

/// Pure-Dart IPv4/IPv6/CIDR/MAC calculation utilities (zero platform dependencies, 100% unit-testable).
class Ipv4SubnetInfo {
  const Ipv4SubnetInfo({
    required this.inputAddress,
    required this.prefixLength,
    required this.networkAddress,
    required this.broadcastAddress,
    required this.subnetMask,
    required this.wildcardMask,
    required this.firstUsableHost,
    required this.lastUsableHost,
    required this.totalAddresses,
    required this.usableHosts,
    required this.ipClass,
    required this.isPrivate,
  });

  final String inputAddress;
  final int prefixLength;
  final String networkAddress;
  final String broadcastAddress;
  final String subnetMask;
  final String wildcardMask;
  final String firstUsableHost;
  final String lastUsableHost;
  final int totalAddresses;
  final int usableHosts;
  final String ipClass;
  final bool isPrivate;
}

abstract final class IpUtils {
  static int ipv4ToInt(String ip) {
    final addr = InternetAddress.tryParse(ip.trim());
    if (addr == null || addr.type != InternetAddressType.IPv4) {
      throw FormatException('Invalid IPv4 address: "$ip"');
    }
    final b = addr.rawAddress;
    return ((b[0] & 0xFF) << 24) |
        ((b[1] & 0xFF) << 16) |
        ((b[2] & 0xFF) << 8) |
        (b[3] & 0xFF);
  }

  static String intToIpv4(int value) {
    final u = value & 0xFFFFFFFF;
    return '${(u >> 24) & 0xFF}.${(u >> 16) & 0xFF}.${(u >> 8) & 0xFF}.${u & 0xFF}';
  }

  static String ipv4ToBinary(String ip) {
    final v = ipv4ToInt(ip);
    return List.generate(4, (i) {
      final octet = (v >> (24 - i * 8)) & 0xFF;
      return octet.toRadixString(2).padLeft(8, '0');
    }).join('.');
  }

  static String ipv4ToHex(String ip) {
    final v = ipv4ToInt(ip);
    return '0x${(v & 0xFFFFFFFF).toRadixString(16).toUpperCase().padLeft(8, '0')}';
  }

  static Ipv4SubnetInfo calculateIpv4Subnet(String cidrOrIp, {int? overridePrefix}) {
    String ipPart = cidrOrIp.trim();
    int? prefix = overridePrefix;
    if (ipPart.contains('/')) {
      final parts = ipPart.split('/');
      if (parts.length != 2) throw FormatException('Invalid CIDR notation: "$cidrOrIp"');
      ipPart = parts[0].trim();
      prefix ??= int.tryParse(parts[1].trim());
    }
    prefix ??= 24;
    if (prefix < 0 || prefix > 32) {
      throw FormatException('CIDR prefix must be between 0 and 32 (got $prefix).');
    }

    final ipInt = ipv4ToInt(ipPart);
    final mask = prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
    final wildcard = (~mask) & 0xFFFFFFFF;
    final network = ipInt & mask;
    final broadcast = network | wildcard;
    final total = 1 << (32 - prefix);

    final int usable;
    final int firstHost;
    final int lastHost;
    if (prefix == 32) {
      usable = 1;
      firstHost = network;
      lastHost = network;
    } else if (prefix == 31) {
      usable = 2; // RFC 3021 point-to-point
      firstHost = network;
      lastHost = broadcast;
    } else {
      usable = total - 2;
      firstHost = network + 1;
      lastHost = broadcast - 1;
    }

    final firstOctet = (ipInt >> 24) & 0xFF;
    final secondOctet = (ipInt >> 16) & 0xFF;
    final String ipClass;
    if (firstOctet < 128) {
      ipClass = 'A';
    } else if (firstOctet < 192) {
      ipClass = 'B';
    } else if (firstOctet < 224) {
      ipClass = 'C';
    } else if (firstOctet < 240) {
      ipClass = 'D (Multicast)';
    } else {
      ipClass = 'E (Reserved)';
    }

    final isPrivate = firstOctet == 10 ||
        (firstOctet == 172 && secondOctet >= 16 && secondOctet <= 31) ||
        (firstOctet == 192 && secondOctet == 168);

    return Ipv4SubnetInfo(
      inputAddress: ipPart,
      prefixLength: prefix,
      networkAddress: intToIpv4(network),
      broadcastAddress: intToIpv4(broadcast),
      subnetMask: intToIpv4(mask),
      wildcardMask: intToIpv4(wildcard),
      firstUsableHost: intToIpv4(firstHost),
      lastUsableHost: intToIpv4(lastHost),
      totalAddresses: total,
      usableHosts: usable,
      ipClass: ipClass,
      isPrivate: isPrivate,
    );
  }

  /// Enumerates host IPv4 addresses in a CIDR block, capped at [maxHosts] for safety.
  static List<String> enumerateHosts(String cidr, {int maxHosts = 512}) {
    final info = calculateIpv4Subnet(cidr);
    if (info.usableHosts > maxHosts) {
      throw FormatException(
        'Subnet has ${info.usableHosts} hosts, exceeding safety limit of $maxHosts.',
      );
    }
    final start = ipv4ToInt(info.firstUsableHost);
    final end = ipv4ToInt(info.lastUsableHost);
    return [for (var i = start; i <= end; i++) intToIpv4(i)];
  }

  /// Normalizes and formats a MAC address in colon, hyphen, Cisco dot, or bare hex format.
  static String normalizeMac(String raw) {
    final hex = raw.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toUpperCase();
    if (hex.length != 12) {
      throw const FormatException('MAC address must contain exactly 12 hexadecimal digits.');
    }
    return List.generate(6, (i) => hex.substring(i * 2, i * 2 + 2)).join(':');
  }

  static String formatMacHyphen(String raw) => normalizeMac(raw).replaceAll(':', '-');

  static String formatMacCisco(String raw) {
    final hex = normalizeMac(raw).replaceAll(':', '');
    return '${hex.substring(0, 4)}.${hex.substring(4, 8)}.${hex.substring(8, 12)}'.toLowerCase();
  }

  /// Expands a compressed IPv6 address to full 8-group 32-hex-digit notation.
  static String expandIpv6(String input) {
    final addr = InternetAddress.tryParse(input.trim());
    if (addr == null || addr.type != InternetAddressType.IPv6) {
      throw FormatException('Invalid IPv6 address: "$input"');
    }
    final b = addr.rawAddress;
    final groups = List.generate(8, (i) {
      final v = ((b[i * 2] & 0xFF) << 8) | (b[i * 2 + 1] & 0xFF);
      return v.toRadixString(16).padLeft(4, '0');
    });
    return groups.join(':');
  }
}
