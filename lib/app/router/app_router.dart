import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/cellular/presentation/cellular_screen.dart';
import '../../features/dashboard/presentation/home_screen.dart';
import '../../features/diagnostics/presentation/dns_tools_screen.dart';
import '../../features/diagnostics/presentation/geoping_screen.dart';
import '../../features/diagnostics/presentation/http_tls_screen.dart';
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
import '../../features/tools/presentation/tools_screen.dart';
import '../../features/utilities/presentation/utilities_screen.dart';
import '../../features/wifi/presentation/wifi_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/home',
    routes: [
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
              GoRoute(path: '/history', builder: (_, __) => const HistoryScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/settings', builder: (_, __) => const SettingsScreen()),
            ],
          ),
        ],
      ),
    ],
  );
});

class _AppShell extends StatelessWidget {
  const _AppShell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) {
          navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          );
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.handyman_outlined),
            selectedIcon: Icon(Icons.handyman_rounded),
            label: 'Tools',
          ),
          NavigationDestination(
            icon: Icon(Icons.monitor_heart_outlined),
            selectedIcon: Icon(Icons.monitor_heart_rounded),
            label: 'Monitor',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history_rounded),
            label: 'History',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
