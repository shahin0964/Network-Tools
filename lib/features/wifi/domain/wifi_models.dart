class WifiConnectionDetails {
  const WifiConnectionDetails({
    required this.isWifiEnabled,
    required this.isConnected,
    required this.hasLocationPermission,
    required this.isLocationEnabled,
    this.ssid,
    this.bssid,
    this.rssiDbm,
    this.frequencyMhz,
    this.channel,
    this.linkSpeedMbps,
    this.wifiStandard,
    this.macAddressNote,
  });

  final bool isWifiEnabled;
  final bool isConnected;
  final bool hasLocationPermission;
  final bool isLocationEnabled;
  final String? ssid;
  final String? bssid;
  final int? rssiDbm;
  final int? frequencyMhz;
  final int? channel;
  final int? linkSpeedMbps;
  final String? wifiStandard;
  final String? macAddressNote;
}

class NearbyWifiAp {
  const NearbyWifiAp({
    required this.ssid,
    required this.bssid,
    required this.rssiDbm,
    required this.frequencyMhz,
    this.channel,
    this.channelWidthMhz = 20,
    this.capabilities = '',
  });

  final String ssid;
  final String bssid;
  final int rssiDbm;
  final int frequencyMhz;
  final int? channel;
  final int channelWidthMhz;
  final String capabilities;

  String get band {
    if (frequencyMhz >= 5925) return '6 GHz';
    if (frequencyMhz >= 5000) return '5 GHz';
    return '2.4 GHz';
  }

  String get securityLabel {
    if (capabilities.contains('SAE')) return 'WPA3';
    if (capabilities.contains('WPA2') || capabilities.contains('RSN')) return 'WPA2';
    if (capabilities.contains('WPA')) return 'WPA';
    if (capabilities.contains('WEP')) return 'WEP';
    return 'Open';
  }
}

class WifiScanBatch {
  const WifiScanBatch({
    required this.scanTriggered,
    required this.throttled,
    required this.timestamp,
    required this.networks,
  });

  final bool scanTriggered;
  final bool throttled;
  final DateTime timestamp;
  final List<NearbyWifiAp> networks;
}
