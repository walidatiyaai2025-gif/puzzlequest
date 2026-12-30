import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'accessibility.dart';

/// Draws one [PqPieceMarker] shape, filled with [color]. Used by the
/// settings legend today; gameplay can stamp the same painter on pieces
/// when `puzzlequest.colorblind_markers` is on (docs/27 hook).
class PqPieceMarkerView extends StatelessWidget {
  const PqPieceMarkerView({
    super.key,
    required this.marker,
    required this.color,
    this.size = 22,
    this.semanticLabel,
  });

  final PqPieceMarker marker;
  final Color color;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final view = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _MarkerPainter(marker, color)),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: view);
    return Semantics(label: semanticLabel, child: view);
  }
}

class _MarkerPainter extends CustomPainter {
  const _MarkerPainter(this.marker, this.color);
  final PqPieceMarker marker;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final rect = Offset.zero & size;
    final center = rect.center;
    final r = size.shortestSide / 2;
    Path polygon(int sides, {double rotation = -math.pi / 2}) {
      final path = Path();
      for (var i = 0; i < sides; i++) {
        final angle = rotation + i * 2 * math.pi / sides;
        final point = center + Offset(math.cos(angle), math.sin(angle)) * r;
        i == 0 ? path.moveTo(point.dx, point.dy) : path.lineTo(point.dx, point.dy);
      }
      return path..close();
    }

    switch (marker) {
      case PqPieceMarker.circle:
        canvas.drawCircle(center, r, paint);
      case PqPieceMarker.triangle:
        canvas.drawPath(polygon(3), paint);
      case PqPieceMarker.square:
        canvas.drawRect(rect.deflate(r * 0.18), paint);
      case PqPieceMarker.diamond:
        canvas.drawPath(polygon(4), paint);
      case PqPieceMarker.hexagon:
        canvas.drawPath(polygon(6, rotation: 0), paint);
      case PqPieceMarker.cross:
        final t = r * 0.42;
        canvas.drawRect(
            Rect.fromCenter(center: center, width: t * 2, height: r * 2),
            paint);
        canvas.drawRect(
            Rect.fromCenter(center: center, width: r * 2, height: t * 2),
            paint);
      case PqPieceMarker.star:
        final path = Path();
        for (var i = 0; i < 10; i++) {
          final angle = -math.pi / 2 + i * math.pi / 5;
          final radius = i.isEven ? r : r * 0.45;
          final point =
              center + Offset(math.cos(angle), math.sin(angle)) * radius;
          i == 0
              ? path.moveTo(point.dx, point.dy)
              : path.lineTo(point.dx, point.dy);
        }
        canvas.drawPath(path..close(), paint);
      case PqPieceMarker.heart:
        final path = Path()
          ..moveTo(center.dx, center.dy + r * 0.85)
          ..cubicTo(center.dx - r * 1.25, center.dy + r * 0.05,
              center.dx - r * 0.62, center.dy - r, center.dx,
              center.dy - r * 0.35)
          ..cubicTo(center.dx + r * 0.62, center.dy - r,
              center.dx + r * 1.25, center.dy + r * 0.05, center.dx,
              center.dy + r * 0.85)
          ..close();
        canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_MarkerPainter old) =>
      old.marker != marker || old.color != color;
}

/// Legend pairing each piece color swatch with its marker shape + name,
/// shown under the colorblind toggle so players learn the mapping.
class PqMarkerLegend extends StatelessWidget {
  const PqMarkerLegend({super.key, required this.arabic, this.highContrast = false});

  final bool arabic;
  final bool highContrast;

  @override
  Widget build(BuildContext context) {
    final entries = pqMarkerLegend();
    return Wrap(
      spacing: PQSpace.x3,
      runSpacing: PQSpace.x2,
      children: [
        for (final entry in entries)
          Semantics(
            label: arabic ? entry.marker.labelAr() : entry.marker.labelEn(),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: pqLegendSwatches[entry.slot],
                    borderRadius: BorderRadius.circular(PQRadii.small),
                    border: highContrast
                        ? Border.all(color: PQColors.white, width: 2)
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: PqPieceMarkerView(
                    marker: entry.marker,
                    color: pqBestForeground(pqLegendSwatches[entry.slot]),
                    size: 16,
                  ),
                ),
                const SizedBox(width: PQSpace.x1),
                Text(
                  arabic ? entry.marker.labelAr() : entry.marker.labelEn(),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Live preview sentence rendered at the chosen font scale, so the
/// slider's effect is visible before leaving settings.
class PqFontScalePreview extends StatelessWidget {
  const PqFontScalePreview({
    super.key,
    required this.arabic,
    required this.fontScale,
  });

  final bool arabic;
  final double fontScale;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.bodyLarge;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(PQSpace.x3),
      decoration: BoxDecoration(
        color: PQColors.background.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(PQRadii.input),
      ),
      child: Text(
        arabic
            ? 'أهلًا بك في قرية الألغاز! أكمل القطعة التالية.'
            : 'Welcome to Puzzle Village! Place the next piece.',
        textAlign: TextAlign.center,
        style: base?.copyWith(
          fontSize: (base.fontSize ?? 16) * fontScale,
        ),
      ),
    );
  }
}
