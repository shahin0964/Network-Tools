import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/platform/native_channel.dart';
import '../domain/wifi_models.dart';

final wifiRepositoryProvider = Provider<WifiRepository>((ref) {
  return WifiRepository(ref.watch(nativeChannelProvider));
});

class WifiRepository {
  WifiRepository(this._native);

  final NativeChannelService _native;

  Future<WifiConnectionDetails> getConnectionDetails() async {
    final m = await _native.invokeMap('getWifiInfo');
    return WifiConnectionDetails(
      isWifiEnabled: m['isWifiEnabled'] as bool? ?? false,
      isConnected: m['isConnected'] as bool? ?? false,
      hasLocationPermission: m['hasLocationPermission'] as bool? ?? false,
      isLocationEnabled: m['isLocationEnabled'] as bool? ?? true,
      ssid: m['ssid'] as String?,
      bssid: m['bssid'] as String?,
      rssiDbm: m['rssiDbm'] as int?,
      frequencyMhz: m['frequencyMhz'] as int?,
      channel: m['channel'] as int?,
      linkSpeedMbps: m['linkSpeedMbps'] as int?,
      wifiStandard: m['wifiStandard'] as String?,
      macAddressNote: m['macAddressNote'] as String?,
    );
  }

  Future<WifiScanBatch> scanNearby({bool triggerNewScan = true}) async {
    final m = await _native.invokeMap('scanWifiNetworks', {'triggerNewScan': triggerNewScan});
    final rawList = m['networks'] as List<dynamic>? ?? const [];
    final aps = rawList.map((e) {
      final item = Map<String, dynamic>.from(e as Map);
      return NearbyWifiAp(
        ssid: (item['ssid'] as String?) ?? '<Hidden>',
        bssid: (item['bssid'] as String?) ?? '',
        rssiDbm: (item['rssiDbm'] as int?) ?? -100,
        frequencyMhz: (item['frequencyMhz'] as int?) ?? 0,
        channel: item['channel'] as int?,
        channelWidthMhz: (item['channelWidthMhz'] as int?) ?? 20,
        capabilities: (item['capabilities'] as String?) ?? '',
      );
    }).toList();

    return WifiScanBatch(
      scanTriggered: m['scanTriggered'] as bool? ?? false,
      throttled: m['throttled'] as bool? ?? false,
      timestamp: DateTime.fromMillisecondsSinceEpoch((m['timestampMs'] as int?) ?? 0),
      networks: aps,
    );
  }

  /// Computes 2.4 GHz channel overlap counts for channels 1..13.
  static Map<int, int> compute24GhzOverlap(List<NearbyWifiAp> aps) {
    final counts = {for (var ch = 1; ch <= 13; ch++) ch: 0};
    for (final ap in aps) {
      final ch = ap.channel;
      if (ch == null || ap.frequencyMhz >= 5000) continue;
      // Each 20 MHz 802.11b/g/n channel spans roughly +/- 2 channels
      for (var c = ch - 2; c <= ch + 2; c++) {
        if (counts.containsKey(c)) {
          counts[c] = counts[c]! + 1;
        }
      }
    }
    return counts;
  }

  /// Computes 5 GHz channel congestion counts across standard 20 MHz 5 GHz channels.
  static Map<int, int> compute5GhzOverlap(List<NearbyWifiAp> aps) {
    const standard5Ghz = [
      36, 40, 44, 48, 52, 56, 60, 64,
      100, 104, 108, 112, 116, 120, 124, 128, 132, 136, 140, 144,
      149, 153, 157, 161, 165,
    ];
    final counts = {for (final ch in standard5Ghz) ch: 0};
    for (final ap in aps) {
      final ch = ap.channel;
      if (ch == null || ap.frequencyMhz < 4900 || ap.frequencyMhz >= 5925) continue;
      final span = (ap.channelWidthMhz ~/ 20).clamp(1, 8);
      if (counts.containsKey(ch)) {
        counts[ch] = counts[ch]! + 1;
      } else {
        counts[ch] = 1;
      }
      if (span > 1) {
        final idx = standard5Ghz.indexOf(ch);
        if (idx != -1) {
          for (var offset = 1; offset < span; offset++) {
            final neighborIdx = idx + offset;
            if (neighborIdx < standard5Ghz.length) {
              final nc = standard5Ghz[neighborIdx];
              counts[nc] = (counts[nc] ?? 0) + 1;
            }
          }
        }
      }
    }
    return counts;
  }

  /// Computes 6 GHz channel congestion counts across primary 6 GHz PSC channels + any detected 6 GHz channels.
  static Map<int, int> compute6GhzOverlap(List<NearbyWifiAp> aps) {
    const psc6Ghz = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181, 197, 213, 229];
    final counts = {for (final ch in psc6Ghz) ch: 0};
    for (final ap in aps) {
      final ch = ap.channel;
      if (ch == null || ap.frequencyMhz < 5925) continue;
      counts[ch] = (counts[ch] ?? 0) + 1;
    }
    return counts;
  }
}
