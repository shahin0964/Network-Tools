import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/cellular/presentation/cellular_screen.dart';
import '../../features/dashboard/presentation/home_screen.dart';
import '../../features/diagnostics/presentation/dns_tools_screen.dart';
import '../../features/diagnostics/presentation/geoping_screen.dart';
import '../../features/diagnostics/presentation/http_tls_screen.dart';
import '../../features/diagnostics/presentation/live_ping_screen.dart';
import '../../features/diagnostics/presentation/ping_traceroute_screen.dart';
import '../../features/diagnostics/presentation/service_latency_screen.dart';
import '../../features/diagnostics/presentation/whois_screen.dart';
import '../../features/history/presentation/history_screen.dart';
import '../../features/lan_scanner/presentation/lan_scanner_screen.dart';
import '../../features/network_info/presentation/network_info_screen.dart';
import '../../features/network_monitor/presentation/monitor_screen.dart';
import '../../features/port_scanner/presentation/port_scanner_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/speed_test/presentation/speed_test_screen.dart';
import '../../features/splash/presentation/splash_screen.dart';
import '../../features/tools/presentation/tools_screen.dart';
import '../../features/utilities/presentation/utilities_screen.dart';
import '../../features/wifi/presentation/wifi_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/splash',
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/home', builder: (_, __) => const HomeScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/tools',
                builder: (_, __) => const ToolsScreen(),
                routes: [
                  GoRoute(path: 'network-info', builder: (_, __) => const NetworkInfoScreen()),
                  GoRoute(path: 'wifi', builder: (_, __) => const WifiScreen()),
                  GoRoute(path: 'cellular', builder: (_, __) => const CellularScreen()),
                  GoRoute(
                    path: 'ping',
                    builder: (_, state) => PingTracerouteScreen(
                      initialHost: state.uri.queryParameters['host'],
                    ),
                  ),
                  GoRoute(path: 'service-latency', builder: (_, __) => const ServiceLatencyScreen()),
                  GoRoute(path: 'geoping', builder: (_, __) => const GeoPingScreen()),
                  GoRoute(path: 'dns', builder: (_, __) => const DnsToolsScreen()),
                  GoRoute(path: 'whois', builder: (_, __) => const WhoisScreen()),
                  GoRoute(
                    path: 'http-tls',
                    builder: (_, state) => HttpTlsScreen(
                      initialUrl: state.uri.queryParameters['url'],
                    ),
                  ),
                  GoRoute(path: 'lan', builder: (_, __) => const LanScannerScreen()),
                  GoRoute(
                    path: 'ports',
                    builder: (_, state) => PortScannerScreen(
                      initialHost: state.uri.queryParameters['host'],
                    ),
                  ),
                  GoRoute(path: 'speed-test', builder: (_, __) => const SpeedTestScreen()),
                  GoRoute(path: 'utilities', builder: (_, __) => const UtilitiesScreen()),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/monitor', builder: (_, __) => const MonitorScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/live-ping', builder: (_, __) => const LivePingScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/settings', builder: (_, __) => const SettingsScreen()),
            ],
          ),
        ],
      ),
      GoRoute(path: '/history', builder: (_, __) => const HistoryScreen()),
    ],
  );
});

class _AppShell extends StatelessWidget {
  const _AppShell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const activeBlue = Color(0xFF0878F9);
    const items = [
      (name: 'Home', icon: Icons.home_rounded),
      (name: 'Tools', icon: Icons.handyman_rounded),
      (name: 'Monitor', icon: Icons.monitor_heart_rounded),
      (name: 'Live Ping', icon: Icons.network_ping_rounded),
      (name: 'Settings', icon: Icons.settings_rounded),
    ];

    return Scaffold(
      extendBody: true,
      body: navigationShell,
      bottomNavigationBar: Container(
        margin: const EdgeInsets.fromLTRB(13, 0, 13, 13),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: (isDark ? const Color(0xFF161B22) : Colors.white).withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(35),
          border: Border.all(
            color: isDark ? const Color(0xFF28303D) : Colors.white,
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: activeBlue.withValues(alpha: isDark ? 0.12 : 0.20),
              blurRadius: 25,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: List.generate(items.length, (index) {
            final active = navigationShell.currentIndex == index;
            return Expanded(
              child: GestureDetector(
                onTap: () {
                  navigationShell.goBranch(
                    index,
                    initialLocation: index == navigationShell.currentIndex,
                  );
                },
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 280),
                        height: 38,
                        width: 60,
                        decoration: BoxDecoration(
                          color: active
                              ? (isDark ? activeBlue.withValues(alpha: 0.22) : const Color(0xFFDCEBFF))
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(25),
                        ),
                        child: Icon(
                          items[index].icon,
                          size: active ? 27 : 25,
                          color: active ? activeBlue : (isDark ? const Color(0xFF8B949E) : const Color(0xFF50566A)),
                        ),
                      ),
                      const SizedBox(height: 3),
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 220),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: active ? FontWeight.w900 : FontWeight.w500,
                          color: active ? activeBlue : (isDark ? const Color(0xFF8B949E) : const Color(0xFF555C6E)),
                        ),
                        child: Text(items[index].name),
                      ),
                      const SizedBox(height: 2),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        height: 3.5,
                        width: active ? 28 : 0,
                        decoration: BoxDecoration(
                          color: activeBlue,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}
