import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/widgets/network_wave_scaffold.dart';

class ToolItem {
  const ToolItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.route,
    required this.category,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final String route;
  final String category;
}

class ToolsScreen extends StatefulWidget {
  const ToolsScreen({super.key});

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> {
  String _query = '';

  static const List<ToolItem> _tools = [
    ToolItem(
      title: 'Network Information',
      subtitle: 'Public/Local IP, Gateway, DNS, ISP & ASN',
      icon: Icons.public_rounded,
      route: '/tools/network-info',
      category: 'Network & Wireless',
    ),
    ToolItem(
      title: 'Wi-Fi Analyzer',
      subtitle: 'AP scan, channel overlap & live RSSI graph',
      icon: Icons.wifi_rounded,
      route: '/tools/wifi',
      category: 'Network & Wireless',
    ),
    ToolItem(
      title: 'Mobile Network',
      subtitle: '2G/3G/4G/5G radio, SIMs & signal strength',
      icon: Icons.cell_tower_rounded,
      route: '/tools/cellular',
      category: 'Network & Wireless',
    ),
    ToolItem(
      title: 'Ping, TCP & Traceroute',
      subtitle: 'ICMP table, TCP connect & hop probe',
      icon: Icons.network_ping_rounded,
      route: '/tools/ping',
      category: 'Diagnostics',
    ),
    ToolItem(
      title: 'Service Latency Monitor',
      subtitle: 'Live 2s ping/HTTPS board for key services',
      icon: Icons.monitor_heart_outlined,
      route: '/tools/service-latency',
      category: 'Diagnostics',
    ),
    ToolItem(
      title: 'GeoPing',
      subtitle: 'Country flag, ISP, ASN & RTT check',
      icon: Icons.pin_drop_rounded,
      route: '/tools/geoping',
      category: 'Diagnostics',
    ),
    ToolItem(
      title: 'DNS & Propagation',
      subtitle: 'A/AAAA/MX/TXT/NS, rDNS & multi-resolver check',
      icon: Icons.dns_rounded,
      route: '/tools/dns',
      category: 'Diagnostics',
    ),
    ToolItem(
      title: 'WHOIS / RDAP Lookup',
      subtitle: 'Domain & IP registration records',
      icon: Icons.travel_explore_rounded,
      route: '/tools/whois',
      category: 'Diagnostics',
    ),
    ToolItem(
      title: 'HTTP & TLS Inspector',
      subtitle: 'Request tester, headers & X.509 certificate',
      icon: Icons.security_rounded,
      route: '/tools/http-tls',
      category: 'Diagnostics',
    ),
    ToolItem(
      title: 'LAN Scanner & WoL',
      subtitle: 'Subnet discovery, rDNS & Wake-on-LAN',
      icon: Icons.lan_rounded,
      route: '/tools/lan',
      category: 'LAN & Ports',
    ),
    ToolItem(
      title: 'TCP Port Scanner',
      subtitle: 'Custom/preset ports with service detection',
      icon: Icons.radar_rounded,
      route: '/tools/ports',
      category: 'LAN & Ports',
    ),
    ToolItem(
      title: 'Internet Speed Test',
      subtitle: 'Download, upload, latency & jitter',
      icon: Icons.speed_rounded,
      route: '/tools/speed-test',
      category: 'Performance',
    ),
    ToolItem(
      title: 'Network Utilities',
      subtitle: 'Subnet/CIDR, IP/MAC/IPv6, URL, Base64 & Wi-Fi QR',
      icon: Icons.calculate_rounded,
      route: '/tools/utilities',
      category: 'Utilities',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filtered = _query.trim().isEmpty
        ? _tools
        : _tools
            .where((t) =>
                t.title.toLowerCase().contains(_query.toLowerCase()) ||
                t.subtitle.toLowerCase().contains(_query.toLowerCase()))
            .toList();

    return Scaffold(
      extendBody: true,
      body: AppWaveBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              const NetworkPageHeader(
                icon: Icons.handyman_rounded,
                titleFirst: 'Network',
                titleSecond: 'Toolbox',
                subtitle: 'All diagnostics, scanners & utilities',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search network tools...',
                    prefixIcon: Icon(Icons.search_rounded, color: AppBrandColors.blue),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 105),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final tool = filtered[index];
                    return Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isDark
                              ? const [Color(0xFF1B2332), Color(0xFF141A24)]
                              : [Colors.white, const Color(0xFFE6F0FF).withValues(alpha: 0.7)],
                        ),
                        border: Border.all(
                          color: isDark ? const Color(0xFF28303D) : Colors.white,
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppBrandColors.blue.withValues(alpha: isDark ? 0.08 : 0.10),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                        leading: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppBrandColors.blue.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(tool.icon, color: AppBrandColors.blue),
                        ),
                        title: Text(
                          tool.title,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: isDark ? Colors.white : AppBrandColors.navy,
                          ),
                        ),
                        subtitle: Text(tool.subtitle),
                        trailing: const Icon(Icons.chevron_right_rounded, color: AppBrandColors.blue),
                        onTap: () => context.go(tool.route),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
