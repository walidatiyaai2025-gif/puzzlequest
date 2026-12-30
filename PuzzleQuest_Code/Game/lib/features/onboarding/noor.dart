import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/life_motion_policy.dart';
import '../../core/theme.dart';
import '../../widgets/guide_mascot.dart';
import '../../widgets/life_effects.dart';
import 'onboarding_policy.dart';

/// Upgraded Noor: eight expressions and an Arabic speech bubble.
///
/// The owl herself is the original wave-3 code-drawn [GuideMascot]
/// (no assets, no external characters). The four new expressions are
/// painted as original code-drawn accents over her base poses:
/// * excited — raised star burst + confetti dots;
/// * proud — gold laurel arcs + chest medal;
/// * curious — floating question mark (drawn strokes, no font);
/// * encouraging — a small heart + thumbs-up wing sparkle.
///
/// Reduced motion / low-end follow the existing [LifeQuality]
/// contract: still = one frozen composition and no ticker (the base
/// mascot already stops its ticker; accents are static then too).
class NoorAvatar extends StatelessWidget {
  const NoorAvatar({
    super.key,
    required this.expression,
    required this.quality,
    this.size = 96,
    this.semanticsLabel,
  });

  final NoorExpression expression;
  final LifeQuality quality;
  final double size;
  final String? semanticsLabel;

  /// Resolve quality the same way the guide overlay does: village-life
  /// off must not hide Noor (she has her own toggle), but reduced
  /// motion stills her and low-end mode thins her animation.
  static LifeQuality qualityOf(
    BuildContext context, {
    required bool reduceMotion,
    required bool lowEndMode,
  }) =>
      lifeQualityOf(
        context,
        lifeEffectsEnabled: true,
        reduceMotion: reduceMotion,
        lowEndMode: lowEndMode,
      );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          GuideMascot(
            expression: expression.base,
            quality: quality,
            size: size,
            semanticsLabel: semanticsLabel,
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: NoorAccentPainter(expression: expression),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Code-drawn accent layer for the new expressions. Static by design:
/// the base mascot provides bob/blink/flap, so accents never need a
/// second ticker and reduced-motion stays truly still.
class NoorAccentPainter extends CustomPainter {
  const NoorAccentPainter({required this.expression});

  final NoorExpression expression;

  static const _gold = Color(0xFFFFBB31);
  static const _teal = Color(0xFF2EC4B6);
  static const _pink = Color(0xFFF49AC1);
  static const _danger = Color(0xFFF76B87);

  Paint _fill(Color color) => Paint()
    ..color = color
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    switch (expression) {
      case NoorExpression.excited:
        _star(canvas, Offset(w * 0.10, h * 0.16), w * 0.10, _gold);
        _star(canvas, Offset(w * 0.92, h * 0.10), w * 0.08, _teal);
        _star(canvas, Offset(w * 0.86, h * 0.34), w * 0.06, _pink);
        for (final (x, y, c) in [
          (0.20, 0.04, _teal),
          (0.72, 0.02, _pink),
          (0.04, 0.42, _gold),
          (0.97, 0.52, _gold),
        ]) {
          canvas.drawCircle(Offset(w * x, h * y), w * 0.028, _fill(c));
        }
      case NoorExpression.proud:
        // Laurel arcs either side of the belly + a chest medal.
        final laurel = Paint()
          ..color = _gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.035
          ..strokeCap = StrokeCap.round;
        for (final side in const [-1.0, 1.0]) {
          canvas.drawArc(
            Rect.fromCenter(
              center: Offset(w / 2, h * 0.62),
              width: w * 0.78,
              height: h * 0.62,
            ),
            side < 0 ? math.pi * 0.62 : math.pi * 0.02,
            math.pi * 0.36,
            false,
            laurel,
          );
          for (var i = 0; i < 3; i++) {
            final angle = (side < 0 ? 0.72 : 0.28) * math.pi +
                side * i * 0.16 * math.pi * -1;
            final leaf = Offset(
              w / 2 + math.cos(angle) * w * 0.39,
              h * 0.62 + math.sin(angle) * h * 0.31,
            );
            canvas.save();
            canvas.translate(leaf.dx, leaf.dy);
            canvas.rotate(angle + math.pi / 2);
            canvas.drawOval(
              Rect.fromCenter(
                  center: Offset.zero, width: w * 0.05, height: h * 0.10),
              _fill(_gold),
            );
            canvas.restore();
          }
        }
        canvas.drawCircle(Offset(w / 2, h * 0.66), w * 0.085, _fill(_gold));
        _star(canvas, Offset(w / 2, h * 0.66), w * 0.05,
            const Color(0xFF4E3385));
      case NoorExpression.curious:
        _question(canvas, Offset(w * 0.84, h * 0.06), w * 0.16, _teal);
        canvas.drawCircle(Offset(w * 0.10, h * 0.12), w * 0.03,
            _fill(_gold.withValues(alpha: 0.8)));
      case NoorExpression.encouraging:
        _heart(canvas, Offset(w * 0.88, h * 0.18), w * 0.11, _danger);
        _star(canvas, Offset(w * 0.08, h * 0.24), w * 0.06, _gold);
      case NoorExpression.idle:
      case NoorExpression.happy:
      case NoorExpression.thinking:
      case NoorExpression.sleepy:
        break; // Base mascot accents already cover these.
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

  void _heart(Canvas canvas, Offset center, double s, Color color) {
    final path = Path()
      ..moveTo(center.dx, center.dy + s * 0.85)
      ..cubicTo(center.dx - s * 1.25, center.dy + s * 0.05,
          center.dx - s * 0.62, center.dy - s * 0.95, center.dx,
          center.dy - s * 0.28)
      ..cubicTo(center.dx + s * 0.62, center.dy - s * 0.95,
          center.dx + s * 1.25, center.dy + s * 0.05, center.dx,
          center.dy + s * 0.85)
      ..close();
    canvas.drawPath(path, _fill(color));
  }

  /// Drawn "?" strokes (arc + stem + dot) so no font is needed.
  void _question(Canvas canvas, Offset topLeft, double s, Color color) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.20
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromLTWH(topLeft.dx, topLeft.dy, s, s * 0.85),
      math.pi * 0.95,
      math.pi * 1.35,
      false,
      stroke,
    );
    final stemTop = Offset(topLeft.dx + s * 0.5, topLeft.dy + s * 0.42);
    canvas.drawLine(
        stemTop, Offset(stemTop.dx, topLeft.dy + s * 0.95), stroke);
    canvas.drawCircle(Offset(topLeft.dx + s * 0.5, topLeft.dy + s * 1.22),
        s * 0.11, _fill(color));
  }

  @override
  bool shouldRepaint(covariant NoorAccentPainter old) =>
      old.expression != expression;
}

/// Noor + speech bubble row, Arabic RTL by ambient directionality:
/// in Arabic Noor sits at the start (right) and the bubble tail points
/// back to her; English mirrors automatically via directional layout.
class NoorSpeechBubble extends StatelessWidget {
  const NoorSpeechBubble({
    super.key,
    required this.expression,
    required this.quality,
    required this.text,
    this.title,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
    this.dismissTooltip,
    this.avatarSize = 92,
    this.semanticsLabel,
  });

  final NoorExpression expression;
  final LifeQuality quality;
  final String text;
  final String? title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onDismiss;
  final String? dismissTooltip;
  final double avatarSize;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        NoorAvatar(
          expression: expression,
          quality: quality,
          size: avatarSize,
          semanticsLabel: semanticsLabel,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: CustomPaint(
            painter: _BubbleTailPainter(rtl: rtl),
            child: Container(
              margin: EdgeInsetsDirectional.only(
                  start: 8, bottom: avatarSize * 0.18),
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
              decoration: BoxDecoration(
                color: PQColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color: PQColors.gold.withValues(alpha: 0.55), width: 1.2),
                boxShadow: const [
                  BoxShadow(
                      color: Colors.black45,
                      blurRadius: 12,
                      offset: Offset(0, 4)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (title != null) ...[
                              Text(
                                title!,
                                style: const TextStyle(
                                  color: PQColors.gold,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                            ],
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                text,
                                style: const TextStyle(
                                  color: PQColors.white,
                                  fontSize: 14.5,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (onDismiss != null)
                        IconButton(
                          key: const ValueKey('noor-bubble-dismiss'),
                          tooltip: dismissTooltip,
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints.tightFor(
                              width: 36, height: 36),
                          padding: EdgeInsets.zero,
                          onPressed: onDismiss,
                          icon: const Icon(Icons.close_rounded,
                              size: 19, color: PQColors.muted),
                        ),
                    ],
                  ),
                  if (actionLabel != null && onAction != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        key: const ValueKey('noor-bubble-action'),
                        style: TextButton.styleFrom(
                          foregroundColor: PQColors.gold,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                        ),
                        onPressed: onAction,
                        child: Text(actionLabel!,
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Small tail triangle on the bubble's start edge, pointing at Noor.
class _BubbleTailPainter extends CustomPainter {
  const _BubbleTailPainter({required this.rtl});
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    // The bubble body is inset 8px from the start edge (see margin);
    // the tail bridges that gap at lower-third height.
    final y = size.height - 34;
    final path = Path();
    if (rtl) {
      // Bubble start edge is the right side; Noor is further right.
      path
        ..moveTo(size.width - 8, y)
        ..lineTo(size.width, y + 8)
        ..lineTo(size.width - 8, y + 16)
        ..close();
    } else {
      path
        ..moveTo(8, y)
        ..lineTo(0, y + 8)
        ..lineTo(8, y + 16)
        ..close();
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = PQColors.surface
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant _BubbleTailPainter old) => old.rtl != rtl;
}
