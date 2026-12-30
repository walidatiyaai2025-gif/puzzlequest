import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'worlds_models.dart';

/// Parallax layered backdrop, fully code-drawn (mountains, clouds, sun/moon,
/// stars, rain-lite). Layers drift at different fractions of [scrollOffset]
/// so scrolling the path feels like travelling through the world.
///
/// [drift] is a 0..1 looping phase for slow cloud/rain motion; pass 0 (or
/// stop the ticker) for reduced-motion — the scene stays complete, just still.
class JourneyBackground extends StatelessWidget {
  const JourneyBackground({
    super.key,
    required this.weather,
    this.scrollOffset = 0,
    this.drift = 0,
  });

  final JourneyWeather weather;
  final double scrollOffset;
  final double drift;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: JourneyBackgroundPainter(
        palette: JourneyPalette.of(weather),
        weather: weather,
        scrollOffset: scrollOffset,
        drift: drift,
      ),
      size: Size.infinite,
    );
  }
}

class JourneyBackgroundPainter extends CustomPainter {
  const JourneyBackgroundPainter({
    required this.palette,
    required this.weather,
    required this.scrollOffset,
    required this.drift,
  });

  final JourneyPalette palette;
  final JourneyWeather weather;
  final double scrollOffset;
  final double drift;

  @override
  void paint(Canvas canvas, Size size) {
    // Sky.
    final sky = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [palette.skyTop, palette.skyBottom],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sky);

    _celestial(canvas, size);
    if (weather == JourneyWeather.night) _stars(canvas, size);

    // Far mountains (slow parallax), then clouds, then near hills (faster).
    _mountainLayer(canvas, size,
        baseY: size.height * 0.62 + _parallax(0.12),
        peak: size.height * 0.30,
        color: palette.farMountain,
        seed: 7,
        snowCaps: weather != JourneyWeather.rain);
    _clouds(canvas, size);
    _mountainLayer(canvas, size,
        baseY: size.height * 0.86 + _parallax(0.30),
        peak: size.height * 0.24,
        color: palette.nearMountain,
        seed: 23,
        snowCaps: false);
    _ground(canvas, size);

    if (weather == JourneyWeather.rain) _rainLite(canvas, size);
  }

  /// Parallax shift, wrapped so endless scrolling never runs out of scenery.
  double _parallax(double factor) {
    final raw = (scrollOffset * factor) % 240;
    return raw - 120;
  }

  void _celestial(Canvas canvas, Size size) {
    final paint = Paint();
    switch (weather) {
      case JourneyWeather.day:
        final c = Offset(size.width * 0.82, size.height * 0.12);
        paint.color = const Color(0xFFFFE29A).withValues(alpha: 0.55);
        canvas.drawCircle(c, 52, paint);
        paint.color = const Color(0xFFFFD34D);
        canvas.drawCircle(c, 34, paint);
      case JourneyWeather.sunset:
        final c = Offset(size.width * 0.5, size.height * 0.34);
        paint.color = const Color(0xFFFF9E64).withValues(alpha: 0.5);
        canvas.drawCircle(c, 84, paint);
        paint.color = const Color(0xFFFFB347);
        canvas.drawCircle(c, 54, paint);
      case JourneyWeather.night:
        final c = Offset(size.width * 0.80, size.height * 0.12);
        paint.color = const Color(0xFFF7F4FF);
        canvas.drawCircle(c, 28, paint);
        paint.color = palette.skyTop;
        canvas.drawCircle(c + const Offset(12, -8), 24, paint);
      case JourneyWeather.rain:
        break; // overcast: no sun/moon, clouds carry the scene
    }
  }

  void _stars(Canvas canvas, Size size) {
    final rng = math.Random(41); // fixed seed: stable sky, no flicker churn
    final paint = Paint()..color = Colors.white;
    for (var i = 0; i < 90; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height * 0.55;
      final twinkle = 0.45 + 0.55 * ((math.sin(drift * math.pi * 2 + i) + 1) / 2);
      paint.color = Colors.white.withValues(alpha: 0.35 + 0.6 * twinkle);
      canvas.drawCircle(Offset(x, y), i % 7 == 0 ? 2.2 : 1.3, paint);
    }
  }

  void _mountainLayer(
    Canvas canvas,
    Size size, {
    required double baseY,
    required double peak,
    required Color color,
    required int seed,
    required bool snowCaps,
  }) {
    final rng = math.Random(seed);
    final path = Path()..moveTo(-40, size.height);
    final peaks = <Offset>[];
    var x = -40.0;
    var up = true;
    while (x < size.width + 40) {
      final step = 70 + rng.nextDouble() * 90;
      x += step;
      final y = up
          ? baseY - peak * (0.55 + rng.nextDouble() * 0.45)
          : baseY - peak * rng.nextDouble() * 0.18;
      path.lineTo(x, y);
      if (up) peaks.add(Offset(x, y));
      up = !up;
    }
    path
      ..lineTo(size.width + 40, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);

    if (snowCaps) {
      final snow = Paint()..color = Colors.white.withValues(alpha: 0.85);
      for (final p in peaks) {
        final cap = Path()
          ..moveTo(p.dx - 16, p.dy + 22)
          ..lineTo(p.dx, p.dy)
          ..lineTo(p.dx + 16, p.dy + 22)
          ..lineTo(p.dx + 6, p.dy + 15)
          ..lineTo(p.dx, p.dy + 21)
          ..lineTo(p.dx - 7, p.dy + 14)
          ..close();
        canvas.drawPath(cap, snow);
      }
    }
  }

  void _clouds(Canvas canvas, Size size) {
    final paint = Paint()..color = palette.cloud;
    final rng = math.Random(13);
    final shift = _parallax(0.20);
    for (var i = 0; i < 7; i++) {
      // Slow horizontal drift, wrapped across the width.
      final baseX = rng.nextDouble() * (size.width + 220) - 110;
      final x = ((baseX + drift * 60) % (size.width + 220)) - 110;
      final y = size.height * (0.08 + rng.nextDouble() * 0.34) + shift * 0.4;
      final s = 0.7 + rng.nextDouble() * 0.9;
      for (final (dx, dy, r) in const [
        (0.0, 0.0, 26.0),
        (26.0, 4.0, 20.0),
        (-26.0, 5.0, 19.0),
        (8.0, -12.0, 18.0),
      ]) {
        canvas.drawCircle(Offset(x + dx * s, y + dy * s), r * s, paint);
      }
    }
  }

  void _ground(Canvas canvas, Size size) {
    final paint = Paint()..color = palette.nearMountain.withValues(alpha: 0.92);
    final y = size.height * 0.94 + _parallax(0.45) * 0.3;
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, y)
      ..quadraticBezierTo(size.width * 0.3, y - 26, size.width * 0.55, y)
      ..quadraticBezierTo(size.width * 0.8, y + 18, size.width, y - 8)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  /// Rain-lite: short slanted streaks, low count, no splash particles —
  /// cheap enough for low-end devices and calm enough for kids.
  void _rainLite(Canvas canvas, Size size) {
    final rng = math.Random(97);
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.38)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 70; i++) {
      final x = rng.nextDouble() * size.width;
      final fall = (rng.nextDouble() + drift) % 1.0;
      final y = fall * size.height;
      canvas.drawLine(Offset(x, y), Offset(x - 4, y + 16), paint);
    }
  }

  @override
  bool shouldRepaint(JourneyBackgroundPainter old) =>
      old.weather != weather ||
      old.scrollOffset != scrollOffset ||
      old.drift != drift ||
      old.palette != palette;
}
