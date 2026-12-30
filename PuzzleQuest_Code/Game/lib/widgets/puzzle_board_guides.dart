import 'package:flutter/material.dart';

import '../core/gameplay_modes_policy.dart';

/// The board overlay uses the *same per-piece SVG cut paths* as the published
/// puzzle assets. Grid lines would be incorrect for interlocking jigsaw tabs.
class PuzzleBoardGuides extends CustomPainter {
  const PuzzleBoardGuides({
    required this.boardSize,
    required this.contours,
    this.opacity = 1,
    this.placedIds = const {},
    this.zoomScale = 1,
  });

  /// Board coordinates (960 px for current content), not screen pixels.
  final double boardSize;
  final Map<String, Path> contours;

  /// Overall guide strength, clamped to 0..1 when painting. Callers pass
  /// a [GhostPreviewPolicy] value for a ghost guide; the default keeps
  /// the historical full-strength guide.
  final double opacity;

  /// Pieces already placed: their contours are skipped so the ghost
  /// guide only outlines what is still missing. Empty = draw all.
  final Set<String> placedIds;

  /// Current board zoom (see [PuzzleBoardViewport]). Stroke width is
  /// divided by it so guides stay hairline-readable instead of swelling
  /// when the player zooms in. Non-finite / <= 0 counts as 1.
  final double zoomScale;

  /// Read the Studio's validated, polygon-only SVG mask. Its path coordinates
  /// are local to [targetRect] and are translated into authoritative board
  /// coordinates, including the padding around each interlocking piece.
  ///
  /// We intentionally don't render SVG markup or infer geometry from a square
  /// grid. Only M/L/Z paths from the exported content format are accepted.
  static Path pathFromMaskSvg(String svg, List<double> targetRect) {
    if (targetRect.length != 4 || targetRect.any((v) => !v.isFinite) ||
        targetRect[2] <= 0 || targetRect[3] <= 0) {
      throw const FormatException('Invalid puzzle mask target rectangle');
    }
    final matches = RegExp(
      r'<path\b[^>]*\bd\s*=\s*"([^"]+)"', caseSensitive: false,
    ).allMatches(svg).toList();
    if (matches.length != 1) {
      throw const FormatException('Expected one puzzle mask path');
    }
    final data = matches.single.group(1)!;
    final tokenPattern = RegExp(
      r'[MLZ]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?',
    );
    if (data.replaceAll(tokenPattern, '').replaceAll(RegExp(r'[\s,]'), '').isNotEmpty) {
      throw const FormatException('Unsupported puzzle mask path command');
    }
    final tokens = tokenPattern.allMatches(data).map((m) => m.group(0)!).toList();
    final local = Path();
    var i = 0;
    var pointCount = 0;
    var closed = false;
    while (i < tokens.length) {
      final command = tokens[i++];
      if (command == 'Z') {
        if (i != tokens.length) {
          throw const FormatException('Unexpected commands after mask closure');
        }
        local.close();
        closed = true;
        break;
      }
      if (command != 'M' && command != 'L' || i + 1 >= tokens.length) {
        throw const FormatException('Invalid puzzle mask point');
      }
      final x = double.tryParse(tokens[i++]);
      final y = double.tryParse(tokens[i++]);
      if (x == null || y == null || !x.isFinite || !y.isFinite ||
          x < -1 || y < -1 || x > targetRect[2] + 1 ||
          y > targetRect[3] + 1) {
        throw const FormatException('Puzzle mask point is out of bounds');
      }
      if (pointCount == 0 && command == 'M') {
        local.moveTo(x, y);
      } else if (pointCount > 0 && command == 'L') {
        local.lineTo(x, y);
      } else {
        throw const FormatException('Invalid puzzle mask start');
      }
      pointCount++;
      if (pointCount > 4096) {
        throw const FormatException('Puzzle mask has too many points');
      }
    }
    if (!closed || pointCount < 4) {
      throw const FormatException('Incomplete puzzle mask contour');
    }
    return Path()..addPath(local, Offset(targetRect[0], targetRect[1]));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final alpha =
        opacity.isFinite ? opacity.clamp(0.0, 1.0).toDouble() : 0.0;
    if (boardSize <= 0 || size.isEmpty || contours.isEmpty || alpha == 0) {
      return;
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / boardSize, size.height / boardSize);
    // Keep the guide readable on the dimmed master image at every board
    // size, and at every zoom: divide by the viewport zoom so the
    // on-screen stroke stays constant while the board magnifies.
    final zoom = zoomScale.isFinite && zoomScale > 0 ? zoomScale : 1.0;
    final strokeScale = boardSize / size.width / zoom;
    final shadow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3 * strokeScale
      ..color = Colors.black.withValues(alpha: .80 * alpha);
    final highlight = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.35 * strokeScale
      ..color = Colors.white.withValues(alpha: .83 * alpha);
    for (final entry in contours.entries) {
      if (placedIds.contains(entry.key)) continue;
      canvas.drawPath(entry.value, shadow);
      canvas.drawPath(entry.value, highlight);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant PuzzleBoardGuides old) =>
      old.boardSize != boardSize ||
      !identical(old.contours, contours) ||
      old.opacity != opacity ||
      old.zoomScale != zoomScale ||
      !identical(old.placedIds, placedIds);
}

/// Faint master-image underlay ("ghost preview") for the board.
///
/// Opacity comes from [GhostPreviewPolicy] (capped, fades with progress
/// in timed mode, steadier in zen) and the fade itself honours reduced
/// motion: instant when the player or the OS asks for stillness.
/// Never intercepts touches — pieces above it stay draggable.
class PuzzleGhostPreview extends StatelessWidget {
  const PuzzleGhostPreview({
    super.key,
    required this.child,
    this.mode = GameplayMode.timed,
    this.enabled = true,
    this.placedFraction = 0,
    this.reduceMotion = false,
  });

  /// Typically the master image, already sized to the board.
  final Widget child;
  final GameplayMode mode;
  final bool enabled;
  final double placedFraction;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final motion = resolveBoardMotion(
      reduceMotion: reduceMotion,
      disableAnimations: MediaQuery.disableAnimationsOf(context),
    );
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: GhostPreviewPolicy.opacity(
          mode: mode,
          enabled: enabled,
          placedFraction: placedFraction,
        ),
        duration: motion.ghostFade,
        child: child,
      ),
    );
  }
}

/// Bounded pinch/pan/double-tap zoom for the square board.
///
/// Bounds come from [BoardZoomPolicy]: never below fit-to-viewport,
/// max zoom grows with piece count, pan is clamped so the board always
/// covers the viewport (no gutters, never lost off-screen). Reduced
/// motion makes double-tap zoom a jump cut but — deliberately — keeps
/// user-driven pinch/pan, which is an accessibility aid, not decoration.
///
/// Opt-in wrapper: existing gameplay keeps its current layout until it
/// chooses to wrap the board stack in this viewport.
class PuzzleBoardViewport extends StatefulWidget {
  const PuzzleBoardViewport({
    super.key,
    required this.child,
    required this.pieceCount,
    this.reduceMotion = false,
    this.zoomEnabled = true,
    this.onZoomChanged,
  });

  final Widget child;
  final int pieceCount;
  final bool reduceMotion;

  /// Set false while a piece drag / pause / preview owns the gestures.
  final bool zoomEnabled;

  /// Reports the clamped scale after every interaction (1 = fit).
  final ValueChanged<double>? onZoomChanged;

  @override
  State<PuzzleBoardViewport> createState() => _PuzzleBoardViewportState();
}

class _PuzzleBoardViewportState extends State<PuzzleBoardViewport>
    with SingleTickerProviderStateMixin {
  final TransformationController _controller = TransformationController();
  late final AnimationController _animation;
  Offset _doubleTapAt = Offset.zero;
  Size _viewport = Size.zero;
  ({double scale, double panX, double panY}) _from =
      (scale: 1, panX: 0, panY: 0);
  ({double scale, double panX, double panY}) _to =
      (scale: 1, panX: 0, panY: 0);

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(vsync: this)
      ..addListener(() {
        final t = Curves.easeOut.transform(_animation.value);
        _apply((
          scale: _from.scale + (_to.scale - _from.scale) * t,
          panX: _from.panX + (_to.panX - _from.panX) * t,
          panY: _from.panY + (_to.panY - _from.panY) * t,
        ));
      });
  }

  @override
  void dispose() {
    _animation.dispose();
    _controller.dispose();
    super.dispose();
  }

  ({double scale, double panX, double panY}) get _current {
    final storage = _controller.value.storage;
    return (
      scale: _controller.value.getMaxScaleOnAxis(),
      panX: storage[12],
      panY: storage[13],
    );
  }

  void _apply(({double scale, double panX, double panY}) transform) {
    final pan = BoardZoomPolicy.clampPan(
      panX: transform.panX,
      panY: transform.panY,
      scale: transform.scale,
      viewportWidth: _viewport.width,
      viewportHeight: _viewport.height,
      pieceCount: widget.pieceCount,
    );
    final scale = BoardZoomPolicy.clampScale(
      transform.scale,
      pieceCount: widget.pieceCount,
    );
    _controller.value = Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(0, 3, pan.x)
      ..setEntry(1, 3, pan.y);
    widget.onZoomChanged?.call(scale);
  }

  void _doubleTap() {
    if (!widget.zoomEnabled || _viewport.isEmpty) return;
    final current = _current;
    final target = BoardZoomPolicy.zoomAbout(
      currentScale: current.scale,
      panX: current.panX,
      panY: current.panY,
      targetScale: BoardZoomPolicy.doubleTapTargetScale(
        currentScale: current.scale,
        pieceCount: widget.pieceCount,
      ),
      focalX: _doubleTapAt.dx,
      focalY: _doubleTapAt.dy,
      viewportWidth: _viewport.width,
      viewportHeight: _viewport.height,
      pieceCount: widget.pieceCount,
    );
    final motion = resolveBoardMotion(
      reduceMotion: widget.reduceMotion,
      disableAnimations: MediaQuery.disableAnimationsOf(context),
    );
    if (motion.reduced) {
      _animation.stop();
      _apply(target);
      return;
    }
    _from = current;
    _to = target;
    _animation
      ..duration = motion.zoomAnimation
      ..forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewport = Size(
          constraints.maxWidth.isFinite ? constraints.maxWidth : 0,
          constraints.maxHeight.isFinite ? constraints.maxHeight : 0,
        );
        return GestureDetector(
          onDoubleTapDown: (details) => _doubleTapAt = details.localPosition,
          onDoubleTap: _doubleTap,
          child: InteractiveViewer(
            transformationController: _controller,
            minScale: BoardZoomPolicy.minScale,
            maxScale:
                BoardZoomPolicy.maxScaleForPieceCount(widget.pieceCount),
            // Zero margin + policy clamp on interaction end: the board
            // can never be panned into empty space or off-screen.
            boundaryMargin: EdgeInsets.zero,
            panEnabled: widget.zoomEnabled,
            scaleEnabled: widget.zoomEnabled,
            onInteractionStart: (_) => _animation.stop(),
            onInteractionEnd: (_) => _apply(_current),
            child: SizedBox(
              width: _viewport.width,
              height: _viewport.height,
              child: widget.child,
            ),
          ),
        );
      },
    );
  }
}
