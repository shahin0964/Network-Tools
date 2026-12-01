# Network Tools (`com.network.tools`)

A production-quality, no-root Android network diagnostics and analysis toolkit built with **Flutter (Dart)** and **native Kotlin** platform channels.

## Architecture
- **State Management:** `flutter_riverpod` (`^2.6.1`)
- **Navigation:** `go_router` (`^14.6.2`) with 5-tab `StatefulShellRoute` (Home, Tools, Monitor, History, Settings)
- **Networking:** `dio` (`^5.7.0`) + `dart:io` (`Socket`, `SecureSocket`, `RawDatagramSocket`, `NetworkInterface`)
- **Storage:** `sqflite` (`^2.4.1`) + `shared_preferences` (`^2.3.3`)
- **Native Android Bridge (`com.network.tools/native` & `com.network.tools/monitor`):**
  - `LinkInfoProvider.kt` — `ConnectivityManager` & `LinkProperties`
  - `WifiInspector.kt` — `WifiManager` & `ScanResult` (Android 8–15 compliant)
  - `CellularInspector.kt` — `TelephonyManager` & `SubscriptionManager` (2G/3G/4G/5G + dual SIM)
  - `IcmpPingEngine.kt` — Unprivileged `Os.socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)` + TCP fallback
  - `NetworkMonitorStream.kt` — `NetworkCallback` + `TrafficStats` live stream

## Android SDK & Permissions
- `minSdk`: **26** (Android 8.0)
- `targetSdk` / `compileSdk`: **35** (Android 15)
- **Install-time:** `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`
- **Just-in-time Runtime (optional):** `ACCESS_FINE_LOCATION`, `NEARBY_WIFI_DEVICES` (API 33+), `READ_PHONE_STATE`

## Known OS Limitations (No Root)
1. **Hardware MAC Address:** Restricted by Android OS (`02:00:00:00:00:00`); displayed as *"Restricted by Android OS"*.
2. **ARP Table (`/proc/net/arp`):** Blocked by SELinux on Android 10+ (API 29+); LAN discovery uses bounded TCP/rDNS probing instead.
3. **Wi-Fi Scan Throttling:** Android 9+ limits foreground apps to 4 scans per 2 minutes.
4. **Traceroute:** Uses unprivileged `SOCK_DGRAM`/`IPPROTO_ICMP`; some OEM kernels drop intermediate TTL-exceeded replies and display `*`.
5. **Per-App Traffic:** Total/mobile `TrafficStats` counters are available without special permissions; per-app breakdown requires Android's special `PACKAGE_USAGE_STATS` setting and is omitted.

## Build & Test Instructions
> Requires Flutter SDK (`>=3.5.0`) and Android SDK (API 35) on the build host.

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
# or for Play Store bundle:
flutter build appbundle --release
```

## License & Compliance
All project dependencies use permissive **MIT** or **BSD-3-Clause** licenses. Zero GPL/AGPL or unlicensed third-party code is included.
