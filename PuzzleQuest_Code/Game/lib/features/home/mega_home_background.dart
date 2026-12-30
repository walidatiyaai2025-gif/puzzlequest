import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Animated, fully code-drawn home backdrop: a slowly breathing sky
/// gradient, a soft sun glow, drifting sparkle dots, and three parallax
/// hill layers that shift with the world carousel ([parallax] is the
/// fractional page position).
///
/// Reduced motion: when [reduceMotion] is true no ticker runs and a single
/// composed frame is painted. Original art only — no image assets.
class MegaHomeBackground extends StatefulWidget {
  const MegaHomeBackground({
    super.key,
    this.reduceMotion = false,
    this.parallax = 0,
  });

  final bool reduceMotion;

  /// Fractional carousel page (0, 0.5, 1, ...). Hills move at different
  /// depths against it for a parallax feel. Ignored under reduced motion.
  final double parallax;

  @override
  State<MegaHomeBackground> createState() => _MegaHomeBackgroundState();
}

class _MegaHomeBackgroundState extends State<MegaHomeBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  );

  @override
  void initState() {
    super.initState();
    if (!widget.reduceMotion) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(MegaHomeBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reduceMotion && _controller.isAnimating) {
      _controller.stop();
    } else if (!widget.reduceMotion && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => CustomPaint(
          painter: _MegaHomeSkyPainter(
            t: widget.reduceMotion ? 0.35 : _controller.value,
            parallax: widget.reduceMotion ? 0 : widget.parallax,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _MegaHomeSkyPainter extends CustomPainter {
  const _MegaHomeSkyPainter({required this.t, required this.parallax});

  /// 0..1 breathing phase for gradient/sparkles.
  final double t;
  final double parallax;

  static const _skyTopA = Color(0xFF123B6D);
  static const _skyTopB = Color(0xFF1B5E7A);
  static const _skyMidA = Color(0xFF2E8B8B);
  static const _skyMidB = Color(0xFF3FA46A);
  static const _skyLow = Color(0xFFF6D9A0);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final sky = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(_skyTopA, _skyTopB, t)!,
          Color.lerp(_skyMidA, _skyMidB, t)!,
          _skyLow,
        ],
        stops: const [0, 0.55, 1],
      ).createShader(rect);
    canvas.drawRect(rect, sky);

    _paintSun(canvas, size);
    _paintSparkles(canvas, size);
    // Far -> near hills; nearer layers travel further with the carousel.
    _paintHills(canvas, size, depth: 6, base: 0.62, amp: 26,
        color: const Color(0xFF2F7A5C).withValues(alpha: 0.55), seed: 1.7);
    _paintHills(canvas, size, depth: 14, base: 0.74, amp: 34,
        color: const Color(0xFF256B4C).withValues(alpha: 0.75), seed: 4.1);
    _paintHills(canvas, size, depth: 26, base: 0.88, amp: 30,
        color: const Color(0xFF17452F).withValues(alpha: 0.92), seed: 2.3);
  }

  void _paintSun(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.78, size.height * 0.16);
    final radius = size.shortestSide * 0.34;
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFFE9B0).withValues(alpha: 0.85),
          const Color(0xFFFFE9B0).withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, glow);
    canvas.drawCircle(
      center,
      size.shortestSide * 0.055,
      Paint()..color = const Color(0xFFFFF3C4),
    );
  }

  void _paintSparkles(Canvas canvas, Size size) {
    // Deterministic pseudo-random dots (fixed seed => stable composition,
    // no per-frame allocation of a Random).
    final paint = Paint()..color = Colors.white;
    for (var i = 0; i < 42; i++) {
      final fx = _fract(math.sin(i * 127.1) * 43758.5453);
      final fy = _fract(math.sin(i * 311.7) * 12543.1234);
      final twinkle = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * math.pi * 2 + i));
      paint.color = Colors.white.withValues(alpha: 0.5 * twinkle);
      canvas.drawCircle(
        Offset(fx * size.width, fy * size.height * 0.5),
        1.1 + (i % 3) * 0.7,
        paint,
      );
    }
  }

  void _paintHills(
    Canvas canvas,
    Size size, {
    required double depth,
    required double base,
    required double amp,
    required Color color,
    required double seed,
  }) {
    final shift = -parallax * depth;
    final path = Path()..moveTo(-40, size.height);
    for (var x = -40.0; x <= size.width + 40; x += 16) {
      final y = size.height * base +
          math.sin((x + shift * 3) / 130 + seed) * amp +
          math.sin((x + shift * 3) / 47 + seed * 2) * amp * 0.25;
      path.lineTo(x + shift, y);
    }
    path
      ..lineTo(size.width + 40, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  double _fract(double v) => v - v.floorToDouble();

  @override
  bool shouldRepaint(_MegaHomeSkyPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.parallax != parallax;
}
