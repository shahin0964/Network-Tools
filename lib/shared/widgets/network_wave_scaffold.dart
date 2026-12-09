import 'dart:math' as math;
import 'package:flutter/material.dart';

abstract final class AppBrandColors {
  static const blue = Color(0xFF0878F9);
  static const darkBlue = Color(0xFF082B70);
  static const navy = Color(0xFF101D48);
  static const text = Color(0xFF17264D);
  static const muted = Color(0xFF697797);
  static const green = Color(0xFF13C978);
}

class AppWaveBackground extends StatefulWidget {
  const AppWaveBackground({super.key, required this.child});

  final Widget child;

  @override
  State<AppWaveBackground> createState() => _AppWaveBackgroundState();
}

class _AppWaveBackgroundState extends State<AppWaveBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      children: [
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => CustomPaint(
              painter: BackgroundWavePainter(_controller.value, isDark: isDark),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class NetworkPageHeader extends StatelessWidget {
  const NetworkPageHeader({
    super.key,
    required this.icon,
    required this.titleFirst,
    required this.titleSecond,
    required this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String titleFirst;
  final String titleSecond;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : AppBrandColors.navy;
    final subColor = isDark ? const Color(0xFF94A3B8) : AppBrandColors.muted;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
      child: Row(
        children: [
          Container(
            height: 46,
            width: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [Color(0xFF00BFFF), Color(0xFF0759ED)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: [
                BoxShadow(
                  color: AppBrandColors.blue.withValues(alpha: 0.28),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 25),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RichText(
                  text: TextSpan(
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: titleColor,
                      letterSpacing: -0.5,
                    ),
                    children: [
                      TextSpan(text: '$titleFirst '),
                      TextSpan(
                        text: titleSecond,
                        style: const TextStyle(color: AppBrandColors.blue),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: subColor, fontSize: 12, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class BackgroundWavePainter extends CustomPainter {
  BackgroundWavePainter(this.animation, {required this.isDark});

  final double animation;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    paint.shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: isDark
          ? const [Color(0xFF0E1117), Color(0xFF111827), Color(0xFF0E1117)]
          : const [Color(0xFFF8FAFF), Color(0xFFEAF2FF), Color(0xFFF5F8FF)],
    ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    canvas.drawRect(Offset.zero & size, paint);
    paint.shader = null;

    final offset = math.sin(animation * math.pi * 2) * 30;
    final path1 = Path()
      ..moveTo(0, size.height * 0.76 + offset)
      ..cubicTo(
        size.width * 0.3,
        size.height * 0.68 + offset,
        size.width * 0.65,
        size.height * 0.84 - offset,
        size.width,
        size.height * 0.73 + offset,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    paint.color = (isDark ? const Color(0xFF0F62FE) : const Color(0xFFB9D7FF)).withValues(alpha: isDark ? 0.08 : 0.22);
    canvas.drawPath(path1, paint);

    final path2 = Path()
      ..moveTo(0, size.height * 0.84 - offset)
      ..cubicTo(
        size.width * 0.35,
        size.height * 0.75 - offset,
        size.width * 0.7,
        size.height * 0.94 + offset,
        size.width,
        size.height * 0.81 - offset,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    paint.color = (isDark ? const Color(0xFF009D9A) : const Color(0xFF80B9FF)).withValues(alpha: isDark ? 0.07 : 0.18);
    canvas.drawPath(path2, paint);
  }

  @override
  bool shouldRepaint(covariant BackgroundWavePainter oldDelegate) =>
      oldDelegate.animation != animation || oldDelegate.isDark != isDark;
}
