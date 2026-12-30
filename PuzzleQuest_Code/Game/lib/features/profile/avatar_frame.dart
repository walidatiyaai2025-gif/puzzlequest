import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'profile_models.dart';
import 'profile_theme.dart';

/// Player avatar with a fully code-drawn frame and an outer level ring.
///
/// No image assets are required: when [image] is null the player's initials
/// are drawn over a gradient disc. The level ring arc shows [levelProgress]
/// (0..1) and a chip at the bottom carries the level number.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.initials,
    this.image,
    this.frame = AvatarFrameStyle.classicGold,
    this.level,
    this.levelProgress = 0,
    this.size = 116,
    this.showLevelChip = true,
  });

  final String initials;
  final ImageProvider<Object>? image;
  final AvatarFrameStyle frame;

  /// When null, the level ring and chip are hidden (e.g. in the picker).
  final int? level;
  final double levelProgress;
  final double size;
  final bool showLevelChip;

  @override
  Widget build(BuildContext context) {
    final fraction = levelProgress.isNaN
        ? 0.0
        : levelProgress.clamp(0.0, 1.0).toDouble();
    return Semantics(
      label: level == null ? 'الصورة الشخصية' : 'الصورة الشخصية، المستوى $level',
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // Avatar disc (image or initials).
            Container(
              width: size * 0.78,
              height: size * 0.78,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: image == null
                    ? const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [ProfilePalette.purple, ProfilePalette.primary],
                      )
                    : null,
                image: image == null
                    ? null
                    : DecorationImage(image: image!, fit: BoxFit.cover),
                border: Border.all(color: ProfilePalette.background, width: 2),
              ),
              alignment: Alignment.center,
              child: image == null
                  ? Text(
                      initials,
                      style: TextStyle(
                        color: ProfilePalette.white,
                        fontSize: size * 0.30,
                        fontWeight: FontWeight.w900,
                      ),
                    )
                  : null,
            ),
            // Frame + level ring, painted in code.
            CustomPaint(
              size: Size.square(size),
              painter: AvatarFramePainter(
                style: frame,
                levelFraction: level == null ? null : fraction,
              ),
            ),
            if (level != null && showLevelChip)
              Positioned(
                bottom: -size * 0.02,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: size * 0.10,
                    vertical: size * 0.025,
                  ),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFFE29A), ProfilePalette.gold],
                    ),
                    borderRadius: BorderRadius.circular(size * 0.14),
                    border: Border.all(
                      color: ProfilePalette.background,
                      width: 2,
                    ),
                  ),
                  child: Text(
                    'مستوى $level',
                    style: TextStyle(
                      color: const Color(0xFF4A2E00),
                      fontSize: math.max(10, size * 0.115),
                      fontWeight: FontWeight.w900,
                      height: 1,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Paints one [AvatarFrameStyle] plus the optional level-progress ring.
///
/// Geometry: the avatar disc occupies the inner 78% of the square. The frame
/// ring sits at ~86% diameter; the level ring (when present) is the outermost
/// arc at ~97% diameter, starting at the top and sweeping clockwise.
class AvatarFramePainter extends CustomPainter {
  const AvatarFramePainter({required this.style, this.levelFraction});

  final AvatarFrameStyle style;

  /// Null hides the level ring entirely.
  final double? levelFraction;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final unit = size.shortestSide;
    final frameRadius = unit * 0.43;
    final frameWidth = unit * 0.055;

    if (levelFraction != null) {
      _paintLevelRing(canvas, center, unit * 0.485, unit * 0.028);
    }
    if (style == AvatarFrameStyle.none) return;

    if (style == AvatarFrameStyle.neonGlow) {
      final glow = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = frameWidth * 2.4
        ..color = const Color(0xFF3FA9F5).withValues(alpha: 0.45)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, unit * 0.03);
      canvas.drawCircle(center, frameRadius, glow);
    }

    final ringRect = Rect.fromCircle(center: center, radius: frameRadius);
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = frameWidth
      ..shader = SweepGradient(
        colors: ProfilePalette.frameGradient(style),
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(ringRect);
    canvas.drawCircle(center, frameRadius, ringPaint);

    switch (style) {
      case AvatarFrameStyle.royalCrown:
        _paintCrown(canvas, center, frameRadius, unit);
        _paintGems(canvas, center, frameRadius, unit);
      case AvatarFrameStyle.laurel:
        _paintLaurel(canvas, center, frameRadius, unit);
      case AvatarFrameStyle.classicGold:
        _paintGems(canvas, center, frameRadius, unit, count: 4);
      case AvatarFrameStyle.neonGlow:
      case AvatarFrameStyle.rainbow:
      case AvatarFrameStyle.none:
        break;
    }
  }

  void _paintLevelRing(
    Canvas canvas,
    Offset center,
    double radius,
    double width,
  ) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..color = ProfilePalette.white.withValues(alpha: 0.18);
    canvas.drawCircle(center, radius, track);
    final fraction = (levelFraction ?? 0).clamp(0.0, 1.0).toDouble();
    if (fraction <= 0) return;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        colors: [ProfilePalette.success, ProfilePalette.gold],
        transform: GradientRotation(-math.pi / 2),
      ).createShader(rect);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * fraction, false, arc);
  }

  /// Small crown sitting on top of the ring (royal frame).
  void _paintCrown(Canvas canvas, Offset center, double radius, double unit) {
    final w = unit * 0.34;
    final h = unit * 0.20;
    final baseY = center.dy - radius + unit * 0.015;
    final left = center.dx - w / 2;
    final path = Path()
      ..moveTo(left, baseY)
      ..lineTo(left, baseY - h * 0.72)
      ..lineTo(left + w * 0.25, baseY - h * 0.38)
      ..lineTo(center.dx, baseY - h)
      ..lineTo(left + w * 0.75, baseY - h * 0.38)
      ..lineTo(left + w, baseY - h * 0.72)
      ..lineTo(left + w, baseY)
      ..close();
    final fill = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFE29A), ProfilePalette.gold],
      ).createShader(Rect.fromLTWH(left, baseY - h, w, h));
    canvas.drawPath(path, fill);
    final jewel = Paint()..color = ProfilePalette.primary;
    canvas.drawCircle(
      Offset(center.dx, baseY - h * 0.30),
      unit * 0.028,
      jewel,
    );
    final tip = Paint()..color = const Color(0xFFFFE29A);
    for (final dx in [-w / 2, 0.0, w / 2]) {
      final tipY = dx == 0 ? baseY - h : baseY - h * 0.72;
      canvas.drawCircle(Offset(center.dx + dx, tipY), unit * 0.024, tip);
    }
  }

  /// Gem studs spaced around the ring.
  void _paintGems(
    Canvas canvas,
    Offset center,
    double radius,
    double unit, {
    int count = 8,
  }) {
    final gem = Paint()..color = ProfilePalette.white;
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = unit * 0.008
      ..color = const Color(0xFFB97A12);
    for (var i = 0; i < count; i++) {
      final angle = -math.pi / 2 + (math.pi * 2 * i / count);
      final pos = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      canvas.drawCircle(pos, unit * 0.022, gem);
      canvas.drawCircle(pos, unit * 0.022, outline);
    }
  }

  /// Two laurel branches sweeping up from the bottom of the ring.
  void _paintLaurel(Canvas canvas, Offset center, double radius, double unit) {
    final leaf = Paint()..color = const Color(0xFF39D45E);
    final leafLight = Paint()..color = const Color(0xFFB8F59A);
    const leavesPerSide = 7;
    for (final side in [-1, 1]) {
      for (var i = 0; i < leavesPerSide; i++) {
        final t = i / (leavesPerSide - 1);
        // From bottom centre (90°) up each side toward ~200°/340°.
        final angle = math.pi / 2 + side * (0.25 + t * 1.55);
        final pos =
            center + Offset(math.cos(angle), math.sin(angle)) * (radius * 1.02);
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(angle + side * 0.7);
        final leafRect = Rect.fromCenter(
          center: Offset.zero,
          width: unit * 0.045,
          height: unit * 0.11,
        );
        canvas.drawOval(leafRect, i.isEven ? leaf : leafLight);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(AvatarFramePainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.levelFraction != levelFraction;
}
