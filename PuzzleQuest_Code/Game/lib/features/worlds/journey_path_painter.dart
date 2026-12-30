import 'package:flutter/material.dart';

import 'worlds_models.dart';

/// Winding bezier path connecting node centers.
///
/// Completed/current segments are a thick golden ribbon with a soft glow and
/// stepping-stone dots; segments into locked nodes are dashed and muted so
/// progress reads at a glance. Segment state = state of its *destination*
/// node (you have travelled a segment once you can stand on its far end).
class JourneyPathPainter extends CustomPainter {
  const JourneyPathPainter({
    required this.centers,
    required this.nodes,
    required this.palette,
    required this.layout,
  });

  final List<Offset> centers;
  final List<JourneyNodeData> nodes;
  final JourneyPalette palette;
  final JourneyPathLayout layout;

  @override
  void paint(Canvas canvas, Size size) {
    if (centers.length < 2) return;
    for (var i = 0; i < centers.length - 1; i++) {
      final from = centers[i];
      final to = centers[i + 1];
      final (c1, c2) = layout.controlPoints(from, to);
      final segment = Path()
        ..moveTo(from.dx, from.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, to.dx, to.dy);
      final travelled = nodes[i + 1].state != JourneyNodeState.locked;
      if (travelled) {
        _ribbon(canvas, segment);
      } else {
        _dashed(canvas, segment);
      }
    }
  }

  void _ribbon(Canvas canvas, Path segment) {
    // Glow underlay, then ribbon, then a lighter center line.
    canvas.drawPath(
      segment,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 22
        ..strokeCap = StrokeCap.round
        ..color = palette.glow.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawPath(
      segment,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 13
        ..strokeCap = StrokeCap.round
        ..color = palette.pathDone,
    );
    canvas.drawPath(
      segment,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.55),
    );
    _steppingDots(canvas, segment, Colors.white.withValues(alpha: 0.8), 3.2);
  }

  void _dashed(Canvas canvas, Path segment) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round
      ..color = palette.pathLocked.withValues(alpha: 0.75);
    for (final metric in segment.computeMetrics()) {
      var distance = 0.0;
      const dash = 16.0;
      const gap = 13.0;
      while (distance < metric.length) {
        final end = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dash + gap;
      }
    }
  }

  void _steppingDots(Canvas canvas, Path segment, Color color, double radius) {
    final paint = Paint()..color = color;
    for (final metric in segment.computeMetrics()) {
      for (var d = 26.0; d < metric.length - 10; d += 34) {
        final tangent = metric.getTangentForOffset(d);
        if (tangent != null) canvas.drawCircle(tangent.position, radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(JourneyPathPainter old) =>
      old.centers != centers || old.nodes != nodes || old.palette != palette;
}
