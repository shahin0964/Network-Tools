import 'package:flutter/material.dart';

enum BadgeTone { success, warning, error, info, neutral }

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.tone,
  });

  final String label;
  final BadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final (Color fg, Color bg) = switch (tone) {
      BadgeTone.success => (
          isDark ? const Color(0xFF42BE65) : const Color(0xFF198038),
          (isDark ? const Color(0xFF42BE65) : const Color(0xFF198038)).withValues(alpha: 0.14),
        ),
      BadgeTone.warning => (
          isDark ? const Color(0xFFF1C21B) : const Color(0xFFB28600),
          (isDark ? const Color(0xFFF1C21B) : const Color(0xFFB28600)).withValues(alpha: 0.16),
        ),
      BadgeTone.error => (
          isDark ? const Color(0xFFFA4D56) : const Color(0xFFDA1E28),
          (isDark ? const Color(0xFFFA4D56) : const Color(0xFFDA1E28)).withValues(alpha: 0.14),
        ),
      BadgeTone.info => (
          isDark ? const Color(0xFF78A9FF) : const Color(0xFF0F62FE),
          (isDark ? const Color(0xFF78A9FF) : const Color(0xFF0F62FE)).withValues(alpha: 0.14),
        ),
      BadgeTone.neutral => (
          Theme.of(context).colorScheme.onSurfaceVariant,
          Theme.of(context).colorScheme.surfaceContainerHighest,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
