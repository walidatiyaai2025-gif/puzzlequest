/// MEGA wave "gameplay juice" — overlay / effect widgets.
///
/// Original code-drawn art only (CustomPainter): no new assets, no new
/// dependencies. Every widget here is decorative:
///
/// * overlays are [IgnorePointer] and never change layout size;
/// * painters sit inside [RepaintBoundary] so a burst never repaints the
///   board underneath;
/// * reduced motion ([LifeQuality.still]) paints one static frame with no
///   running ticker, [LifeQuality.off] paints nothing, and
///   [LifeQuality.lite] spends the low-end particle budget from
///   juice_policy.dart;
/// * nothing here touches scoring, journal, wallet or server state.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'juice_events.dart';
import 'juice_policy.dart';

/// Shared celebratory palette (approved theme tokens + one warm orange).
const List<Color> juicePalette = <Color>[
  PQColors.gold,
  PQColors.success,
  PQColors.primary,
  Color(0xFFFF8A3D),
  PQColors.white,
];

const List<Color> _goldenPalette = <Color>[
  PQColors.gold,
  Color(0xFFFFE29A),
  Color(0xFFFF8A3D),
  PQColors.white,
  PQColors.gold,
];

// ---------------------------------------------------------------------------
// One-shot driver: runs 0..1 once, or holds a static frame in still mode.
// ---------------------------------------------------------------------------

class _OneShot extends StatefulWidget {
  const _OneShot({
    required this.duration,
    required this.onComplete,
    required this.builder,
    this.staticHold = const Duration(milliseconds: 350),
  });

  final Duration duration;
  final VoidCallback? onComplete;
  final Widget Function(BuildContext context, double t) builder;

  /// How long the static (reduced-motion) frame stays before removal.
  final Duration staticHold;

  @override
  State<_OneShot> createState() => _OneShotState();
}

class _OneShotState extends State<_OneShot>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Timer? _holdTimer;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    if (widget.duration <= Duration.zero) {
      // Reduced motion / off: one static frame, no ticker, then remove.
      _holdTimer = Timer(widget.staticHold, _finish);
    } else {
      _controller = AnimationController(vsync: this, duration: widget.duration)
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
    _holdTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.builder(context, 0.55);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => widget.builder(context, controller.value),
    );
  }
}

/// Looping driver for ambient effects (glow pulse, heartbeat, flame).
/// Only creates/runs a ticker when [active]; still/off render [builder]
/// once with t = 0.5 (steady mid-state).
class _Loop extends StatefulWidget {
  const _Loop({
    required this.active,
    required this.period,
    required this.builder,
    this.reverse = false,
  });

  final bool active;
  final Duration period;
  final bool reverse;
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<_Loop> createState() => _LoopState();
}

class _LoopState extends State<_Loop> with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_Loop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.period != widget.period ||
        oldWidget.reverse != widget.reverse) {
      _sync();
    }
  }

  void _sync() {
    if (!widget.active || widget.period <= Duration.zero) {
      _controller?.dispose();
      _controller = null;
      return;
    }
    _controller ??= AnimationController(vsync: this);
    _controller!.duration = widget.period;
    if (!_controller!.isAnimating) {
      _controller!.repeat(reverse: widget.reverse);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.builder(context, 0.5);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => widget.builder(context, controller.value),
    );
  }
}

// ---------------------------------------------------------------------------
// Particle painters.
// ---------------------------------------------------------------------------

class _BurstPainter extends CustomPainter {
  const _BurstPainter({
    required this.specs,
    required this.t,
    required this.origin,
    required this.radius,
    required this.palette,
    this.gravity = 0.35,
    this.ringColor,
  });

  final List<JuiceParticleSpec> specs;
  final double t;
  final Offset origin; // Alignment-space -1..1 converted by caller paint size
  final double radius;
  final List<Color> palette;
  final double gravity;
  final Color? ringColor;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(
      (origin.dx + 1) / 2 * size.width,
      (origin.dy + 1) / 2 * size.height,
    );
    final paint = Paint()..style = PaintingStyle.fill;

    // Expanding ring under the particles.
    final ring = ringColor;
    if (ring != null && t < 0.7) {
      final ringT = juiceClamp01(t / 0.7);
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * (1 - ringT) + 0.5
        ..color = ring.withValues(alpha: 0.55 * (1 - ringT));
      canvas.drawCircle(centre, radius * 0.25 + radius * 0.75 * ringT, paint);
      paint.style = PaintingStyle.fill;
    }

    for (final spec in specs) {
      final local = juiceClamp01((t - spec.delay) / (1 - spec.delay));
      if (local <= 0) continue;
      final eased = juiceEaseOutCubic(local);
      final dist = radius * spec.speed * eased;
      final pos = centre +
          Offset(
            math.cos(spec.angle) * dist,
            math.sin(spec.angle) * dist +
                gravity * radius * local * local,
          );
      final alpha = (1 - local) * 0.95;
      if (alpha <= 0.01) continue;
      paint.color =
          palette[spec.colorIndex % palette.length].withValues(alpha: alpha);
      final s = spec.size * (1 - 0.45 * local);
      switch (spec.shape) {
        case 1:
          canvas.save();
          canvas.translate(pos.dx, pos.dy);
          canvas.rotate(spec.spin * local);
          canvas.drawRect(
            Rect.fromCenter(center: Offset.zero, width: s * 1.6, height: s),
            paint,
          );
          canvas.restore();
        case 2:
          // Four-point sparkle diamond.
          final path = Path()
            ..moveTo(pos.dx, pos.dy - s * 1.7)
            ..lineTo(pos.dx + s * 0.55, pos.dy)
            ..lineTo(pos.dx, pos.dy + s * 1.7)
            ..lineTo(pos.dx - s * 0.55, pos.dy)
            ..close();
          canvas.drawPath(path, paint);
        default:
          canvas.drawCircle(pos, s * 0.7, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) =>
      old.t != t || old.specs != specs || old.origin != origin;
}

class _VignettePainter extends CustomPainter {
  const _VignettePainter({required this.alpha, required this.color});

  final double alpha;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (alpha <= 0.003) return;
    final rect = Offset.zero & size;
    final paint = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 0.95,
        colors: <Color>[
          color.withValues(alpha: 0),
          color.withValues(alpha: alpha * 0.35),
          color.withValues(alpha: alpha),
        ],
        stops: const <double>[0.55, 0.82, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(_VignettePainter old) =>
      old.alpha != alpha || old.color != color;
}

// ---------------------------------------------------------------------------
// Snap burst (+ floating display points).
// ---------------------------------------------------------------------------

/// Particle burst + expanding ring at the snapped piece, with an optional
/// floating "+points" / "×N" label. Full-area overlay; place inside the
/// board stack (the [JuiceOverlay] does this for you).
class SnapBurst extends StatelessWidget {
  const SnapBurst({
    super.key,
    required this.event,
    required this.quality,
    this.onComplete,
  });

  final JuiceSnapEvent event;
  final LifeQuality quality;
  final VoidCallback? onComplete;

  @override
  Widget build(BuildContext context) {
    if (quality == LifeQuality.off) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onComplete?.call());
      return const SizedBox.shrink();
    }
    final specs = juiceParticles(
      seed: event.seed,
      count: juiceParticleBudget(JuiceEffect.snapBurst, quality),
    );
    return IgnorePointer(
      child: _OneShot(
        duration: juiceEffectDuration(JuiceEffect.snapBurst, quality),
        onComplete: onComplete,
        builder: (context, t) {
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              RepaintBoundary(
                child: CustomPaint(
                  painter: _BurstPainter(
                    specs: specs,
                    t: t,
                    origin: Offset(event.alignmentX, event.alignmentY),
                    radius: event.golden ? 92 : 72,
                    palette: event.golden ? _goldenPalette : juicePalette,
                    ringColor:
                        event.golden ? PQColors.gold : PQColors.success,
                  ),
                ),
              ),
              if (event.points > 0)
                Align(
                  alignment: Alignment(event.alignmentX, event.alignmentY),
                  child: Transform.translate(
                    offset: Offset(0, -18 - 34 * juiceEaseOutCubic(t)),
                    child: Opacity(
                      opacity: juiceClamp01(1.15 - t),
                      child: Text(
                        event.comboMultiplier >= 2
                            ? '+${event.points}  ×${event.comboMultiplier}'
                            : '+${event.points}',
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontFamily: 'Tajawal',
                          fontSize: event.comboMultiplier >= 6 ? 24 : 19,
                          fontWeight: FontWeight.w800,
                          color: Color(
                            comboTierForMultiplier(event.comboMultiplier).argb,
                          ),
                          shadows: const <Shadow>[
                            Shadow(color: Color(0x99000000), blurRadius: 6),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Wrong placement: red vignette flash + board shake wrapper.
// ---------------------------------------------------------------------------

/// Full-area red vignette flash for a wrong placement. Pair with
/// [JuiceShake] around the board for the shake half.
class WrongFlash extends StatelessWidget {
  const WrongFlash({
    super.key,
    required this.quality,
    this.onComplete,
  });

  final LifeQuality quality;
  final VoidCallback? onComplete;

  @override
  Widget build(BuildContext context) {
    if (quality == LifeQuality.off) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onComplete?.call());
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: _OneShot(
        duration: juiceAnimates(quality)
            ? const Duration(milliseconds: 520)
            : Duration.zero,
        onComplete: onComplete,
        builder: (context, t) => RepaintBoundary(
          child: CustomPaint(
            painter: _VignettePainter(
              alpha: juiceWrongFlashAlpha(t, quality),
              color: const Color(0xFFE53935),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

/// Wraps the board (or tray) and shakes it horizontally each time
/// [trigger] increments. Reduced motion / off: child untouched (the
/// [WrongFlash] vignette still communicates the error). Layout size never
/// changes; only a paint transform moves.
class JuiceShake extends StatefulWidget {
  const JuiceShake({
    super.key,
    required this.trigger,
    required this.quality,
    required this.child,
  });

  final int trigger;
  final LifeQuality quality;
  final Widget child;

  @override
  State<JuiceShake> createState() => _JuiceShakeState();
}

class _JuiceShakeState extends State<JuiceShake>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didUpdateWidget(JuiceShake oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger &&
        juiceAnimates(widget.quality)) {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 420),
      );
      _controller!.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null || !juiceAnimates(widget.quality)) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) => Transform.translate(
        offset: Offset(
          juiceShakeOffset(controller.value, widget.quality),
          0,
        ),
        child: child,
      ),
      child: widget.child,
    );
  }
}

// ---------------------------------------------------------------------------
// Section-complete wave sweep (+ exact row/column highlight).
// ---------------------------------------------------------------------------

class _SweepPainter extends CustomPainter {
  const _SweepPainter({
    required this.t,
    required this.event,
    required this.rtl,
    required this.specs,
  });

  final double t;
  final JuiceSectionEvent event;
  final bool rtl;
  final List<JuiceParticleSpec> specs;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;

    // Exact line highlight, fading out over the sweep.
    if (event.hasLine) {
      final cell = (event.isRow ? size.height : size.width) / event.gridSize!;
      final start = cell * event.lineIndex!;
      final rect = event.isRow
          ? Rect.fromLTWH(0, start, size.width, cell)
          : Rect.fromLTWH(start, 0, cell, size.height);
      paint.color = PQColors.gold.withValues(alpha: 0.30 * (1 - t));
      canvas.drawRect(rect, paint);
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = PQColors.gold.withValues(alpha: 0.8 * (1 - t));
      canvas.drawRect(rect.deflate(1), paint);
      paint.style = PaintingStyle.fill;
    }

    // Diagonal light band sweeping from the reading-start side.
    final pos = juiceSweepPosition(t);
    final bandCentre = rtl ? (1 - pos) : pos;
    final bandWidth = size.width * 0.28;
    final cx = bandCentre * (size.width + bandWidth) - bandWidth / 2;
    final bandRect = Rect.fromLTWH(cx - bandWidth / 2, 0, bandWidth, size.height);
    final fade = math.sin(juiceClamp01(t) * math.pi); // in-out
    paint.shader = LinearGradient(
      colors: <Color>[
        PQColors.gold.withValues(alpha: 0),
        PQColors.gold.withValues(alpha: 0.34 * fade),
        Colors.white.withValues(alpha: 0.42 * fade),
        PQColors.gold.withValues(alpha: 0),
      ],
      stops: const <double>[0, 0.4, 0.55, 1],
    ).createShader(bandRect);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.transform(Matrix4.skewX(rtl ? 0.35 : -0.35).storage);
    canvas.translate(-size.width / 2, -size.height / 2);
    canvas.drawRect(bandRect, paint);
    canvas.restore();
    paint.shader = null;

    // Sparkles riding the band.
    for (final spec in specs) {
      final local = juiceClamp01((t - spec.delay) / (1 - spec.delay));
      if (local <= 0) continue;
      final x = cx + (spec.speed - 0.675) * bandWidth;
      final y = ((spec.angle / 6.283185307179586) % 1.0) * size.height;
      paint.color = juicePalette[spec.colorIndex % juicePalette.length]
          .withValues(alpha: (1 - local) * 0.9);
      canvas.drawCircle(Offset(x, y), spec.size * 0.6, paint);
    }
  }

  @override
  bool shouldRepaint(_SweepPainter old) => old.t != t || old.event != event;
}

/// Golden wave sweep across the board when a row/column completes.
/// Direction follows [Directionality] (RTL sweeps right-to-left).
class SectionSweep extends StatelessWidget {
  const SectionSweep({
    super.key,
    required this.event,
    required this.quality,
    this.onComplete,
  });

  final JuiceSectionEvent event;
  final LifeQuality quality;
  final VoidCallback? onComplete;

  @override
  Widget build(BuildContext context) {
    if (quality == LifeQuality.off) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onComplete?.call());
      return const SizedBox.shrink();
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final specs = juiceParticles(
      seed: event.seed,
      count: juiceParticleBudget(JuiceEffect.sectionSweep, quality),
    );
    return IgnorePointer(
      child: _OneShot(
        duration: juiceEffectDuration(JuiceEffect.sectionSweep, quality),
        onComplete: onComplete,
        builder: (context, t) => RepaintBoundary(
          child: CustomPaint(
            painter: _SweepPainter(
              t: t,
              event: event,
              rtl: rtl,
              specs: specs,
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Golden piece: persistent glow pulse + sparkle trail burst.
// ---------------------------------------------------------------------------

class _SparkleOrbitPainter extends CustomPainter {
  const _SparkleOrbitPainter({required this.t, required this.intensity});

  final double t; // loop fraction
  final double intensity; // 0..1 pulse

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    final centre = Offset(size.width / 2, size.height / 2);
    final rx = size.width / 2 + 4;
    final ry = size.height / 2 + 4;
    for (var i = 0; i < 8; i++) {
      final angle = (i / 8) * math.pi * 2 + t * math.pi * 2;
      final pos = centre + Offset(math.cos(angle) * rx, math.sin(angle) * ry);
      final twinkle = 0.5 + 0.5 * math.sin(t * math.pi * 4 + i * 1.7);
      paint.color = PQColors.gold
          .withValues(alpha: (0.25 + 0.65 * twinkle) * intensity);
      final s = 2.2 + 2.4 * twinkle * intensity;
      final path = Path()
        ..moveTo(pos.dx, pos.dy - s * 1.8)
        ..lineTo(pos.dx + s * 0.55, pos.dy)
        ..lineTo(pos.dx, pos.dy + s * 1.8)
        ..lineTo(pos.dx - s * 0.55, pos.dy)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_SparkleOrbitPainter old) =>
      old.t != t || old.intensity != intensity;
}

/// Persistent golden glow around a piece still in play: pulsing gold
/// border/shadow + orbiting sparkles. Reduced motion: steady glow, no
/// orbit motion. Off / inactive: child untouched.
class GoldenGlow extends StatelessWidget {
  const GoldenGlow({
    super.key,
    required this.quality,
    required this.child,
    this.active = true,
    this.borderRadius = 12,
  });

  final LifeQuality quality;
  final Widget child;
  final bool active;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    if (!active || quality == LifeQuality.off) return child;
    return _Loop(
      active: juiceAnimates(quality),
      period: const Duration(milliseconds: 1400),
      builder: (context, t) {
        final pulse = juiceAnimates(quality)
            ? 0.5 + 0.5 * math.sin(t * math.pi * 2 - math.pi / 2)
            : juiceGoldenPulse(0, quality);
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(borderRadius),
                border: Border.all(
                  color: PQColors.gold.withValues(alpha: 0.55 + 0.45 * pulse),
                  width: 2 + 1.2 * pulse,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: PQColors.gold.withValues(alpha: 0.25 + 0.4 * pulse),
                    blurRadius: 10 + 12 * pulse,
                    spreadRadius: 1 + 2 * pulse,
                  ),
                ],
              ),
              child: child,
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _SparkleOrbitPainter(
                      t: juiceAnimates(quality) ? t : 0,
                      intensity: 0.4 + 0.6 * pulse,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Sparkle trail burst when a golden piece snaps (overlay one-shot).
class GoldenSparkleBurst extends StatelessWidget {
  const GoldenSparkleBurst({
    super.key,
    required this.event,
    required this.quality,
    this.onComplete,
  });

  final JuiceGoldenEvent event;
  final LifeQuality quality;
  final VoidCallback? onComplete;

  @override
  Widget build(BuildContext context) {
    if (quality == LifeQuality.off) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onComplete?.call());
      return const SizedBox.shrink();
    }
    final specs = juiceParticles(
      seed: event.seed,
      count: juiceParticleBudget(JuiceEffect.goldenSparkle, quality),
    );
    return IgnorePointer(
      child: _OneShot(
        duration: juiceEffectDuration(JuiceEffect.goldenSparkle, quality),
        onComplete: onComplete,
        builder: (context, t) => RepaintBoundary(
          child: CustomPaint(
            painter: _BurstPainter(
              specs: specs,
              t: t,
              origin: Offset(event.alignmentX, event.alignmentY),
              radius: 110,
              palette: _goldenPalette,
              gravity: -0.12, // sparkles drift up
              ringColor: PQColors.gold,
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Timer tension: heartbeat vignette + pulsing timer wrapper.
// ---------------------------------------------------------------------------

/// Red heartbeat vignette for the last 30 seconds (warn) / 15 seconds
/// (critical). Invisible above 30s, when untimed, or when off. Reduced
/// motion: steady faint vignette, no pulsing. Never blocks input and
/// never hides pieces (alpha capped in policy).
class TimerTensionVignette extends StatelessWidget {
  const TimerTensionVignette({
    super.key,
    required this.remainingMs,
    required this.limitMs,
    required this.quality,
  });

  final int remainingMs;
  final int limitMs;
  final LifeQuality quality;

  @override
  Widget build(BuildContext context) {
    final level = juiceTensionLevel(remainingMs: remainingMs, limitMs: limitMs);
    if (level == TensionLevel.none ||
        level == TensionLevel.expired ||
        quality == LifeQuality.off) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: _Loop(
        active: juiceAnimates(quality),
        period: Duration(milliseconds: juiceHeartbeatPeriodMs(level)),
        builder: (context, t) => RepaintBoundary(
          child: CustomPaint(
            painter: _VignettePainter(
              alpha: juiceTensionVignetteAlpha(t, level, quality),
              color: const Color(0xFFD32F2F),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

/// Wraps the timer text and heartbeat-scales it in the last 30 seconds.
/// Outside tension (or reduced motion/off) the child is untouched.
class TensionPulse extends StatelessWidget {
  const TensionPulse({
    super.key,
    required this.remainingMs,
    required this.limitMs,
    required this.quality,
    required this.child,
  });

  final int remainingMs;
  final int limitMs;
  final LifeQuality quality;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final level = juiceTensionLevel(remainingMs: remainingMs, limitMs: limitMs);
    if (!juiceAnimates(quality) ||
        level == TensionLevel.none ||
        level == TensionLevel.expired) {
      return child;
    }
    return _Loop(
      active: true,
      period: Duration(milliseconds: juiceHeartbeatPeriodMs(level)),
      builder: (context, t) => Transform.scale(
        scale: juiceHeartbeatScale(t, level, quality),
        child: child,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Near-complete anticipation glow.
// ---------------------------------------------------------------------------

/// Breathing gold glow around the board as completion nears (from 80%
/// placed, full intensity at <= 3 pieces left). Reduced motion: steady
/// glow. Off / far from complete / already complete: child untouched.
class NearCompleteGlow extends StatelessWidget {
  const NearCompleteGlow({
    super.key,
    required this.placed,
    required this.total,
    required this.quality,
    required this.child,
    this.borderRadius = 14,
  });

  final int placed;
  final int total;
  final LifeQuality quality;
  final Widget child;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final intensity =
        juiceNearCompleteIntensity(placed: placed, total: total);
    if (intensity <= 0 || quality == LifeQuality.off) return child;
    return _Loop(
      active: juiceAnimates(quality),
      period: const Duration(milliseconds: 1600),
      reverse: true,
      builder: (context, t) {
        final breath = juiceAnimates(quality) ? t : 0.5;
        final strength = intensity * (0.45 + 0.55 * breath);
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: PQColors.gold.withValues(alpha: 0.35 + 0.55 * strength),
              width: 2 + 2 * intensity,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: PQColors.gold.withValues(alpha: 0.45 * strength),
                blurRadius: 14 + 18 * strength,
                spreadRadius: 2 + 3 * strength,
              ),
            ],
          ),
          child: child,
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Combo meter (x2..x10, decay bar, escalating colours).
// ---------------------------------------------------------------------------

/// HUD combo meter. Feed it the integrator's current [ComboState]; it
/// pops on multiplier change and drains the decay bar over the state's
/// window, calling [onExpired] once when the window runs out (integrator
/// then resets its state via `comboTick`). Hidden below x2.
///
/// Reduced motion: no ticker and no pop; the bar shows [staticFraction]
/// (integrator passes `state.remainingFraction(nowMs)` on its own ticker
/// rebuilds) and the label still updates. The meter is information, so it
/// stays visible in still mode; only `off` hides it entirely.
class ComboMeter extends StatefulWidget {
  const ComboMeter({
    super.key,
    required this.state,
    required this.quality,
    this.onExpired,
    this.staticFraction = 1,
    this.arabic = true,
  });

  final ComboState state;
  final LifeQuality quality;
  final VoidCallback? onExpired;
  final double staticFraction;
  final bool arabic;

  @override
  State<ComboMeter> createState() => _ComboMeterState();
}

class _ComboMeterState extends State<ComboMeter>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _expiryFired = false;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didUpdateWidget(ComboMeter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state ||
        oldWidget.quality != widget.quality) {
      _restart();
    }
  }

  void _restart() {
    _expiryFired = false;
    if (!widget.state.hasCombo || !juiceAnimates(widget.quality)) {
      _controller?.dispose();
      _controller = null;
      return;
    }
    _controller ??= AnimationController(vsync: this);
    _controller!.duration = Duration(milliseconds: widget.state.windowMs);
    _controller!.removeStatusListener(_onStatus);
    _controller!.addStatusListener(_onStatus);
    _controller!.forward(from: 0);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_expiryFired) {
      _expiryFired = true;
      widget.onExpired?.call();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    if (widget.quality == LifeQuality.off || !state.hasCombo) {
      return const SizedBox.shrink();
    }
    final tier = comboTierForMultiplier(state.multiplier);
    final tierColor = Color(tier.argb);
    final label = widget.arabic
        ? '×${state.multiplier} ${tier.labelAr}'
        : '×${state.multiplier} COMBO';

    Widget pill(double fraction) {
      return Semantics(
        label: widget.arabic
            ? 'كومبو ×${state.multiplier}'
            : 'Combo ×${state.multiplier}',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: PQColors.surface.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: tierColor, width: 2),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: tierColor.withValues(alpha: 0.45),
                blurRadius: 12,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontFamily: widget.arabic ? 'Tajawal' : 'Lato',
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: tierColor,
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: 92,
                height: 5,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: juiceClamp01(fraction),
                    backgroundColor: Colors.white.withValues(alpha: 0.16),
                    valueColor: AlwaysStoppedAnimation<Color>(tierColor),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final controller = _controller;
    final Widget meter = controller == null
        ? pill(widget.staticFraction)
        : AnimatedBuilder(
            animation: controller,
            builder: (context, _) => pill(1 - controller.value),
          );

    if (!juiceAnimates(widget.quality)) return meter;
    // Pop on every multiplier change (key change restarts the tween).
    return TweenAnimationBuilder<double>(
      key: ValueKey<int>(state.multiplier),
      tween: Tween<double>(begin: 1.32, end: 1),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: meter,
    );
  }
}

// ---------------------------------------------------------------------------
// Streak flame.
// ---------------------------------------------------------------------------

class _FlamePainter extends CustomPainter {
  const _FlamePainter({required this.t, required this.tier});

  final double t; // loop fraction
  final int tier;

  void _flame(Canvas canvas, Size size, double scale, Color color, double sway) {
    final w = size.width * scale;
    final h = size.height * scale;
    final cx = size.width / 2 + sway;
    final base = size.height;
    final path = Path()
      ..moveTo(cx - w / 2, base)
      ..quadraticBezierTo(cx - w / 2, base - h * 0.45, cx - w * 0.12,
          base - h * 0.62)
      ..quadraticBezierTo(
          cx + sway * 1.6, base - h, cx + w * 0.22, base - h * 0.58)
      ..quadraticBezierTo(cx + w / 2, base - h * 0.42, cx + w / 2, base)
      ..quadraticBezierTo(cx, base + h * 0.06, cx - w / 2, base)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final flicker = math.sin(t * math.pi * 2) * 0.06;
    final sway = math.sin(t * math.pi * 2 + 0.8) * size.width * 0.05;
    // Outer -> inner layers, hotter colours toward the core. Higher tiers
    // shift the outer layer toward magenta.
    final outer = tier >= 4
        ? const Color(0xFFE040FB)
        : tier >= 3
            ? const Color(0xFFF76B87)
            : const Color(0xFFFF6B35);
    _flame(canvas, size, 1 + flicker, outer.withValues(alpha: 0.92), sway);
    _flame(canvas, size, 0.72 - flicker, const Color(0xFFFF8A3D), sway * 0.7);
    _flame(canvas, size, 0.46 + flicker, PQColors.gold, sway * 0.4);
    _flame(canvas, size, 0.24, const Color(0xFFFFF3C4), sway * 0.2);
  }

  @override
  bool shouldRepaint(_FlamePainter old) => old.t != t || old.tier != tier;
}

/// Streak flame with count label. Tier/scale from policy (hidden below a
/// streak of 3). Reduced motion: steady flame, no flicker. Off: hidden.
class StreakFlame extends StatelessWidget {
  const StreakFlame({
    super.key,
    required this.streak,
    required this.quality,
    this.size = 34,
    this.showLabel = true,
    this.arabic = true,
  });

  final int streak;
  final LifeQuality quality;
  final double size;
  final bool showLabel;
  final bool arabic;

  @override
  Widget build(BuildContext context) {
    final tier = juiceStreakFlameTier(streak);
    if (tier <= 0 || quality == LifeQuality.off) {
      return const SizedBox.shrink();
    }
    final flameSize = size * juiceStreakFlameScale(tier);
    return Semantics(
      label: arabic ? 'سلسلة $streak' : 'Streak $streak',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _Loop(
            active: juiceAnimates(quality),
            period: const Duration(milliseconds: 700),
            builder: (context, t) => RepaintBoundary(
              child: CustomPaint(
                painter: _FlamePainter(
                  t: juiceAnimates(quality) ? t : 0.25,
                  tier: tier,
                ),
                size: Size(flameSize * 0.78, flameSize),
              ),
            ),
          ),
          if (showLabel) ...<Widget>[
            const SizedBox(width: 4),
            Text(
              '$streak',
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                fontFamily: 'Tajawal',
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFFFF8A3D),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
