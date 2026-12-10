import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/storage/database_helper.dart';
import '../../dashboard/presentation/home_screen.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;
  String _statusText = 'Initializing engine...';

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
    _bootstrapApp();
  }

  Future<void> _bootstrapApp() async {
    final sw = Stopwatch()..start();
    try {
      await ref.read(databaseHelperProvider).database;
      if (mounted) {
        setState(() => _statusText = 'Reading network state...');
      }
      await ref.read(dashboardProvider.future).timeout(const Duration(seconds: 3));
    } catch (_) {
      // Proceed to Home even if network is offline or slow
    }

    // Keep splash visible briefly so transition feels smooth and never flickers
    final remaining = 900 - sw.elapsedMilliseconds;
    if (remaining > 0) {
      await Future<void>.delayed(Duration(milliseconds: remaining));
    }

    if (mounted) {
      context.go('/home');
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Scaffold(
      backgroundColor: const Color(0xFF010A2E),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF010722), Color(0xFF010A2E), Color(0xFF021140)],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Image.asset(
                'assets/images/splash_bg.jpg',
                fit: BoxFit.contain,
                width: double.infinity,
                height: double.infinity,
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: size.height * 0.72,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: _spinController,
                    builder: (_, __) => CustomPaint(
                      size: const Size(52, 52),
                      painter: _SegmentedRingPainter(_spinController.value),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _statusText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SegmentedRingPainter extends CustomPainter {
  _SegmentedRingPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const segments = 12;
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width / 2;
    final innerR = outerR * 0.56;
    final activeIndex = (progress * segments).floor() % segments;

    for (var i = 0; i < segments; i++) {
      final angle = (i * 2 * math.pi / segments) - math.pi / 2;
      final dist = (activeIndex - i + segments) % segments;
      final alpha = (1.0 - (dist / segments) * 0.82).clamp(0.18, 1.0);
      final color = Color.lerp(const Color(0xFF0A66FF), const Color(0xFF66EEFF), alpha)!;

      final paint = Paint()
        ..color = color.withValues(alpha: alpha)
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round;

      final p1 = Offset(center.dx + innerR * math.cos(angle), center.dy + innerR * math.sin(angle));
      final p2 = Offset(center.dx + outerR * math.cos(angle), center.dy + outerR * math.sin(angle));
      canvas.drawLine(p1, p2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SegmentedRingPainter oldDelegate) => oldDelegate.progress != progress;
}
