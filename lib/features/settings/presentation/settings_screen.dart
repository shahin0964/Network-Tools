import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/storage/database_helper.dart';
import '../../../core/widgets/info_card.dart';
import '../../../shared/widgets/network_wave_scaffold.dart';
import '../data/settings_repository.dart';
import 'log_server_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsNotifierProvider);
    final notifier = ref.read(settingsNotifierProvider.notifier);

    return Scaffold(
      extendBody: true,
      body: AppWaveBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              const NetworkPageHeader(
                icon: Icons.settings_rounded,
                titleFirst: 'App',
                titleSecond: 'Settings',
                subtitle: 'Theme, diagnostic defaults & privacy',
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 105),
                  children: [
                    InfoCard(
                      title: 'Appearance',
                      children: [
                        SegmentedButton<ThemeMode>(
                          segments: const [
                            ButtonSegment(value: ThemeMode.system, label: Text('System')),
                            ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                            ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                          ],
                          selected: {settings.themeMode},
                          onSelectionChanged: (s) => notifier.setThemeMode(s.first),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    InfoCard(
                      title: 'Diagnostic Defaults',
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Socket Timeout'),
                          subtitle: Text('${settings.defaultTimeoutMs} ms'),
                          trailing: DropdownButton<int>(
                            value: settings.defaultTimeoutMs,
                            items: const [
                              DropdownMenuItem(value: 1000, child: Text('1000 ms')),
                              DropdownMenuItem(value: 2000, child: Text('2000 ms')),
                              DropdownMenuItem(value: 3000, child: Text('3000 ms')),
                              DropdownMenuItem(value: 5000, child: Text('5000 ms')),
                            ],
                            onChanged: (v) {
                              if (v != null) notifier.setDefaultTimeoutMs(v);
                            },
                          ),
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Default Ping Count'),
                          subtitle: Text('${settings.defaultPingCount} packets'),
                          trailing: DropdownButton<int>(
                            value: settings.defaultPingCount,
                            items: const [
                              DropdownMenuItem(value: 4, child: Text('4')),
                              DropdownMenuItem(value: 5, child: Text('5')),
                              DropdownMenuItem(value: 10, child: Text('10')),
                            ],
                            onChanged: (v) {
                              if (v != null) notifier.setDefaultPingCount(v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    InfoCard(
                      title: 'Logs & Diagnostics',
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.terminal_rounded, color: AppBrandColors.blue),
                          title: const Text('Log Server', style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text('View, copy & export all connection, tool & VPN logs'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () {
                            Navigator.of(context, rootNavigator: true).push(
                              MaterialPageRoute<void>(builder: (_) => const LogServerScreen()),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    InfoCard(
                      title: 'Privacy & External Services',
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.privacy_tip_outlined),
                          title: const Text('Privacy Policy & Transparency'),
                          subtitle: const Text('No telemetry, no background tracking, HTTPS external lookups'),
                          onTap: () => _showPrivacyDialog(context),
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
                          title: const Text('Clear Local History'),
                          subtitle: const Text('Delete all saved diagnostic runs and monitor events'),
                          onTap: () async {
                            await ref.read(databaseHelperProvider).clearAllHistory();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Local history cleared.')),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showPrivacyDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Privacy & Data Transparency'),
        content: const SingleChildScrollView(
          child: Text(
            'Network Tools runs all local diagnostics on-device with zero analytics or ads.\n\n'
            'External HTTPS services are contacted ONLY when you explicitly trigger:\n'
            '• Public IP & ISP/ASN Lookup (api.ipify.org / ipwho.is)\n'
            '• DNS-over-HTTPS / Propagation (Cloudflare / Google DoH)\n'
            '• WHOIS / RDAP (rdap.org / port 43 WHOIS servers)\n'
            '• Internet Speed Test (user-selected test endpoint, with data-usage warning)\n\n'
            'All diagnostic history is stored locally in SQLite on your device and can be cleared at any time.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
