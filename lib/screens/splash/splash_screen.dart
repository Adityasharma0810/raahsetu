import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/app_colors.dart';
import '../../l10n/l10n.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/app_logo.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _fade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.75, curve: Curves.easeOut),
    );
    _scale = Tween<double>(begin: 0.86, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );
    _controller.forward();
    _timer = Timer(const Duration(milliseconds: 2000), _navigateNext);
  }

  Future<void> _navigateNext() async {
    if (!mounted) return;
    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      if (session == null) {
        if (mounted) context.go('/welcome');
        return;
      }
      // Try to load profile
      await ref.read(authControllerProvider.notifier).refreshProfile();
      if (!mounted) return;
      final profile = ref.read(authControllerProvider).valueOrNull;
      if (profile == null) {
        context.go('/onboarding');
      } else {
        // Role-based routing
        final roleString = profile.role.name;
        if (roleString == 'porter' || roleString.contains('porter')) {
          context.go('/porter/home');
        } else {
          context.go('/requester/home');
        }
      }
    } catch (e) {
      if (!mounted) return;
      // On error, go to welcome
      context.go('/welcome');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(painter: _SplashBackdropPainter()),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                children: <Widget>[
                  const Spacer(flex: 3),
                  FadeTransition(
                    opacity: _fade,
                    child: ScaleTransition(
                      scale: _scale,
                      child: Column(
                        children: <Widget>[
                          const RaahSetuMark(size: 92),
                          const SizedBox(height: 22),
                          const RaahSetuWordmark(fontSize: 40),
                          const SizedBox(height: 14),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              context.l10n.splashTagline,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontSize: 13.5,
                                    height: 1.45,
                                    letterSpacing: 0.2,
                                    color: AppColors.textSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(flex: 4),
                  const CircularProgressIndicator(),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SplashBackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint wash = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.6, -0.65),
        radius: 1.15,
        colors: <Color>[Color(0xFFE4F2E8), AppColors.background],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, wash);

    final Paint line = Paint()
      ..color = AppColors.primary.withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final math.Random random = math.Random(7);
    for (int i = 0; i < 7; i++) {
      final Path path = Path()
        ..moveTo(-20, size.height * (0.15 + i * 0.11))
        ..cubicTo(
          size.width * 0.3,
          size.height * (0.08 + random.nextDouble() * 0.4),
          size.width * 0.7,
          size.height * (0.4 + random.nextDouble() * 0.4),
          size.width + 20,
          size.height * (0.1 + i * 0.12),
        );
      canvas.drawPath(path, line);
    }

    final Paint dot = Paint()..color = AppColors.primary.withValues(alpha: 0.12);
    for (int i = 0; i < 24; i++) {
      canvas.drawCircle(
        Offset(random.nextDouble() * size.width, random.nextDouble() * size.height),
        random.nextDouble() * 2.2 + 0.8,
        dot,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}