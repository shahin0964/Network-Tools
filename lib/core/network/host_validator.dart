import 'dart:io';

/// Validates hostnames, IPv4/IPv6 literals, ports, and CIDR inputs before executing network operations.
abstract final class HostValidator {
  static final RegExp _hostnameRegex = RegExp(
    r'^(?=.{1,253}$)(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)*[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$',
  );

  static bool isValidIp(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return false;
    return InternetAddress.tryParse(trimmed) != null;
  }

  static bool isValidIpv4(String input) {
    final addr = InternetAddress.tryParse(input.trim());
    return addr != null && addr.type == InternetAddressType.IPv4;
  }

  static bool isValidIpv6(String input) {
    final addr = InternetAddress.tryParse(input.trim());
    return addr != null && addr.type == InternetAddressType.IPv6;
  }

  static bool isValidHostname(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty || trimmed.contains(' ')) return false;
    return _hostnameRegex.hasMatch(trimmed);
  }

  static bool isValidHostOrIp(String input) => isValidIp(input) || isValidHostname(input);

  static bool isValidPort(int port) => port >= 1 && port <= 65535;

  /// Parses a port range expression like "80", "20-25,80,443" into sorted unique valid ports.
  /// Enforces [maxPorts] to prevent accidental huge scans.
  static List<int> parsePortList(String input, {int maxPorts = 1024}) {
    final ports = <int>{};
    final tokens = input.split(',');
    for (final raw in tokens) {
      final token = raw.trim();
      if (token.isEmpty) continue;
      if (token.contains('-')) {
        final parts = token.split('-');
        if (parts.length != 2) {
          throw FormatException('Invalid port range: "$token"');
        }
        final start = int.tryParse(parts[0].trim());
        final end = int.tryParse(parts[1].trim());
        if (start == null || end == null || !isValidPort(start) || !isValidPort(end) || start > end) {
          throw FormatException('Invalid port range: "$token"');
        }
        for (var p = start; p <= end; p++) {
          ports.add(p);
          if (ports.length > maxPorts) {
            throw FormatException('Port selection exceeds safety limit of $maxPorts ports.');
          }
        }
      } else {
        final port = int.tryParse(token);
        if (port == null || !isValidPort(port)) {
          throw FormatException('Invalid port: "$token"');
        }
        ports.add(port);
        if (ports.length > maxPorts) {
          throw FormatException('Port selection exceeds safety limit of $maxPorts ports.');
        }
      }
    }
    if (ports.isEmpty) {
      throw const FormatException('Enter at least one valid port (1-65535).');
    }
    final sorted = ports.toList()..sort();
    return sorted;
  }
}
