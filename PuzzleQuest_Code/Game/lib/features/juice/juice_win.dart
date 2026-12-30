/// MEGA wave "gameplay juice" — win celebration.
///
/// Confetti + sequential stars + coin count-up for the win dialog.
/// [stars] and [coins] MUST be the verified server result values; this
/// widget only animates their presentation and never computes rewards.
///
/// Reduced motion ([LifeQuality.still]) / off: no confetti, no ticker —
/// stars and the final coin total are shown immediately, because they are
/// information, not decoration. Lite spends the low-end confetti budget.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'juice_effects.dart' show juicePalette;
import 'juice_policy.dart';

class _ConfettiPainter extends CustomPainter {
  const _ConfettiPainter({required this.specs, required this.t});

  final List<JuiceParticleSpec> specs;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (final spec in specs) {
      final local = juiceClamp01((t - spec.delay * 0.6) / (1 - spec.delay * 0.6));
      if (local <= 0) continue;
      // Deterministic start column across the top, falling with sway.
      final startX = ((spec.angle / 6.283185307179586) % 1.0) * size.width;
      final fall = juiceEaseOutCubic(local) * 0.35 + local * 0.65;
      final y = -16 + fall * (size.height + 32);
      final sway = math.sin(local * math.pi * 4 + spec.spin) * 14;
      final x = startX + sway + (spec.speed - 0.675) * 60 * local;
      final alpha = local > 0.82 ? (1 - local) / 0.18 : 1.0;
      if (alpha <= 0.01) continue;
      paint.color = juicePalette[spec.colorIndex % juicePalette.length]
          .withValues(alpha: alpha * 0.95);
      final s = spec.size * 1.5;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(spec.spin * local * 2);
      // Flip illusion: width oscillates as the piece tumbles.
      final flip = 0.35 + 0.65 * math.sin(local * math.pi * 6 + spec.spin).abs();
      switch (spec.shape) {
        case 1:
          canvas.drawRect(
            Rect.fromCenter(
              center: Offset.zero,
              width: s * 1.7 * flip,
              height: s,
            ),
            paint,
          );
        case 2:
          canvas.drawCircle(Offset.zero, s * 0.55, paint);
        default:
          final path = Path()
            ..moveTo(0, -s)
            ..lineTo(s * 0.6, 0)
            ..lineTo(0, s)
            ..lineTo(-s * 0.6, 0)
            ..close();
          canvas.drawPath(path, paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t || old.specs != specs;
}

/// Falling confetti layer (full-area, ignore-pointer). Used by
/// [WinCelebration] and by the overlay for a win-event burst.
/// In still/off it paints nothing and completes immediately.
class WinConfetti extends StatefulWidget {
  const WinConfetti({
    super.key,
    required this.quality,
    this.seed = 7000,
    this.onComplete,
  });

  final LifeQuality quality;
  final int seed;
  final VoidCallback? onComplete;

  @override
  State<WinConfetti> createState() => _WinConfettiState();
}

class _WinConfettiState extends State<WinConfetti>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _completed = false;
  late final List<JuiceParticleSpec> _specs = juiceParticles(
    seed: widget.seed,
    count: juiceParticleBudget(JuiceEffect.winConfetti, widget.quality),
  );

  @override
  void initState() {
    super.initState();
    final duration = juiceEffectDuration(JuiceEffect.winConfetti, widget.quality);
    if (duration <= Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
    } else {
      _controller = AnimationController(vsync: this, duration: duration)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _finish();
        })
        ..forward();
    }
  }

  void _finish() {
    if (_completed) return;
    _completed = true;
    widget.onComplete?.call();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) => RepaintBoundary(
          child: CustomPaint(
            painter: _ConfettiPainter(specs: _specs, t: controller.value),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

/// One star of the win row. Earned stars pop in sequentially with an
/// overshoot; unearned stars stay as dim outlines. Pure presentation of
/// the server rating.
class SequentialStars extends StatelessWidget {
  const SequentialStars({
    super.key,
    required this.stars,
    required this.t,
    required this.quality,
    this.starCount = 3,
    this.size = 56,
  });

  /// Earned stars (server rating), clamped to 0..[starCount].
  final int stars;

  /// Celebration fraction 0..1 (1 = final frame).
  final double t;
  final LifeQuality quality;
  final int starCount;
  final double size;

  @override
  Widget build(BuildContext context) {
    final earned = stars.clamp(0, starCount).toInt();
    return Semantics(
      label: 'النجوم $earned من $starCount',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < starCount; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _star(i, earned),
            ),
        ],
      ),
    );
  }

  Widget _star(int index, int earned) {
    // Middle star sits higher, classic podium arrangement (for 3 stars).
    final lift = starCount == 3 && index == 1 ? -12.0 : 0.0;
    final isEarned = index < earned;
    final scale = isEarned
        ? juiceStarScale(t, index, starCount: starCount, quality: quality)
        : 1.0;
    return Transform.translate(
      offset: Offset(0, lift),
      child: Transform.scale(
        scale: scale.clamp(0.0, 1.4).toDouble(),
        child: Icon(
          isEarned ? Icons.star_rounded : Icons.star_outline_rounded,
          size: size,
          color: isEarned
              ? PQColors.gold
              : PQColors.muted.withValues(alpha: 0.45),
          shadows: isEarned
              ? const <Shadow>[
                  Shadow(color: Color(0x88FFBB31), blurRadius: 16),
                ]
              : null,
        ),
      ),
    );
  }
}

/// Coin count-up label: coin disc + number counting to the server total.
/// Reduced motion shows the total immediately.
class CoinCountUp extends StatelessWidget {
  const CoinCountUp({
    super.key,
    required this.coins,
    required this.t,
    required this.quality,
    this.arabic = true,
  });

  final int coins;
  final double t;
  final LifeQuality quality;
  final bool arabic;

  @override
  Widget build(BuildContext context) {
    final value = juiceCoinCountUp(t, totalCoins: coins, quality: quality);
    return Semantics(
      label: arabic ? 'العملات $coins' : 'Coins $coins',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: PQColors.gold,
              border: Border.all(color: const Color(0xFFD9930D), width: 2.5),
              boxShadow: const <BoxShadow>[
                BoxShadow(color: Color(0x66FFBB31), blurRadius: 10),
              ],
            ),
            child: const Icon(
              Icons.star_rounded,
              size: 17,
              color: Color(0xFF8A5A00),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '+$value',
            textDirection: TextDirection.ltr,
            style: const TextStyle(
              fontFamily: 'Tajawal',
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: PQColors.gold,
            ),
          ),
          if (arabic) ...<Widget>[
            const SizedBox(width: 6),
            const Text(
              'عملة',
              style: TextStyle(
                fontFamily: 'Tajawal',
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: PQColors.white,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Full win celebration block for the win dialog: confetti behind,
/// sequential stars, coin count-up, optional Arabic headline. Drives its
/// own clock; [onFinished] fires when the animation completes (immediately
/// in still/off, after the final frame is painted).
class WinCelebration extends StatefulWidget {
  const WinCelebration({
    super.key,
    required this.stars,
    required this.coins,
    required this.quality,
    this.headlineAr = 'أحسنت! أكملت الصورة',
    this.onFinished,
  });

  /// Server rating 0..3.
  final int stars;

  /// Server-awarded coins for this completion.
  final int coins;
  final LifeQuality quality;
  final String headlineAr;
  final VoidCallback? onFinished;

  @override
  State<WinCelebration> createState() => _WinCelebrationState();
}

class _WinCelebrationState extends State<WinCelebration>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    final duration = juiceWinDuration(widget.quality);
    if (duration <= Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
    } else {
      _controller = AnimationController(vsync: this, duration: duration)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _finish();
        })
        ..forward();
    }
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    widget.onFinished?.call();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Widget _content(double t) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (widget.headlineAr.isNotEmpty) ...<Widget>[
          Text(
            widget.headlineAr,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Tajawal',
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: PQColors.white,
            ),
          ),
          const SizedBox(height: 14),
        ],
        SequentialStars(stars: widget.stars, t: t, quality: widget.quality),
        const SizedBox(height: 16),
        CoinCountUp(coins: widget.coins, t: t, quality: widget.quality),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      // Still/off: final frame, no confetti, no ticker.
      return _content(1);
    }
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned.fill(
          child: WinConfetti(
            quality: widget.quality,
            seed: 7000 + widget.stars * 101 + (widget.coins % 997),
          ),
        ),
        AnimatedBuilder(
          animation: controller,
          builder: (context, _) => _content(controller.value),
        ),
      ],
    );
  }
}
