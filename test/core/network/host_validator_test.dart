import 'package:flutter_test/flutter_test.dart';
import 'package:network_tools/core/network/host_validator.dart';

void main() {
  group('HostValidator', () {
    test('validates IPv4, IPv6, and hostnames', () {
      expect(HostValidator.isValidHostOrIp('192.168.1.1'), isTrue);
      expect(HostValidator.isValidHostOrIp('2001:4860:4860::8888'), isTrue);
      expect(HostValidator.isValidHostOrIp('example.com'), isTrue);
      expect(HostValidator.isValidHostOrIp('bad host name'), isFalse);
      expect(HostValidator.isValidHostOrIp(''), isFalse);
    });

    test('parses valid port lists and rejects oversized ranges', () {
      expect(HostValidator.parsePortList('22,80,443'), [22, 80, 443]);
      expect(HostValidator.parsePortList('80-82'), [80, 81, 82]);
      expect(
        () => HostValidator.parsePortList('1-2000', maxPorts: 1024),
        throwsFormatException,
      );
    });
  });
}
