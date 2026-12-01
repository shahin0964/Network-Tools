import 'package:flutter_test/flutter_test.dart';
import 'package:network_tools/features/wifi/data/wifi_repository.dart';
import 'package:network_tools/features/wifi/domain/wifi_models.dart';

void main() {
  test('compute24GhzOverlap counts adjacent overlapping channels', () {
    final aps = [
      const NearbyWifiAp(
        ssid: 'AP1',
        bssid: '00:11:22:33:44:55',
        rssiDbm: -55,
        frequencyMhz: 2437,
        channel: 6,
      ),
      const NearbyWifiAp(
        ssid: 'AP5G',
        bssid: '00:11:22:33:44:66',
        rssiDbm: -60,
        frequencyMhz: 5180,
        channel: 36,
      ),
    ];

    final overlap = WifiRepository.compute24GhzOverlap(aps);
    expect(overlap[6], 1);
    expect(overlap[4], 1);
    expect(overlap[8], 1);
    expect(overlap[1], 0);
  });
}
