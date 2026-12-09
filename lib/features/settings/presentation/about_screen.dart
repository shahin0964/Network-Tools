import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/platform/native_channel.dart';
import '../../../shared/widgets/network_wave_scaffold.dart';

class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  static const _email = 'md.shahin0962@gmail.com';
  static const _facebookUrl = 'https://facebook.com/md.shahin0964';
  static const _telegramUrl = 'https://t.me/Md_shahin0962';
  static const _telegramHandle = '@Md_shahin0962';

  Future<void> _openUrl(BuildContext context, WidgetRef ref, String url, String fallbackCopy) async {
    try {
      final res = await ref.read(nativeChannelProvider).invokeMap('openExternalUrl', {'url': url});
      if (res['opened'] == true) return;
    } catch (_) {}
    await Clipboard.setData(ClipboardData(text: fallbackCopy));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Copied $fallbackCopy to clipboard')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF161B22) : Colors.white;
    final borderColor = isDark ? const Color(0xFF28303D) : Colors.white;
    final muted = isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted;
    final titleColor = isDark ? Colors.white : AppBrandColors.navy;

    return Scaffold(
      body: AppWaveBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
                child: Row(
                  children: [
                    Material(
                      color: cardBg,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).pop(),
                        child: const SizedBox(
                          height: 38,
                          width: 38,
                          child: Icon(Icons.arrow_back_rounded, color: AppBrandColors.blue, size: 20),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'About',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: titleColor),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                  children: [
                    // App Identity Card
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        gradient: const LinearGradient(
                          colors: [Color(0xFF082B70), Color(0xFF006BF0), Color(0xFF009CFF)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppBrandColors.blue.withValues(alpha: 0.25),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Container(
                            height: 68,
                            width: 68,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withValues(alpha: 0.16),
                              border: Border.all(color: Colors.white, width: 2.5),
                            ),
                            child: const Icon(Icons.wifi_rounded, color: Colors.white, size: 38),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Network Tools',
                            style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Scan • Diagnose • Optimize',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 13),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'No Root Required • 100% Real Diagnostics',
                              style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Developer Profile Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: borderColor, width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: AppBrandColors.blue.withValues(alpha: isDark ? 0.08 : 0.10),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Developer Information',
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: titleColor),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Container(
                                height: 48,
                                width: 48,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    colors: [Color(0xFF00BFFF), Color(0xFF0759ED)],
                                  ),
                                ),
                                child: const Icon(Icons.person_rounded, color: Colors.white, size: 28),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Md. Shahin',
                                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: titleColor),
                                    ),
                                    Text(
                                      'Nox Studios Ltd. • Dhaka, Bangladesh',
                                      style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const Divider(height: 1),
                          const SizedBox(height: 10),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            leading: Container(
                              height: 36,
                              width: 36,
                              decoration: BoxDecoration(
                                color: AppBrandColors.blue.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.email_rounded, color: AppBrandColors.blue, size: 20),
                            ),
                            title: const Text('Email', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            subtitle: Text(_email, style: TextStyle(color: titleColor, fontWeight: FontWeight.w700)),
                            trailing: const Icon(Icons.open_in_new_rounded, size: 18, color: AppBrandColors.blue),
                            onTap: () => _openUrl(context, ref, 'mailto:$_email', _email),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF1877F2),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 11),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  ),
                                  onPressed: () => _openUrl(context, ref, _facebookUrl, _facebookUrl),
                                  icon: const Icon(Icons.facebook_rounded, size: 20),
                                  label: const Text('Facebook', style: TextStyle(fontWeight: FontWeight.w700)),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF229ED9),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 11),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  ),
                                  onPressed: () => _openUrl(context, ref, _telegramUrl, _telegramHandle),
                                  icon: const Icon(Icons.send_rounded, size: 18),
                                  label: const Text('Telegram', style: TextStyle(fontWeight: FontWeight.w700)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Center(
                            child: Text(
                              'facebook.com/md.shahin0964  •  $_telegramHandle',
                              style: TextStyle(fontSize: 11, color: muted, fontFamily: 'monospace'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // About App Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: borderColor, width: 1.5),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'About Network Tools',
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: titleColor),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Network Tools is a professional Android network diagnostics, wireless analysis, '
                            'real-time speed testing, live ping watchlist, LAN/port scanning, and per-app traffic '
                            'monitoring toolkit built for accuracy, privacy, and speed without root access.',
                            style: TextStyle(fontSize: 12.5, height: 1.45, color: muted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Proprietary Copyright & License Warning Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF24161A) : const Color(0xFFFFF5F5),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: const Color(0xFFDA1E28).withValues(alpha: 0.35),
                          width: 1.2,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.gpp_maybe_rounded, color: Color(0xFFDA1E28), size: 20),
                              SizedBox(width: 8),
                              Text(
                                'Proprietary License & Copyright',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFDA1E28),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '© 2026 Md. Shahin • Nox Studios Ltd. All Rights Reserved.\n\n'
                            'This application is NOT open source. All source code, design assets, and '
                            'compiled binaries are strictly proprietary intellectual property of Md. Shahin. '
                            'Copying, modifying, decompiling, redistributing, or using this app or its source '
                            'code in any form without explicit written permission from the developer is strictly prohibited.',
                            style: TextStyle(fontSize: 12, height: 1.45, color: isDark ? Colors.white70 : const Color(0xFF5A1A1E)),
                          ),
                        ],
                      ),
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
}
