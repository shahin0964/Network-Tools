import 'package:flutter_test/flutter_test.dart';
import 'package:network_tools/core/utils/ip_utils.dart';

void main() {
  group('IpUtils', () {
    test('calculates /24 IPv4 subnet accurately', () {
      final info = IpUtils.calculateIpv4Subnet('192.168.1.42/24');
      expect(info.networkAddress, '192.168.1.0');
      expect(info.broadcastAddress, '192.168.1.255');
      expect(info.subnetMask, '255.255.255.0');
      expect(info.wildcardMask, '0.0.0.255');
      expect(info.firstUsableHost, '192.168.1.1');
      expect(info.lastUsableHost, '192.168.1.254');
      expect(info.usableHosts, 254);
      expect(info.ipClass, 'C');
      expect(info.isPrivate, isTrue);
    });

    test('handles /31 RFC 3021 point-to-point subnet', () {
      final info = IpUtils.calculateIpv4Subnet('10.0.0.0/31');
      expect(info.usableHosts, 2);
      expect(info.firstUsableHost, '10.0.0.0');
      expect(info.lastUsableHost, '10.0.0.1');
    });

    test('normalizes MAC address formats', () {
      expect(IpUtils.normalizeMac('aa-bb-cc-dd-ee-ff'), 'AA:BB:CC:DD:EE:FF');
      expect(IpUtils.formatMacHyphen('aabb.ccdd.eeff'), 'AA-BB-CC-DD-EE-FF');
      expect(IpUtils.formatMacCisco('AA:BB:CC:DD:EE:FF'), 'aabb.ccdd.eeff');
    });

    test('expands compressed IPv6 address', () {
      expect(
        IpUtils.expandIpv6('2001:db8::1'),
        '2001:0db8:0000:0000:0000:0000:0000:0001',
      );
    });
  });
}
