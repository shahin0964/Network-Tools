import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/widgets/network_wave_scaffold.dart';
import '../../history/data/history_repository.dart';
import '../../network_info/data/network_info_repository.dart';
import '../../wifi/data/wifi_repository.dart';
import '../../wifi/domain/wifi_models.dart';

final dashboardProvider = FutureProvider.autoDispose((ref) async {
  final netRepo = ref.watch(networkInfoRepositoryProvider);
  final wifiRepo = ref.watch(wifiRepositoryProvider);
  final historyRepo = ref.watch(historyRepositoryProvider);

  final net = await netRepo.fetchFullSnapshot(includePublicIp: false);
  WifiConnectionDetails? wifi;
  try {
    wifi = await wifiRepo.getConnectionDetails();
  } catch (_) {}
  List<HistoryEntry> recent = const [];
  try {
    recent = await historyRepo.fetchRecent(limit: 3);
  } catch (_) {}

  return (net: net, wifi: wifi, recent: recent);
});

final dashboardPublicIpProvider = FutureProvider.autoDispose<String?>((ref) async {
  final netRepo = ref.watch(networkInfoRepositoryProvider);
  final net = await netRepo.fetchFullSnapshot(includePublicIp: true);
  return net.publicIp?.ipv4;
});

final liveWifiSignalProvider = StreamProvider.autoDispose<WifiConnectionDetails?>((ref) async* {
  final wifiRepo = ref.watch(wifiRepositoryProvider);
  while (true) {
    try {
      yield await wifiRepo.getConnectionDetails();
    } catch (_) {
      yield null;
    }
    await Future<void>.delayed(const Duration(seconds: 2));
  }
});

abstract final class _HomeColors {
  static const blue = Color(0xFF0878F9);
  static const navy = Color(0xFF101D48);
  static const text = Color(0xFF17264D);
  static const muted = Color(0xFF697797);
  static const green = Color(0xFF13C978);
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with TickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final AnimationController _refreshController;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);

    _refreshController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _refreshController.dispose();
    super.dispose();
  }

  Future<void> _refreshNetwork() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    _refreshController.repeat();
    try {
      ref.invalidate(dashboardProvider);
      ref.invalidate(dashboardPublicIpProvider);
      await ref.read(dashboardProvider.future);
    } catch (_) {
    } finally {
      if (mounted) {
        _refreshController.stop();
        _refreshController.reset();
        setState(() => _refreshing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dashAsync = ref.watch(dashboardProvider);
    final publicIpAsync = ref.watch(dashboardPublicIpProvider);
    final liveWifi = ref.watch(liveWifiSignalProvider).valueOrNull;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      extendBody: true,
      body: AppWaveBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(isDark),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _refreshNetwork,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 98),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        dashAsync.when(
                          loading: () => _buildConnectionCard(
                            isDark: isDark,
                            isConnected: false,
                            networkType: 'Checking...',
                            localIp: '...',
                            gateway: '...',
                            publicIp: '...',
                            signalText: '...',
                            ssidText: null,
                          ),
                          error: (err, _) => _buildConnectionCard(
                            isDark: isDark,
                            isConnected: false,
                            networkType: 'Error',
                            localIp: 'Unavailable',
                            gateway: 'Unavailable',
                            publicIp: 'Unavailable',
                            signalText: 'Unavailable',
                            ssidText: err.toString(),
                          ),
                          data: (data) {
                            final activeWifi = liveWifi ?? data.wifi;
                            return _buildConnectionCard(
                              isDark: isDark,
                              isConnected: data.net.isConnected,
                              networkType: data.net.isConnected ? data.net.networkType : 'Offline',
                              localIp: data.net.localIpv4 ?? 'Unavailable',
                              gateway: data.net.gateway ?? 'Unavailable',
                              publicIp: !data.net.isConnected
                                  ? 'Offline'
                                  : publicIpAsync.when(
                                      data: (ip) => ip ?? 'Unavailable',
                                      loading: () => 'Checking...',
                                      error: (_, __) => 'Unavailable',
                                    ),
                              signalText: activeWifi?.rssiDbm != null ? '${activeWifi!.rssiDbm} dBm' : 'Unavailable',
                              ssidText: activeWifi?.ssid,
                            );
                          },
                        ),
                        const SizedBox(height: 14),
                        _buildSectionTitle(
                          isDark,
                          'Quick Tools',
                          trailing: 'All Tools',
                          onTrailingTap: () => context.go('/tools'),
                        ),
                        const SizedBox(height: 10),
                        _buildQuickTools(isDark),
                        const SizedBox(height: 14),
                        _buildDiagnostics(isDark, dashAsync.valueOrNull?.recent ?? const []),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(bool isDark) {
    final btnBg = isDark ? const Color(0xFF161B22) : Colors.white;
    return NetworkPageHeader(
      icon: Icons.wifi_rounded,
      titleFirst: 'Network',
      titleSecond: 'Tools',
      subtitle: 'Scan • Diagnose • Optimize',
      trailing: AnimatedBuilder(
        animation: _refreshController,
        builder: (_, child) => Transform.rotate(
          angle: _refreshController.value * math.pi * 2,
          child: child,
        ),
        child: Material(
          color: btnBg,
          shape: const CircleBorder(),
          elevation: 4,
          shadowColor: _HomeColors.blue.withValues(alpha: 0.15),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _refreshNetwork,
            child: const SizedBox(
              height: 42,
              width: 42,
              child: Icon(Icons.refresh_rounded, color: _HomeColors.blue, size: 24),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConnectionCard({
    required bool isDark,
    required bool isConnected,
    required String networkType,
    required String localIp,
    required String gateway,
    required String publicIp,
    required String signalText,
    String? ssidText,
  }) {
    final innerBg = isDark ? const Color(0xFF161B22).withValues(alpha: 0.96) : Colors.white.withValues(alpha: 0.96);
    final dividerColor = isDark ? const Color(0xFF28303D) : const Color(0xFFD5E3FA);

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          colors: [Color(0xFF082B70), Color(0xFF006BF0), Color(0xFF009CFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: _HomeColors.blue.withValues(alpha: 0.23),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
            child: Row(
              children: [
                AnimatedBuilder(
                  animation: _pulseController,
                  builder: (_, __) => Container(
                    height: 10,
                    width: 10,
                    decoration: BoxDecoration(
                      color: isConnected ? _HomeColors.green : const Color(0xFFFA4D56),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: (isConnected ? _HomeColors.green : const Color(0xFFFA4D56))
                              .withValues(alpha: 0.3 + _pulseController.value * 0.5),
                          blurRadius: 10,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Connection Posture',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: isConnected ? const Color(0xFF0DCC6C) : const Color(0xFFDA1E28),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        networkType == 'Cellular' ? Icons.cell_tower_rounded : Icons.wifi_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                      const SizedBox(width: 5),
                      Text(networkType, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(2, 0, 2, 2),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: innerBg,
              borderRadius: BorderRadius.circular(24),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Row(
                  children: [
                    SizedBox(
                      width: constraints.maxWidth * 0.28,
                      child: _buildWifiAnimation(isDark, isConnected),
                    ),
                    Container(
                      height: 128,
                      width: 1.5,
                      color: dividerColor,
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          _infoRow(isDark, Icons.language, 'Local IPv4', localIp),
                          _infoRow(isDark, Icons.router_rounded, 'Gateway', gateway),
                          _infoRow(isDark, Icons.verified_user_rounded, 'Public IP', publicIp),
                          _infoRow(
                            isDark,
                            Icons.signal_cellular_alt_rounded,
                            'Wi-Fi Signal',
                            signalText,
                            subtitle: ssidText,
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWifiAnimation(bool isDark, bool isConnected) {
    return AnimatedBuilder(
      animation: _pulseController,
      builder: (_, __) {
        final scale = 1.0 + _pulseController.value * 0.07;
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: 88,
              width: 88,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    height: 88,
                    width: 88,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _HomeColors.blue.withValues(alpha: 0.04),
                      border: Border.all(color: _HomeColors.blue.withValues(alpha: 0.08), width: 8),
                    ),
                  ),
                  Transform.scale(
                    scale: scale,
                    child: Container(
                      height: 66,
                      width: 66,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: isDark
                              ? const [Color(0xFF1E293B), Color(0xFF0F172A)]
                              : const [Color(0xFFE8F3FF), Color(0xFFD4E8FF)],
                        ),
                        boxShadow: [
                          BoxShadow(color: _HomeColors.blue.withValues(alpha: 0.16), blurRadius: 14),
                        ],
                      ),
                      child: Icon(
                        isConnected ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                        color: isConnected ? _HomeColors.blue : const Color(0xFFFA4D56),
                        size: 44,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: isConnected ? const Color(0xFFD6FFE5) : const Color(0xFFFFE5E7),
                borderRadius: BorderRadius.circular(30),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    isConnected ? Icons.check_circle : Icons.cancel,
                    color: isConnected ? Colors.green : Colors.red,
                    size: 16,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      isConnected ? 'Connected' : 'Offline',
                      style: TextStyle(
                        color: isConnected ? const Color(0xFF087C36) : const Color(0xFF9F1239),
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _infoRow(bool isDark, IconData icon, String title, String value, {String? subtitle}) {
    final valColor = isDark ? Colors.white : _HomeColors.navy;
    final subColor = isDark ? const Color(0xFF94A3B8) : _HomeColors.muted;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, color: _HomeColors.blue, size: 17),
          const SizedBox(width: 6),
          Text(
            title,
            style: TextStyle(color: subColor, fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  value,
                  textAlign: TextAlign.end,
                  softWrap: true,
                  style: TextStyle(
                    color: valColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                if (subtitle != null && subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    textAlign: TextAlign.end,
                    maxLines: 2,
                    softWrap: true,
                    style: TextStyle(
                      color: subColor,
                      fontWeight: FontWeight.w600,
                      fontSize: 10.5,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(bool isDark, String title, {String? trailing, VoidCallback? onTrailingTap}) {
    return Row(
      children: [
        Container(
          height: 22,
          width: 4.5,
          decoration: BoxDecoration(color: _HomeColors.blue, borderRadius: BorderRadius.circular(10)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: isDark ? Colors.white : _HomeColors.navy),
          ),
        ),
        if (trailing != null)
          InkWell(
            onTap: onTrailingTap,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                children: [
                  Text(trailing, style: const TextStyle(color: _HomeColors.blue, fontSize: 14, fontWeight: FontWeight.bold)),
                  const SizedBox(width: 4),
                  const Icon(Icons.arrow_forward_rounded, color: _HomeColors.blue, size: 18),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildQuickTools(bool isDark) {
    final tools = [
      (name: 'Net Info', icon: Icons.language_rounded, route: '/tools/network-info'),
      (name: 'Wi-Fi', icon: Icons.wifi_rounded, route: '/tools/wifi'),
      (name: 'Ping', icon: Icons.multiline_chart_rounded, route: '/tools/ping'),
      (name: 'DNS', icon: Icons.dns_rounded, route: '/tools/dns'),
      (name: 'LAN Scan', icon: Icons.hub_rounded, route: '/tools/lan'),
      (name: 'Speed Test', icon: Icons.speed_rounded, route: '/tools/speed-test'),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: tools.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 2.55,
      ),
      itemBuilder: (context, index) {
        final item = tools[index];
        return _AnimatedToolCard(
          name: item.name,
          icon: item.icon,
          isDark: isDark,
          onTap: () => context.go(item.route),
        );
      },
    );
  }

  Widget _buildDiagnostics(bool isDark, List<HistoryEntry> recent) {
    final bodyBg = isDark ? const Color(0xFF161B22) : Colors.white;
    final colors = [const Color(0xFF8C49F5), const Color(0xFF16BF68), const Color(0xFFFF9E19)];
    final icons = [Icons.lan_rounded, Icons.speed_rounded, Icons.access_time_filled_rounded];

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(29),
        boxShadow: [
          BoxShadow(color: _HomeColors.blue.withValues(alpha: 0.18), blurRadius: 22, offset: const Offset(0, 9)),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              gradient: LinearGradient(colors: [Color(0xFF082B70), Color(0xFF0878F9)]),
            ),
            child: Row(
              children: [
                const Icon(Icons.signal_cellular_alt_rounded, color: Colors.white, size: 22),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Latest Diagnostics',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                ),
                const Icon(Icons.monitor_heart_outlined, color: Color(0xFF42CFFF), size: 22),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => context.push('/history'),
                  child: const Text('See All →', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            decoration: BoxDecoration(
              color: bodyBg,
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
            ),
            child: recent.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No diagnostics run yet. Tap any Quick Tool above to start.'),
                  )
                : Column(
                    children: List.generate(recent.length, (i) {
                      final r = recent[i];
                      return _diagnosticRow(
                        isDark,
                        icons[i % icons.length],
                        r.toolType,
                        '(${r.target})',
                        r.summary,
                        colors[i % colors.length],
                        last: i == recent.length - 1,
                      );
                    }),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _diagnosticRow(
    bool isDark,
    IconData icon,
    String title,
    String subtitle,
    String result,
    Color color, {
    bool last = false,
  }) {
    final textColor = isDark ? Colors.white : _HomeColors.text;
    final subColor = isDark ? const Color(0xFF94A3B8) : _HomeColors.muted;
    final valColor = isDark ? const Color(0xFFE2E8F0) : _HomeColors.navy;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                height: 34,
                width: 34,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
                child: Icon(icon, color: color, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textColor)),
                    if (subtitle.isNotEmpty) Text(subtitle, style: TextStyle(color: subColor, fontSize: 11)),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  result,
                  textAlign: TextAlign.end,
                  style: TextStyle(color: valColor, fontSize: 11.5, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          if (!last)
            Padding(
              padding: const EdgeInsets.only(left: 44, top: 6),
              child: Divider(color: isDark ? const Color(0xFF28303D) : const Color(0xFFE7EDFA), height: 1),
            ),
        ],
      ),
    );
  }
}

class _AnimatedToolCard extends StatefulWidget {
  const _AnimatedToolCard({
    required this.name,
    required this.icon,
    required this.isDark,
    required this.onTap,
  });

  final String name;
  final IconData icon;
  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_AnimatedToolCard> createState() => _AnimatedToolCardState();
}

class _AnimatedToolCardState extends State<_AnimatedToolCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = widget.isDark
        ? [const Color(0xFF1B2332), const Color(0xFF141A24)]
        : [Colors.white, const Color(0xFFE6F0FF).withValues(alpha: 0.95)];

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1,
        duration: const Duration(milliseconds: 150),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
            border: Border.all(
              color: widget.isDark ? const Color(0xFF28303D) : Colors.white,
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: _HomeColors.blue.withValues(alpha: widget.isDark ? 0.08 : 0.12),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(widget.icon, color: _HomeColors.blue, size: 22),
              const SizedBox(width: 7),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.name,
                    style: TextStyle(
                      color: widget.isDark ? Colors.white : _HomeColors.navy,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// BackgroundWavePainter is now shared via lib/shared/widgets/network_wave_scaffold.dart
