import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// World-unlock cinematic overlay: the new world gate scales in with an
/// elastic bounce over a radial glow, confetti-lite falls, Arabic headline,
/// and a big continue button. Always skippable (tap anywhere / skip button);
/// with reduced motion it appears statically with no confetti and no bounce.
///
/// Pure presentation: showing this never unlocks anything server-side. The
/// integrator shows it *after* the backend confirms the unlock, and listens
/// to [onFinished] to dismiss / navigate.
class WorldUnlockCinematic extends StatefulWidget {
  const WorldUnlockCinematic({
    super.key,
    required this.worldTitleAr,
    this.subtitleAr = 'عالم جديد فُتح لك!',
    this.accent = const Color(0xFFFFBB31),
    this.reducedMotion = false,
    this.autoFinishAfter = const Duration(seconds: 4),
    this.onFinished,
  });

  final String worldTitleAr;
  final String subtitleAr;
  final Color accent;
  final bool reducedMotion;

  /// Auto-dismiss delay; null = wait for the player. Ignored if the player
  /// taps first (skip is always available).
  final Duration? autoFinishAfter;
  final VoidCallback? onFinished;

  @override
  State<WorldUnlockCinematic> createState() => _WorldUnlockCinematicState();
}

class _WorldUnlockCinematicState extends State<WorldUnlockCinematic>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _autoTimer;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    if (widget.reducedMotion) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
    final auto = widget.autoFinishAfter;
    if (auto != null) {
      _autoTimer = Timer(auto, _finish);
    }
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _finish() {
    if (_finished || !mounted) return;
    _finished = true;
    _autoTimer?.cancel();
    widget.onFinished?.call();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = widget.reducedMotion ||
        MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: 'تم فتح عالم جديد: ${widget.worldTitleAr}',
      child: GestureDetector(
        key: const Key('world-unlock-cinematic'),
        behavior: HitTestBehavior.opaque,
        onTap: _finish,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = reduce ? 1.0 : _controller.value;
            final scale = reduce
                ? 1.0
                : Curves.elasticOut.transform(t.clamp(0.0, 1.0));
            return Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xB3131030)),
                CustomPaint(
                  painter: _UnlockGlowConfettiPainter(
                    progress: t,
                    accent: widget.accent,
                    confetti: !reduce,
                  ),
                ),
                Center(
                  child: Transform.scale(
                    scale: scale.clamp(0.0, 1.25),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _GateBadge(accent: widget.accent, glow: t),
                        const SizedBox(height: 20),
                        Text(
                          widget.subtitleAr,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFFFBB31),
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          widget.worldTitleAr,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFF7F4FF),
                            fontSize: 36,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          key: const Key('world-unlock-continue'),
                          onPressed: _finish,
                          icon: const Icon(Icons.explore_rounded),
                          label: const Text('هيا نستكشف!'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF23C41C),
                            foregroundColor: const Color(0xFF131030),
                            minimumSize: const Size(190, 56),
                            textStyle: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w800),
                          ),
                        ),
                        TextButton(
                          key: const Key('world-unlock-skip'),
                          onPressed: _finish,
                          child: const Text('تخطي',
                              style: TextStyle(color: Color(0xFFBFB8D6))),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _GateBadge extends StatelessWidget {
  const _GateBadge({required this.accent, required this.glow});
  final Color accent;
  final double glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 132,
      height: 132,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [
          Color.lerp(Colors.white, accent, 0.35)!,
          accent,
          Color.lerp(accent, const Color(0xFF8F3DF4), 0.55)!,
        ]),
        border: Border.all(color: Colors.white, width: 4),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.35 + 0.45 * glow.clamp(0.0, 1.0)),
            blurRadius: 34 + 30 * glow.clamp(0.0, 1.0),
            spreadRadius: 6,
          ),
        ],
      ),
      child: const Icon(Icons.lock_open_rounded,
          size: 62, color: Color(0xFF131030)),
    );
  }
}

/// Radial glow + confetti-lite (fixed-seed pieces, cheap rects/circles).
class _UnlockGlowConfettiPainter extends CustomPainter {
  const _UnlockGlowConfettiPainter({
    required this.progress,
    required this.accent,
    required this.confetti,
  });

  final double progress;
  final Color accent;
  final bool confetti;

  static const _colors = [
    Color(0xFFFFBB31),
    Color(0xFF8F3DF4),
    Color(0xFF23C41C),
    Color(0xFFF76B87),
    Color(0xFF4AA8E8),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.42);
    final radius = size.shortestSide * (0.35 + 0.45 * progress);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(colors: [
          accent.withValues(alpha: 0.50 * progress),
          accent.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    if (!confetti || progress <= 0) return;
    final rng = math.Random(7);
    for (var i = 0; i < 90; i++) {
      final x = rng.nextDouble() * size.width;
      final speed = 0.55 + rng.nextDouble() * 0.7;
      final fall = (progress * speed + rng.nextDouble() * 0.25) % 1.15;
      final y = fall * size.height - 20;
      final sway = math.sin(progress * 6 + i) * 12;
      final paint = Paint()
        ..color = _colors[i % _colors.length]
            .withValues(alpha: (1 - (fall - 0.85).clamp(0.0, 0.3) / 0.3) * 0.95);
      if (i % 3 == 0) {
        canvas.drawCircle(Offset(x + sway, y), 4.5, paint);
      } else {
        canvas.save();
        canvas.translate(x + sway, y);
        canvas.rotate(progress * 5 + i);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              const Rect.fromLTWH(-5, -3, 10, 6), const Radius.circular(2)),
          paint,
        );
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_UnlockGlowConfettiPainter old) =>
      old.progress != progress || old.accent != accent || old.confetti != confetti;
}
