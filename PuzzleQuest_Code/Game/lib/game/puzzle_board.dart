import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flame/components.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import '../core/models.dart';

/// Square-board geometry in the manifest's 960px board space.
///
/// The board is never mirrored for RTL: board x always grows to the right,
/// exactly like the master image, the snap anchors and the server manifest.
/// Only surrounding chrome (labels, tray controls) follows text direction.
/// A non-square viewport letterboxes the square board (centred, scaled by
/// the shorter side) instead of stretching pieces, so a resize can never
/// move a snap anchor relative to the artwork.
class BoardGeometry {
  const BoardGeometry({
    required this.viewportWidth,
    required this.viewportHeight,
    this.boardSize = 960,
  });

  final double viewportWidth;
  final double viewportHeight;
  final double boardSize;

  static double _finite(double value) =>
      value.isFinite && value > 0 ? value : 0;

  /// On-screen side of the square board, in logical pixels.
  double get side =>
      math.min(_finite(viewportWidth), _finite(viewportHeight));

  double get scale => boardSize > 0 && boardSize.isFinite
      ? side / boardSize
      : 0;

  Offset get origin => Offset(
        (_finite(viewportWidth) - side) / 2,
        (_finite(viewportHeight) - side) / 2,
      );

  Offset boardToScreen(Offset board) => origin + board * scale;

  /// Inverse of [boardToScreen]; returns [Offset.zero] for a degenerate
  /// viewport rather than dividing by zero.
  Offset screenToBoard(Offset screen) =>
      scale <= 0 ? Offset.zero : (screen - origin) / scale;

  /// Screen rect for a manifest `target_rect_px` ([x, y, width, height],
  /// possibly with negative x/y from tab padding). Null when malformed.
  Rect? targetRectScreen(List<double> target) {
    if (target.length != 4 || target.any((v) => !v.isFinite)) return null;
    final topLeft = boardToScreen(Offset(target[0], target[1]));
    return Rect.fromLTWH(
        topLeft.dx, topLeft.dy, target[2] * scale, target[3] * scale);
  }
}

/// Result of evaluating one drag/tap candidate against its snap target,
/// all in 960px board space.
class SnapEvaluation {
  const SnapEvaluation({
    required this.distance,
    required this.attractionRadius,
    required this.strength,
    required this.accepted,
    required this.pulledCandidate,
  });

  /// Board-px distance between candidate and expected position.
  final double distance;

  /// Radius inside which the piece is visually pulled toward its slot.
  final double attractionRadius;

  /// Magnetic strength, 0 (far) to 1 (on target), smoothstepped so the
  /// pull eases in instead of jerking at the attraction boundary.
  final double strength;

  /// True only inside the manifest `snap_threshold_board_px`. The magnet
  /// is presentation only: it never widens acceptance beyond the manifest
  /// threshold the server contract validates.
  final bool accepted;

  bool get near => strength > 0;

  /// Where the dragged feedback should be drawn: the candidate eased
  /// toward the target by up to 70% at full strength, so the player's
  /// finger still owns the last stretch and the piece never teleports.
  final Offset pulledCandidate;
}

/// Magnetic snap feel for one candidate.
///
/// [candidate] and [expected] use the same convention as gameplay: for a
/// drag both are the piece feedback's top-left vs `target_rect_px` top-left;
/// for a tap both are the tap point vs the cell centre. [threshold] is the
/// manifest snap threshold and [cellSize] is `boardSize / grid`
/// (240/160/120/96 board px for 16/36/64/100 pieces on a 960 board).
SnapEvaluation evaluateSnap({
  required Offset candidate,
  required Offset expected,
  required double threshold,
  required double cellSize,
}) {
  final valid = candidate.dx.isFinite &&
      candidate.dy.isFinite &&
      expected.dx.isFinite &&
      expected.dy.isFinite &&
      threshold.isFinite &&
      threshold > 0;
  if (!valid) {
    return SnapEvaluation(
      distance: double.infinity,
      attractionRadius: 0,
      strength: 0,
      accepted: false,
      pulledCandidate: candidate,
    );
  }
  final distance = (candidate - expected).distance;
  // Attract from a little over twice the acceptance radius, but never from
  // beyond half a cell: past that the piece is closer to a neighbouring
  // slot and pulling it home would fight the player.
  final cap = cellSize.isFinite && cellSize > 0 ? cellSize / 2 : threshold;
  final attraction = math.min(cap, math.max(threshold, threshold * 2.25));
  final t = attraction <= 0
      ? 0.0
      : (1 - distance / attraction).clamp(0.0, 1.0).toDouble();
  final strength = t * t * (3 - 2 * t);
  return SnapEvaluation(
    distance: distance,
    attractionRadius: attraction,
    strength: strength,
    accepted: distance <= threshold,
    pulledCandidate:
        Offset.lerp(candidate, expected, strength * 0.7) ?? candidate,
  );
}

/// Settle animation length after a magnetic release: snappier the closer
/// the piece already was, and instant under reduced motion.
Duration snapSettleDuration(double strength, {bool reduceMotion = false}) {
  if (reduceMotion) return Duration.zero;
  final clamped = strength.isFinite ? strength.clamp(0.0, 1.0) : 0.0;
  return Duration(milliseconds: (170 - 80 * clamped).round());
}

/// Alpha-aware hit zone for a piece image.
///
/// Piece PNGs are padded rectangles: the corners outside the jigsaw contour
/// are transparent, and a rectangular hit test lets those invisible corners
/// steal taps/drags from neighbouring tray pieces. A point hits when the
/// sampled alpha is at least [minAlpha], or when it falls inside a central
/// fallback ellipse ([centerFallback] is its semi-axis as a fraction of the
/// piece size) so a mostly-transparent tab piece stays grabbable by its
/// body. [alphaAt] receives normalised coordinates in [0, 1).
bool alphaHitZone({
  required Offset point,
  required Size size,
  required int Function(double u, double v) alphaAt,
  int minAlpha = 24,
  double centerFallback = 0.30,
}) {
  if (!point.dx.isFinite ||
      !point.dy.isFinite ||
      size.width <= 0 ||
      size.height <= 0 ||
      point.dx < 0 ||
      point.dy < 0 ||
      point.dx >= size.width ||
      point.dy >= size.height) {
    return false;
  }
  final u = (point.dx / size.width).clamp(0.0, 0.999999).toDouble();
  final v = (point.dy / size.height).clamp(0.0, 0.999999).toDouble();
  if (alphaAt(u, v) >= minAlpha) return true;
  if (centerFallback <= 0) return false;
  final du = (u - 0.5) / centerFallback;
  final dv = (v - 0.5) / centerFallback;
  return du * du + dv * dv <= 1;
}

/// Alpha byte from a raw RGBA8888 buffer at normalised [u]/[v], or 0 when
/// the buffer is too small for its declared dimensions.
int alphaAtRgba(List<int> rgba, int width, int height, double u, double v) {
  if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
    return 0;
  }
  final x = (u.clamp(0.0, 0.999999) * width).floor();
  final y = (v.clamp(0.0, 0.999999) * height).floor();
  return rgba[(y * width + x) * 4 + 3];
}

/// Flame owns render order and transparent PNG alpha composition of all placed
/// pieces; input and board-coordinate conversion are owned by Flutter's board
/// DragTarget. No rotation is performed: snap anchors remain in 960px space.
class PuzzleBoardGame extends FlameGame {
  PuzzleBoardGame(this.manifest, this.pieceImages, {this.restoredPieces = const [],this.predecode=false});
  final bool predecode;
  bool _released=false;
  final Map<String,ui.Image> _textures={};
  final Map<String,Future<ui.Image>> _decoding={};
  final Completer<void> _readyForChallenge=Completer<void>();
  Future<void> get readyForChallenge=>_readyForChallenge.future;
  final List<PuzzlePieceSpec> restoredPieces;
  final PuzzleManifest manifest;
  final Map<String, Uint8List> pieceImages;
  final Map<String, SpriteComponent> _components = {};
  final Map<String, PuzzlePieceSpec> _specs = {};
  @override
  Color backgroundColor() => Colors.transparent;

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    try {
      if(predecode){
        for(var offset=0;offset<manifest.pieces.length;offset+=4){
          await Future.wait(manifest.pieces.skip(offset).take(4).map(_texture));
        }
      }
      for(final piece in restoredPieces){await place(piece);}
      if(!_readyForChallenge.isCompleted)_readyForChallenge.complete();
    }catch(error,stack){
      if(predecode&&!_readyForChallenge.isCompleted){_readyForChallenge.completeError(error,stack);}else{rethrow;}
    }
  }

  BoardGeometry get _geometry => BoardGeometry(
      viewportWidth: size.x,
      viewportHeight: size.y,
      boardSize: manifest.boardSize);

  void _layout(SpriteComponent sprite, PuzzlePieceSpec piece) {
    final rect = _geometry.targetRectScreen(piece.target);
    if (rect == null) {
      throw StateError('Malformed target rect for piece ${piece.id}');
    }
    sprite.position = Vector2(rect.left, rect.top);
    sprite.size = Vector2(rect.width, rect.height);
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    for (final entry in _components.entries) {
      _layout(entry.value, _specs[entry.key]!);
    }
  }

  Future<ui.Image> _texture(PuzzlePieceSpec piece) async {
    final cached=_textures[piece.id];if(cached!=null)return cached;
    final pending=_decoding[piece.id];if(pending!=null)return pending;
    final future=_decode(piece);_decoding[piece.id]=future;
    try{return await future;}finally{_decoding.remove(piece.id);}
  }
  Future<ui.Image> _decode(PuzzlePieceSpec piece) async {
    final bytes = pieceImages[piece.id];
    if (bytes == null) throw StateError('Missing piece image ${piece.id}');
    // dart:ui.decodeImageFromList takes a callback and returns void in Flutter
    // 3.47. Decode a single PNG frame explicitly and keep its Image for Flame.
    final codec = await ui.instantiateImageCodec(bytes);
    late final ui.Image image;
    try {
      image = (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
    if(_released){image.dispose();throw StateError('Board was closed');}
    _textures[piece.id]=image;return image;
  }
  Future<void> place(PuzzlePieceSpec piece) async {
    if(_released||_components.containsKey(piece.id))return;
    final image=await _texture(piece);
    if(_released||_components.containsKey(piece.id))return;
    // Deterministic render order: manifest order, so overlapping padded
    // (transparent) piece rects composite identically on every run/device
    // instead of depending on String.hashCode.
    final index = manifest.pieces.indexWhere((p) => p.id == piece.id);
    final sprite = SpriteComponent(sprite:Sprite(image),
      priority:index < 0 ? manifest.pieces.length : index);
    _layout(sprite, piece);
    _components[piece.id]=sprite;_specs[piece.id]=piece;
    await add(sprite);
  }
  /// Called after the board widget is removed; no sprite may draw these images again.
  void releaseTextures(){
    if(_released)return;_released=true;
    for(final sprite in _components.values){sprite.removeFromParent();}
    for(final image in _textures.values){image.dispose();}
    _textures.clear();_components.clear();_specs.clear();
  }
}
