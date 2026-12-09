import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../core/platform/native_channel.dart';
import '../../../core/storage/database_helper.dart';
import '../../../core/widgets/info_card.dart';
import '../../../shared/widgets/network_wave_scaffold.dart';
import '../data/settings_repository.dart';
import 'about_screen.dart';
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
                      title: 'Live Speed Notification',
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Status Bar Speed Meter', style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text('Show live ↓/↑ speed in notification when Wi-Fi or Mobile Data is active'),
                          value: settings.speedNotifEnabled,
                          onChanged: (enabled) async {
                            final native = ref.read(nativeChannelProvider);
                            if (enabled) {
                              final perm = await Permission.notification.request();
                              if (!perm.isGranted && !perm.isLimited) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Notification permission is required to show live speed.')),
                                  );
                                }
                                return;
                              }
                              await notifier.setSpeedNotifEnabled(true);
                              try {
                                await native.invokeMap('startSpeedNotification', {'unit': settings.speedNotifUnit});
                              } catch (_) {}
                            } else {
                              await notifier.setSpeedNotifEnabled(false);
                              try {
                                await native.invokeMap('stopSpeedNotification');
                              } catch (_) {}
                            }
                          },
                        ),
                        const Divider(height: 12),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Speed Display Unit'),
                          subtitle: const Text('Choose how Download & Upload speed is formatted'),
                          trailing: DropdownButton<String>(
                            value: settings.speedNotifUnit,
                            items: const [
                              DropdownMenuItem(value: 'auto_bytes', child: Text('Auto (KB/s · MB/s)')),
                              DropdownMenuItem(value: 'auto_bits', child: Text('Auto (Kbps · Mbps)')),
                              DropdownMenuItem(value: 'mb_s', child: Text('MB/s')),
                              DropdownMenuItem(value: 'mbps', child: Text('Mbps')),
                              DropdownMenuItem(value: 'kb_s', child: Text('KB/s')),
                              DropdownMenuItem(value: 'kbps', child: Text('Kbps')),
                            ],
                            onChanged: (v) async {
                              if (v == null) return;
                              await notifier.setSpeedNotifUnit(v);
                              try {
                                await ref.read(nativeChannelProvider).invokeMap('updateSpeedNotificationUnit', {'unit': v});
                              } catch (_) {}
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
                    const SizedBox(height: 12),
                    InfoCard(
                      title: 'About',
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.info_outline_rounded, color: AppBrandColors.blue),
                          title: const Text('About Network Tools', style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text('Developer info, contact links & copyright notice'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () {
                            Navigator.of(context, rootNavigator: true).push(
                              MaterialPageRoute<void>(builder: (_) => const AboutScreen()),
                            );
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
