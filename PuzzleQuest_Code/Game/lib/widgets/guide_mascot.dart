import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/guide_policy.dart';
import '../core/life_motion_policy.dart';
import 'life_effects.dart';

/// "Noor" (نور) — PuzzleQuest's original guide owl.
///
/// The art is 100% code-drawn with [CustomPainter]: no image assets, no
/// external or copyrighted characters. Four expressions (idle, happy /
/// celebrate, thinking / hint, sleepy) share one body with different
/// eyes, beak, wings and accents.
///
/// Motion follows the wave-2 [LifeQuality] contract:
/// * full — gentle bob, blinking, wing flap + sparkles when happy;
/// * lite (low-end mode) — slower, smaller bob, no sparkles;
/// * still (reduced motion / OS disable-animations) — one frozen pose,
///   no running ticker;
/// * off — treated as still here: the guide has its own settings toggle,
///   so turning village life effects off must not hide or freeze Noor
///   beyond the reduced-motion rule. Callers resolve quality with
///   `lifeEffectsEnabled: true` for the guide.
///
/// Performance guardrails: the painter is a handful of paths in a
/// [RepaintBoundary]; animation pauses when scrolled/route-offstage via
/// [LifeVisibilityGate] + TickerMode, and when the app is backgrounded.
class GuideMascot extends StatefulWidget {
  const GuideMascot({
    super.key,
    required this.expression,
    required this.quality,
    this.size = 72,
    this.semanticsLabel,
  });

  final GuideExpression expression;
  final LifeQuality quality;
  final double size;
  final String? semanticsLabel;

  @override
  State<GuideMascot> createState() => _GuideMascotState();
}

class _GuideMascotState extends State<GuideMascot>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _period,
  );
  bool _onScreen = true;
  bool _foreground = true;

  Duration get _period => widget.quality == LifeQuality.lite
      ? const Duration(milliseconds: 4600)
      : const Duration(milliseconds: 2800);

  bool get _animates =>
      widget.quality.animates && _onScreen && _foreground;

  void _syncTicker() {
    _controller.duration = _period;
    if (_animates) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant GuideMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.quality != widget.quality) _syncTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncTicker();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LifeVisibilityGate(
      onActiveChanged: (active) {
        if (active != _onScreen) {
          _onScreen = active;
          _syncTicker();
        }
      },
      builder: (context, active) {
        // Route-offstage also mutes via TickerMode; fold it in so a
        // covered guide never keeps a ticker alive.
        if (active != _onScreen) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && active != _onScreen) {
              _onScreen = active;
              _syncTicker();
            }
          });
        }
        return Semantics(
          image: true,
          label: widget.semanticsLabel,
          child: RepaintBoundary(
            child: SizedBox(
              width: widget.size,
              height: widget.size,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => CustomPaint(
                  painter: GuideOwlPainter(
                    expression: widget.expression,
                    // Still/off: a fixed, pleasant pose (phase .25).
                    phase: widget.quality.animates ? _controller.value : 0.25,
                    lite: widget.quality == LifeQuality.lite,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Paints Noor in a square box. All geometry is proportional so any
/// [GuideMascot.size] renders the same character.
class GuideOwlPainter extends CustomPainter {
  const GuideOwlPainter({
    required this.expression,
    required this.phase,
    this.lite = false,
  });

  final GuideExpression expression;

  /// Animation phase 0..1 (one bob/blink cycle).
  final double phase;
  final bool lite;

  // Original palette, harmonised with the game's purple/gold theme.
  static const _body = Color(0xFF6C4AB0);
  static const _bodyDark = Color(0xFF4E3385);
  static const _belly = Color(0xFFF3E9D2);
  static const _face = Color(0xFFFFF6E3);
  static const _gold = Color(0xFFFFBB31);
  static const _teal = Color(0xFF2EC4B6);
  static const _ink = Color(0xFF241543);
  static const _cheek = Color(0xFFF49AC1);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bobAmp = (lite ? 0.012 : 0.025) * h;
    final bob = expression == GuideExpression.sleepy
        ? math.sin(phase * math.pi * 2) * bobAmp * 0.4
        : -math.sin(phase * math.pi * 2).abs() * bobAmp;
    final cx = w / 2;
    final cy = h * 0.54 + bob;
    final bodyW = w * 0.62;
    final bodyH = h * 0.68;

    _shadow(canvas, cx, h * 0.94, bodyW * (0.42 - bob / h));
    _wings(canvas, cx, cy, bodyW, bodyH);
    _bodyShape(canvas, cx, cy, bodyW, bodyH);
    _bellyShape(canvas, cx, cy, bodyW, bodyH);
    _earTufts(canvas, cx, cy, bodyW, bodyH);
    _faceDisc(canvas, cx, cy, bodyW, bodyH);
    _eyes(canvas, cx, cy, bodyW, bodyH);
    _beak(canvas, cx, cy, bodyW, bodyH);
    _cheeks(canvas, cx, cy, bodyW, bodyH);
    _feet(canvas, cx, cy, bodyW, bodyH);
    _accents(canvas, cx, cy, bodyW, bodyH);
  }

  Paint _fill(Color color) => Paint()
    ..color = color
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  void _shadow(Canvas canvas, double cx, double y, double rx) {
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, y), width: rx * 2, height: rx * 0.32),
      _fill(const Color(0x33000000)),
    );
  }

  /// Wings: raised and flapping when happy, one lifted to the beak when
  /// thinking, tucked when idle/sleepy.
  void _wings(Canvas canvas, double cx, double cy, double bw, double bh) {
    final flap = math.sin(phase * math.pi * 4) * 0.18;
    for (final side in const [-1.0, 1.0]) {
      final raised = expression == GuideExpression.happy ||
          (expression == GuideExpression.thinking && side > 0);
      final angle = raised
          ? side * (-0.9 - (expression == GuideExpression.happy ? flap : 0.0))
          : side * 0.35;
      canvas.save();
      canvas.translate(cx + side * bw * 0.42, cy - bh * 0.08);
      canvas.rotate(angle);
      final wing = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(
            side * bw * 0.34, bh * 0.06, side * bw * 0.30, bh * 0.34)
        ..quadraticBezierTo(side * bw * 0.10, bh * 0.30, 0, bh * 0.16)
        ..close();
      canvas.drawPath(wing, _fill(_bodyDark));
      canvas.restore();
    }
  }

  void _bodyShape(Canvas canvas, double cx, double cy, double bw, double bh) {
    final rect = Rect.fromCenter(
        center: Offset(cx, cy), width: bw, height: bh);
    canvas.drawOval(rect, _fill(_body));
    // Soft top light so the flat shapes still read as a character.
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(cx - bw * 0.14, cy - bh * 0.22),
          width: bw * 0.55,
          height: bh * 0.42),
      _fill(const Color(0x22FFFFFF)),
    );
  }

  void _bellyShape(Canvas canvas, double cx, double cy, double bw, double bh) {
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(cx, cy + bh * 0.20),
          width: bw * 0.58,
          height: bh * 0.52),
      _fill(_belly),
    );
    // Three little scallop feathers on the belly.
    final scallop = Paint()
      ..color = _body.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = bw * 0.022
      ..strokeCap = StrokeCap.round;
    for (var row = 0; row < 2; row++) {
      for (var col = -1; col <= 1; col++) {
        final x = cx + col * bw * 0.16;
        final y = cy + bh * (0.16 + row * 0.13);
        canvas.drawArc(
          Rect.fromCenter(
              center: Offset(x, y), width: bw * 0.15, height: bw * 0.11),
          0.15 * math.pi,
          0.7 * math.pi,
          false,
          scallop,
        );
      }
    }
  }

  void _earTufts(Canvas canvas, double cx, double cy, double bw, double bh) {
    for (final side in const [-1.0, 1.0]) {
      final droop = expression == GuideExpression.sleepy ? bh * 0.05 : 0.0;
      final tuft = Path()
        ..moveTo(cx + side * bw * 0.30, cy - bh * 0.38)
        ..quadraticBezierTo(cx + side * bw * 0.52, cy - bh * 0.58 + droop,
            cx + side * bw * 0.46, cy - bh * 0.34)
        ..quadraticBezierTo(
            cx + side * bw * 0.38, cy - bh * 0.30, cx + side * bw * 0.30, cy - bh * 0.38)
        ..close();
      canvas.drawPath(tuft, _fill(_bodyDark));
    }
    // Gold star pin on the left tuft — Noor's signature.
    _star(canvas, Offset(cx - bw * 0.40, cy - bh * 0.44), bw * 0.075, _gold);
  }

  void _faceDisc(Canvas canvas, double cx, double cy, double bw, double bh) {
    // Heart-ish double disc: two overlapping circles over the upper body.
    for (final side in const [-1.0, 1.0]) {
      canvas.drawCircle(
        Offset(cx + side * bw * 0.17, cy - bh * 0.20),
        bw * 0.235,
        _fill(_face),
      );
    }
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(cx, cy - bh * 0.10),
          width: bw * 0.52,
          height: bh * 0.30),
      _fill(_face),
    );
  }

  void _eyes(Canvas canvas, double cx, double cy, double bw, double bh) {
    final eyeY = cy - bh * 0.20;
    final eyeDx = bw * 0.17;
    final r = bw * 0.085;
    final stroke = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = bw * 0.035
      ..strokeCap = StrokeCap.round;

    switch (expression) {
      case GuideExpression.happy:
        // Closed happy arcs (^^).
        for (final side in const [-1.0, 1.0]) {
          canvas.drawArc(
            Rect.fromCenter(
                center: Offset(cx + side * eyeDx, eyeY + r * 0.4),
                width: r * 2.1,
                height: r * 1.7),
            math.pi * 1.08,
            math.pi * 0.84,
            false,
            stroke,
          );
        }
      case GuideExpression.sleepy:
        // Closed sleepy arcs, curving the other way.
        for (final side in const [-1.0, 1.0]) {
          canvas.drawArc(
            Rect.fromCenter(
                center: Offset(cx + side * eyeDx, eyeY - r * 0.3),
                width: r * 2.0,
                height: r * 1.5),
            math.pi * 0.12,
            math.pi * 0.76,
            false,
            stroke,
          );
        }
      case GuideExpression.idle:
      case GuideExpression.thinking:
        // Blink near the end of each cycle (idle only).
        final blinking =
            expression == GuideExpression.idle && phase > 0.92;
        // Thinking eyes glance up toward the thought dots.
        final look = expression == GuideExpression.thinking
            ? Offset(bw * 0.028, -bh * 0.022)
            : Offset.zero;
        for (final side in const [-1.0, 1.0]) {
          final center = Offset(cx + side * eyeDx, eyeY);
          if (blinking) {
            canvas.drawLine(center - Offset(r, 0), center + Offset(r, 0), stroke);
          } else {
            canvas.drawCircle(center + look, r, _fill(_ink));
            canvas.drawCircle(
                center + look + Offset(-r * 0.32, -r * 0.32), r * 0.34,
                _fill(Colors.white));
          }
        }
        if (expression == GuideExpression.thinking) {
          // One raised brow.
          canvas.drawArc(
            Rect.fromCenter(
                center: Offset(cx + eyeDx, eyeY - r * 1.15),
                width: r * 2.2,
                height: r * 1.4),
            math.pi * 1.15,
            math.pi * 0.7,
            false,
            stroke..strokeWidth = bw * 0.028,
          );
        }
    }
  }

  void _beak(Canvas canvas, double cx, double cy, double bw, double bh) {
    final y = cy - bh * 0.085;
    final open = expression == GuideExpression.happy;
    final beak = Path()
      ..moveTo(cx - bw * 0.075, y)
      ..quadraticBezierTo(cx, y - bh * 0.035, cx + bw * 0.075, y)
      ..quadraticBezierTo(
          cx, y + bh * (open ? 0.105 : 0.075), cx - bw * 0.075, y)
      ..close();
    canvas.drawPath(beak, _fill(_gold));
    if (open) {
      canvas.drawOval(
        Rect.fromCenter(
            center: Offset(cx, y + bh * 0.045),
            width: bw * 0.075,
            height: bh * 0.045),
        _fill(const Color(0xFFB5446E)),
      );
    }
  }

  void _cheeks(Canvas canvas, double cx, double cy, double bw, double bh) {
    final alpha = expression == GuideExpression.happy ? 0.75 : 0.45;
    for (final side in const [-1.0, 1.0]) {
      canvas.drawOval(
        Rect.fromCenter(
            center: Offset(cx + side * bw * 0.30, cy - bh * 0.055),
            width: bw * 0.15,
            height: bh * 0.07),
        _fill(_cheek.withValues(alpha: alpha)),
      );
    }
  }

  void _feet(Canvas canvas, double cx, double cy, double bw, double bh) {
    for (final side in const [-1.0, 1.0]) {
      canvas.drawOval(
        Rect.fromCenter(
            center: Offset(cx + side * bw * 0.17, cy + bh * 0.50),
            width: bw * 0.20,
            height: bh * 0.055),
        _fill(_gold),
      );
    }
  }

  /// Expression accents: sparkles (happy, full quality only), thought
  /// dots (thinking), a crescent + drifting "z" strokes (sleepy).
  void _accents(Canvas canvas, double cx, double cy, double bw, double bh) {
    switch (expression) {
      case GuideExpression.happy:
        if (lite) return;
        final twinkle = 0.7 + 0.3 * math.sin(phase * math.pi * 4);
        _star(canvas, Offset(cx - bw * 0.58, cy - bh * 0.34),
            bw * 0.09 * twinkle, _gold);
        _star(canvas, Offset(cx + bw * 0.58, cy - bh * 0.22),
            bw * 0.07 * (1.4 - twinkle), _teal);
        _star(canvas, Offset(cx + bw * 0.50, cy - bh * 0.48),
            bw * 0.055 * twinkle, _cheek);
      case GuideExpression.thinking:
        final rise = (phase % 0.5) * 2; // two thought cycles per period
        for (var i = 0; i < 3; i++) {
          final t = (rise + i / 3) % 1.0;
          canvas.drawCircle(
            Offset(cx + bw * (0.42 + i * 0.13),
                cy - bh * (0.34 + i * 0.13) - t * bh * 0.03),
            bw * (0.028 + i * 0.016),
            _fill(_teal.withValues(alpha: 0.55 + 0.45 * (1 - t))),
          );
        }
      case GuideExpression.sleepy:
        // Crescent moon.
        final moonC = Offset(cx + bw * 0.56, cy - bh * 0.46);
        // Cut the crescent with clear blending so it works on any
        // background instead of assuming a dark scene behind Noor.
        canvas.saveLayer(
            Rect.fromCircle(center: moonC, radius: bw * 0.16), Paint());
        canvas.drawCircle(moonC, bw * 0.11, _fill(_gold));
        canvas.drawCircle(
            moonC + Offset(bw * 0.055, -bw * 0.03), bw * 0.095,
            Paint()..blendMode = BlendMode.clear);
        canvas.restore();
        // Two drifting z strokes (drawn, not text, so no font needed).
        final drift = math.sin(phase * math.pi * 2) * bh * 0.015;
        _zed(canvas, Offset(cx + bw * 0.40, cy - bh * 0.30 + drift), bw * 0.07);
        _zed(canvas, Offset(cx + bw * 0.52, cy - bh * 0.18 - drift), bw * 0.05);
      case GuideExpression.idle:
        break;
    }
  }

  void _star(Canvas canvas, Offset center, double r, Color color) {
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final radius = i.isEven ? r : r * 0.42;
      final angle = -math.pi / 2 + i * math.pi / 4;
      final point =
          center + Offset(math.cos(angle) * radius, math.sin(angle) * radius);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    canvas.drawPath(path, _fill(color));
  }

  void _zed(Canvas canvas, Offset topLeft, double s) {
    final paint = Paint()
      ..color = _teal.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.22
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(topLeft.dx, topLeft.dy)
      ..lineTo(topLeft.dx + s, topLeft.dy)
      ..lineTo(topLeft.dx, topLeft.dy + s)
      ..lineTo(topLeft.dx + s, topLeft.dy + s);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant GuideOwlPainter old) =>
      old.expression != expression || old.phase != phase || old.lite != lite;
}
