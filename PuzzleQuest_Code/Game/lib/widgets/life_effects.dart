import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/audio_service.dart';
import '../core/life_motion_policy.dart';

/// Wave-2 "life" widgets: drag parallax, touch tilt, an alive village
/// overlay (chimney smoke, birds, water shimmer, tiny walkers, time-of-day
/// tint), a star burst for row/section completion, dragged-piece lift and
/// placement haptic/sound feedback.
///
/// Everything here is original code-drawn art (CustomPainter) — no new
/// assets and no new dependencies. There is no sensor plugin in pubspec,
/// so parallax is drag-based by design, and there is no
/// visibility_detector plugin, so [LifeVisibilityGate] implements the
/// off-screen pause with TickerMode + scroll-position checks.
///
/// All effects are decorative only: they never block input (Listener /
/// IgnorePointer), never change layout size, and never touch scoring or
/// server state.

/// Resolve [LifeQuality] for a build context, folding in the OS
/// disable-animations flag alongside the in-app preferences.
LifeQuality lifeQualityOf(
  BuildContext context, {
  required bool lifeEffectsEnabled,
  required bool reduceMotion,
  required bool lowEndMode,
}) =>
    resolveLifeQuality(
      lifeEffectsEnabled: lifeEffectsEnabled,
      reduceMotion: reduceMotion,
      disableAnimations: MediaQuery.disableAnimationsOf(context),
      lowEndMode: lowEndMode,
    );

/// Pauses decorative animation when its subtree scrolls off-screen.
///
/// TickerMode already mutes tickers for offstage routes; this gate covers
/// the remaining case (scrolled out of a ListView/GridView) by checking
/// the render box against the screen on scroll and on metrics changes.
/// [onActiveChanged] fires post-frame, never during build.
class LifeVisibilityGate extends StatefulWidget {
  const LifeVisibilityGate({
    super.key,
    required this.builder,
    this.onActiveChanged,
  });

  final Widget Function(BuildContext context, bool active) builder;
  final ValueChanged<bool>? onActiveChanged;

  @override
  State<LifeVisibilityGate> createState() => _LifeVisibilityGateState();
}

class _LifeVisibilityGateState extends State<LifeVisibilityGate>
    with WidgetsBindingObserver {
  bool _onScreen = true;
  bool _checkScheduled = false;
  ScrollPosition? _position;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleCheck();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleCheck();
  }

  @override
  void didChangeMetrics() => _scheduleCheck();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _position?.removeListener(_scheduleCheck);
    super.dispose();
  }

  void _scheduleCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (mounted) _check();
    });
  }

  void _check() {
    // (Re)attach to the nearest scrollable; it may appear after first build.
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_scheduleCheck);
      _position = position;
      _position?.addListener(_scheduleCheck);
    }
    final render = context.findRenderObject();
    if (render is! RenderBox || !render.hasSize) return;
    final rect = render.localToGlobal(Offset.zero) & render.size;
    final screen = Offset.zero & MediaQuery.sizeOf(context);
    final visible = rect.overlaps(screen);
    if (visible != _onScreen) {
      setState(() => _onScreen = visible);
      widget.onActiveChanged?.call(visible);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Reading TickerMode here registers a dependency, so route-offstage
    // (which disables TickerMode) rebuilds the gate as inactive.
    final active = _onScreen && TickerMode.of(context);
    return widget.builder(context, active);
  }
}

/// One parallax layer; [depth] ~1 for the background, higher for nearer
/// foreground overlays.
class ParallaxLayer {
  const ParallaxLayer({required this.child, this.depth = 1});
  final Widget child;
  final double depth;
}

/// Drag-based parallax: while a pointer is down and moving, layers shift
/// by depth; on release they spring back. Uses a [Listener], so taps,
/// buttons and scrolling underneath keep working exactly as before, and
/// layer layout/hit areas only move by the same few pixels they paint.
class ParallaxLayers extends StatefulWidget {
  const ParallaxLayers({
    super.key,
    required this.layers,
    required this.quality,
    this.maxShift = 7,
  });

  final List<ParallaxLayer> layers;
  final LifeQuality quality;
  final double maxShift;

  @override
  State<ParallaxLayers> createState() => _ParallaxLayersState();
}

class _ParallaxLayersState extends State<ParallaxLayers>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spring = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 450))
    ..addListener(_onSpring);
  Offset _offset = Offset.zero;
  Offset _springFrom = Offset.zero;
  int? _pointer;

  void _onSpring() {
    if (!mounted) return;
    final t = Curves.easeOutCubic.transform(_spring.value);
    setState(() => _offset = Offset.lerp(_springFrom, Offset.zero, t)!);
  }

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  void _release(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    if (_offset == Offset.zero) return;
    _springFrom = _offset;
    _spring.forward(from: 0);
  }

  Widget _stack() => Stack(
        fit: StackFit.expand,
        children: [
          for (final layer in widget.layers)
            Positioned.fill(
              child: Transform.translate(
                offset: Offset(
                  _offset.dx * widget.maxShift * layer.depth,
                  _offset.dy * widget.maxShift * layer.depth * 0.6,
                ),
                // Grow only while displaced so edges never show a gap,
                // and the resting scene is pixel-identical to before.
                child: Transform.scale(
                  scale: 1 +
                      0.035 *
                          layer.depth *
                          _offset.distance.clamp(0.0, 1.0).toDouble(),
                  child: layer.child,
                ),
              ),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      // Unbounded parents cannot host an expand stack; fall back to the
      // background layer alone rather than crashing layout.
      if (!constraints.hasBoundedWidth || !constraints.hasBoundedHeight) {
        return widget.layers.first.child;
      }
      if (!widget.quality.pointerFeel) return _stack();
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          _pointer = event.pointer;
          _spring.stop();
        },
        onPointerMove: (event) {
          if (event.pointer != _pointer) return;
          final next = clampParallaxOffset(
            _offset.dx + event.delta.dx / 220,
            _offset.dy + event.delta.dy / 220,
          );
          setState(() => _offset = Offset(next.x, next.y));
        },
        onPointerUp: _release,
        onPointerCancel: _release,
        child: _stack(),
      );
    });
  }
}

/// Subtle 3D tilt following the touching finger, springing flat on
/// release. A [Listener] wrapper, so the card's own InkWell/semantics are
/// untouched.
class TiltCard extends StatefulWidget {
  const TiltCard({
    super.key,
    required this.child,
    required this.quality,
    this.maxTilt = 0.07,
  });

  final Widget child;
  final LifeQuality quality;

  /// Radians at the card edge (~4 degrees by default).
  final double maxTilt;

  @override
  State<TiltCard> createState() => _TiltCardState();
}

class _TiltCardState extends State<TiltCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spring = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 280))
    ..addListener(_onSpring);
  Offset _tilt = Offset.zero;
  Offset _springFrom = Offset.zero;
  int? _pointer;

  void _onSpring() {
    if (!mounted) return;
    final t = Curves.easeOutCubic.transform(_spring.value);
    setState(() => _tilt = Offset.lerp(_springFrom, Offset.zero, t)!);
  }

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  void _release(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    if (_tilt == Offset.zero) return;
    _springFrom = _tilt;
    _spring.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.quality.pointerFeel) return widget.child;
    return LayoutBuilder(builder: (context, constraints) {
      void track(PointerEvent event) {
        // Measure the painted box, not the constraints: cards inside a
        // ListView have unbounded height constraints but a real size.
        final render = this.context.findRenderObject();
        final size = render is RenderBox && render.hasSize
            ? render.size
            : constraints.biggest;
        if (!size.isFinite || size.isEmpty) return;
        final nx = ((event.localPosition.dx / size.width) * 2 - 1)
            .clamp(-1.0, 1.0)
            .toDouble();
        final ny = ((event.localPosition.dy / size.height) * 2 - 1)
            .clamp(-1.0, 1.0)
            .toDouble();
        setState(() => _tilt = Offset(nx, ny));
      }

      // Resting card is exactly identity (no perspective entry), so it
      // paints pixel-identical to the untilted card.
      final matrix = _tilt == Offset.zero
          ? Matrix4.identity()
          : (Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateX(-_tilt.dy * widget.maxTilt)
            ..rotateY(_tilt.dx * widget.maxTilt));
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          _pointer = event.pointer;
          _spring.stop();
          track(event);
        },
        onPointerMove: (event) {
          if (event.pointer == _pointer) track(event);
        },
        onPointerUp: _release,
        onPointerCancel: _release,
        child: Transform(
          transform: matrix,
          alignment: Alignment.center,
          child: widget.child,
        ),
      );
    });
  }
}

/// The village, alive: chimney smoke, passing birds, water shimmer, tiny
/// original walking characters and a time-of-day tint, all code-drawn.
///
/// Paint-only and [IgnorePointer]: restoration/building tap targets under
/// it are unaffected. In [LifeQuality.still] it paints one frozen frame;
/// in [LifeQuality.off] it paints nothing; off-screen it stops ticking.
class VillageAliveOverlay extends StatefulWidget {
  const VillageAliveOverlay({
    super.key,
    required this.quality,
    this.hour,
    this.showBirds = true,
    this.showWater = true,
    this.chimneyX = 0.72,
    this.chimneyY = 0.40,
    this.pathY = 0.88,
  });

  final LifeQuality quality;

  /// Local hour override (tests / previews); defaults to device time.
  final int? hour;
  final bool showBirds;
  final bool showWater;

  /// Chimney anchor as a fraction of the scene; walkers' path height too.
  final double chimneyX;
  final double chimneyY;
  final double pathY;

  @override
  State<VillageAliveOverlay> createState() => _VillageAliveOverlayState();
}

class _VillageAliveOverlayState extends State<VillageAliveOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
      vsync: this, duration: const Duration(seconds: 24));
  bool _gateActive = true;

  void _syncClock() {
    final shouldRun = widget.quality.animates && _gateActive;
    if (shouldRun && !_clock.isAnimating) {
      _clock.repeat();
    } else if (!shouldRun && _clock.isAnimating) {
      _clock.stop();
    }
  }

  @override
  void initState() {
    super.initState();
    _syncClock();
  }

  @override
  void didUpdateWidget(covariant VillageAliveOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.quality != widget.quality) _syncClock();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.quality == LifeQuality.off) return const SizedBox.shrink();
    final hour = widget.hour ?? DateTime.now().hour;
    return LifeVisibilityGate(
      onActiveChanged: (active) {
        _gateActive = active;
        _syncClock();
      },
      builder: (_, __) {
        // First frame: start/stop once the gate has reported. Doing this
        // in a post-frame callback keeps build() side-effect free.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _syncClock();
        });
        return IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: _VillageLifePainter(
                clock: _clock,
                animated: widget.quality.animates,
                quality: widget.quality,
                hour: hour,
                showBirds: widget.showBirds,
                showWater: widget.showWater,
                chimneyX: widget.chimneyX,
                chimneyY: widget.chimneyY,
                pathY: widget.pathY,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VillageLifePainter extends CustomPainter {
  _VillageLifePainter({
    required this.clock,
    required this.animated,
    required this.quality,
    required this.hour,
    required this.showBirds,
    required this.showWater,
    required this.chimneyX,
    required this.chimneyY,
    required this.pathY,
  }) : super(repaint: animated ? clock : null);

  final Animation<double> clock;
  final bool animated;
  final LifeQuality quality;
  final int hour;
  final bool showBirds;
  final bool showWater;
  final double chimneyX;
  final double chimneyY;
  final double pathY;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Frozen frame for reduced motion: a pleasant mid-scene moment.
    final t = animated ? clock.value : 0.35;
    _tint(canvas, size);
    _smoke(canvas, size, t);
    if (showBirds) _birds(canvas, size, t);
    if (showWater) _water(canvas, size, t);
    _walkers(canvas, size, t);
  }

  void _tint(Canvas canvas, Size size) {
    final tint = lifeTintForHour(hour);
    final color = Color.fromARGB(255, tint.red, tint.green, tint.blue);
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: tint.alpha),
            color.withValues(alpha: tint.alpha * 0.35),
          ],
        ).createShader(rect),
    );
  }

  void _smoke(Canvas canvas, Size size, double t) {
    final count = math.max(3, (7 * quality.particleBudget).round());
    final origin = Offset(chimneyX * size.width, chimneyY * size.height);
    for (var i = 0; i < count; i++) {
      final phase = (t * 3 + i / count) % 1.0;
      final drift = math.sin(phase * math.pi * 2 + i) * 6 + phase * 16;
      final center = Offset(
        origin.dx + drift,
        origin.dy - phase * size.height * 0.17,
      );
      final radius = 3.5 + phase * 13;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = const Color(0xFFF4F6FF)
              .withValues(alpha: (1 - phase) * 0.32),
      );
    }
  }

  void _birds(Canvas canvas, Size size, double t) {
    final count = quality == LifeQuality.lite ? 2 : 3;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF2B2350).withValues(alpha: 0.55);
    for (var i = 0; i < count; i++) {
      final progress = (t + i * 0.37) % 1.0;
      final x = -24 + progress * (size.width + 48);
      final y = size.height * (0.10 + 0.045 * i) +
          math.sin(progress * math.pi * 4 + i * 2) * 5;
      final flap = math.sin(t * math.pi * 36 + i * 1.7) * 3.5;
      final wing = 7.0 + i;
      canvas.drawPath(
        Path()
          ..moveTo(x - wing, y + flap)
          ..quadraticBezierTo(x - wing / 2, y - 3, x, y)
          ..quadraticBezierTo(x + wing / 2, y - 3, x + wing, y + flap),
        paint,
      );
    }
  }

  void _water(Canvas canvas, Size size, double t) {
    final count = math.max(4, (14 * quality.particleBudget).round());
    for (var i = 0; i < count; i++) {
      final row = i % 3;
      final y = size.height * (0.915 + row * 0.028);
      final baseX = ((i * 37) % 90) / 100 * size.width;
      final sway = math.sin(t * math.pi * 4 + i * 1.3) * 7;
      final length = 13.0 + (i % 4) * 6;
      final alpha = 0.10 + 0.10 * (0.5 + 0.5 * math.sin(t * math.pi * 6 + i));
      canvas.drawLine(
        Offset(baseX + sway, y),
        Offset(baseX + sway + length, y),
        Paint()
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFDFF6FF).withValues(alpha: alpha),
      );
    }
  }

  void _walkers(Canvas canvas, Size size, double t) {
    final count = quality == LifeQuality.lite ? 1 : 2;
    const coats = [Color(0xFF1F9E8E), Color(0xFFE86A5E)];
    final figure = (size.height * 0.05).clamp(14.0, 26.0).toDouble();
    for (var i = 0; i < count; i++) {
      final progress = (t * 0.5 + i * 0.5) % 1.0;
      final forward = i.isEven;
      final x = forward
          ? -16 + progress * (size.width + 32)
          : size.width + 16 - progress * (size.width + 32);
      final step = animated ? math.sin(t * math.pi * 48 + i * 2) : 0.4;
      final bob = animated ? -step.abs() * 1.6 : 0.0;
      final groundY = pathY * size.height + i * figure * 0.55;
      final hipY = groundY - figure * 0.42 + bob;
      // Shadow, legs, coat, head: a tiny original villager, code-drawn.
      canvas.drawOval(
        Rect.fromCenter(
            center: Offset(x, groundY + 2),
            width: figure * 0.7,
            height: figure * 0.16),
        Paint()..color = Colors.black.withValues(alpha: 0.18),
      );
      final legPaint = Paint()
        ..strokeWidth = figure * 0.11
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF3A2E5C);
      canvas.drawLine(Offset(x, hipY),
          Offset(x + step * figure * 0.22, groundY), legPaint);
      canvas.drawLine(Offset(x, hipY),
          Offset(x - step * figure * 0.22, groundY), legPaint);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(x, hipY - figure * 0.20),
              width: figure * 0.44,
              height: figure * 0.46),
          Radius.circular(figure * 0.16),
        ),
        Paint()..color = coats[i % coats.length],
      );
      canvas.drawCircle(
        Offset(x, hipY - figure * 0.58),
        figure * 0.17,
        Paint()..color = const Color(0xFFF2C49B),
      );
      canvas.drawArc(
        Rect.fromCircle(
            center: Offset(x, hipY - figure * 0.60), radius: figure * 0.18),
        math.pi,
        math.pi,
        true,
        Paint()..color = const Color(0xFF5B3A8E),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VillageLifePainter old) =>
      old.animated != animated ||
      old.quality != quality ||
      old.hour != hour ||
      old.showBirds != showBirds ||
      old.showWater != showWater ||
      old.chimneyX != chimneyX ||
      old.chimneyY != chimneyY ||
      old.pathY != pathY;
}

/// Gold star burst when a row/column (section) is completed. Increment
/// [trigger] to fire it; it paints nothing at rest and nothing at all
/// under reduced motion / life-off.
class StarBurst extends StatefulWidget {
  const StarBurst({
    super.key,
    required this.trigger,
    required this.quality,
    this.alignment = Alignment.center,
  });

  final int trigger;
  final LifeQuality quality;
  final Alignment alignment;

  @override
  State<StarBurst> createState() => _StarBurstState();
}

class _StarBurstState extends State<StarBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _burst = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 720));

  @override
  void didUpdateWidget(covariant StarBurst oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trigger != oldWidget.trigger && widget.quality.animates) {
      _burst.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _burst.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.quality.animates) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _StarBurstPainter(
            burst: _burst,
            alignment: widget.alignment,
            lite: widget.quality == LifeQuality.lite,
          ),
        ),
      ),
    );
  }
}

class _StarBurstPainter extends CustomPainter {
  _StarBurstPainter({
    required this.burst,
    required this.alignment,
    required this.lite,
  }) : super(repaint: burst);

  final Animation<double> burst;
  final Alignment alignment;
  final bool lite;

  Path _star(Offset center, double radius, double rotation) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? radius : radius * 0.45;
      final angle = rotation + i * math.pi / 5 - math.pi / 2;
      final point =
          center + Offset(math.cos(angle) * r, math.sin(angle) * r);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = burst.value;
    if (t <= 0 || t >= 1 || size.isEmpty) return;
    final center = alignment.alongSize(size);
    final eased = Curves.easeOutCubic.transform(t);
    final reach = math.min(size.width, size.height) * 0.30;
    final count = lite ? 8 : 14;
    // Expanding ring under the stars.
    canvas.drawCircle(
      center,
      reach * eased,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5 * (1 - t)
        ..color = const Color(0xFFFFC94D).withValues(alpha: (1 - t) * 0.7),
    );
    for (var i = 0; i < count; i++) {
      final angle = i * math.pi * 2 / count;
      final distance = reach * eased * (0.65 + (i % 3) * 0.20);
      final pos = center + Offset(math.cos(angle), math.sin(angle)) * distance;
      final radius = (5.0 + (i % 3) * 2.0) * (1 - t * 0.4);
      canvas.drawPath(
        _star(pos, radius, angle + t * 2.2),
        Paint()
          ..color = const Color(0xFFFFD54F).withValues(alpha: 1 - t),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StarBurstPainter old) =>
      old.alignment != alignment || old.lite != lite;
}

/// Lift for the dragged piece feedback: a soft shadow plus a slight
/// scale. The scale is a paint transform only — layout size (and thus
/// the drop offset gameplay computes from it) is unchanged.
class DraggedPieceLift extends StatelessWidget {
  const DraggedPieceLift({
    super.key,
    required this.child,
    required this.quality,
  });

  final Widget child;
  final LifeQuality quality;

  @override
  Widget build(BuildContext context) {
    if (quality == LifeQuality.off) return child;
    final scale = switch (quality) {
      LifeQuality.full => 1.07,
      LifeQuality.lite => 1.04,
      _ => 1.0, // still: shadow only, no motion/scale change
    };
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 6,
          right: 6,
          bottom: -7,
          height: 12,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.26),
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.32),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
          ),
        ),
        Transform.scale(scale: scale, child: child),
      ],
    );
  }
}

/// Placement feedback hook. Wave-3 audio wires the default sound to the
/// real bundled SFX via [PqAudio] (place-correct, or section-complete
/// when a row/column finishes); [PqAudio] itself falls back to the
/// [SystemSound] click when no native audio handler is available.
///
/// Injectable for tests; failures are swallowed so feedback can never
/// break a placement.
class PlacementFeedback {
  const PlacementFeedback({this.hapticLight, this.hapticMedium, this.sound});

  static const PlacementFeedback standard = PlacementFeedback();

  final Future<void> Function()? hapticLight;
  final Future<void> Function()? hapticMedium;
  final Future<void> Function()? sound;

  Future<void> correct({
    required bool hapticsEnabled,
    required bool soundEnabled,
    required bool sectionComplete,
  }) async {
    try {
      if (hapticsEnabled) {
        await (sectionComplete
            ? (hapticMedium ?? HapticFeedback.mediumImpact)()
            : (hapticLight ?? HapticFeedback.lightImpact)());
      }
      if (soundEnabled) {
        await (sound ??
            () => PqAudio.instance.playSfx(sectionComplete
                ? PqSfx.sectionComplete
                : PqSfx.placeCorrect))();
      }
    } catch (_) {
      // Decorative only: a missing haptic motor / sound route is fine.
    }
  }
}
