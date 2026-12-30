/// Smart piece tray (wave 3): pure sort / highlight logic.
///
/// Grounded in the metadata the manifest actually carries. The published
/// manifest JSON has `grid{rows,columns}` and per piece `row`, `column` and
/// `edges{top,right,bottom,left}` where 0 is a flat outer edge and -1/+1 are
/// reciprocal tab/blank cuts (validated server-side in Content::validate).
/// There is NO colour metadata, and sampling 100 PNGs on the UI path would
/// cost decode time on low-end devices, so grouping is by board region
/// (quadrant / half / row-major) derived from row+column instead. Legacy
/// manifests without row/column/edges fall back to the snap anchor, which
/// is always present and validated.
///
/// Colour sorting needs no manifest change: callers may pass a dominant
/// colour per piece (see [dominantColorArgbFromRgba], computed once and
/// cached off the drag path) and [TraySort.byColor] / [TraySort.bySimilar]
/// group by hue / closeness to a reference colour. Without colours those
/// sorts are an exact no-op rather than a guess.
///
/// Board halves/quadrants are always board-space (left = master-image left)
/// and are never mirrored for RTL; only the controls chrome flips.
///
/// Nothing here touches scoring, rewards or server state: it only reorders
/// the *view* of unplaced pieces and decides which of them are highlighted.
library;

import 'dart:math' as math;

/// How the tray view is ordered. [defaultOrder] is the attempt's own tray
/// order (initial shuffle / paid shuffle), so resetting is exact.
enum TraySort { defaultOrder, edgesFirst, cornersFirst, byRegion, byColor, bySimilar }

TraySort traySortFromName(Object? name) => TraySort.values.firstWhere(
      (value) => value.name == name,
      orElse: () => TraySort.defaultOrder,
    );

/// Highlight filter: matching unplaced pieces stay full-strength, the rest
/// are dimmed (never removed, never made undraggable).
enum TrayFilter {
  none,
  corners,
  edges,
  interior,
  topHalf,
  bottomHalf,
  leftHalf,
  rightHalf,

  /// Unplaced pieces orthogonally adjacent to an already placed piece:
  /// the natural "what fits next to what I have" search.
  nextToPlaced,
}

TrayFilter trayFilterFromName(Object? name) => TrayFilter.values.firstWhere(
      (value) => value.name == name,
      orElse: () => TrayFilter.none,
    );

/// Grid geometry for one piece. [flatEdges] is 2 for a corner, 1 for a
/// border piece and 0 for an interior piece.
class TrayPieceGeometry {
  const TrayPieceGeometry({
    required this.id,
    required this.row,
    required this.column,
    required this.flatEdges,
  });

  final String id;
  final int row;
  final int column;
  final int flatEdges;

  bool get isCorner => flatEdges >= 2;
  bool get isEdge => flatEdges == 1;
  bool get isInterior => flatEdges <= 0;
}

/// Grid size for a square puzzle, or 0 when the count is not a perfect
/// square (callers then keep the default order rather than guessing).
int trayGridSize(int pieceCount) {
  if (pieceCount <= 0) return 0;
  final root = math.sqrt(pieceCount).round();
  return root * root == pieceCount ? root : 0;
}

/// Derive geometry for every piece in O(n). Prefers explicit manifest
/// row/column/flat-edge data; falls back to the snap anchor (anchor is the
/// cell's top-left in board pixels, so anchor/cell is the row/column and
/// border cells have flat outer edges).
Map<String, TrayPieceGeometry> trayGeometry({
  required Iterable<({String id, int? row, int? column, int? flatEdges, List<double> anchor})> pieces,
  required double boardSize,
  required int pieceCount,
}) {
  final grid = trayGridSize(pieceCount);
  final result = <String, TrayPieceGeometry>{};
  if (grid <= 0 || boardSize <= 0 || !boardSize.isFinite) return result;
  final cell = boardSize / grid;
  for (final piece in pieces) {
    // First spec wins: a duplicated id must not silently move a piece.
    if (result.containsKey(piece.id)) continue;
    var row = piece.row;
    var column = piece.column;
    if (row == null || column == null || row < 0 || column < 0 || row >= grid || column >= grid) {
      if (piece.anchor.length < 2 ||
          !piece.anchor[0].isFinite ||
          !piece.anchor[1].isFinite ||
          piece.anchor[0] < 0 ||
          piece.anchor[1] < 0 ||
          piece.anchor[0] >= boardSize ||
          piece.anchor[1] >= boardSize) {
        // Out-of-board anchors are corrupt, not edge pieces: clamping them
        // into a border cell would mislabel region/edge sorting.
        continue;
      }
      column = (piece.anchor[0] / cell).floor().clamp(0, grid - 1).toInt();
      row = (piece.anchor[1] / cell).floor().clamp(0, grid - 1).toInt();
    }
    final derivedFlat = (row == 0 ? 1 : 0) +
        (column == 0 ? 1 : 0) +
        (row == grid - 1 ? 1 : 0) +
        (column == grid - 1 ? 1 : 0);
    final flat = piece.flatEdges;
    result[piece.id] = TrayPieceGeometry(
      id: piece.id,
      row: row,
      column: column,
      // Flat-edge count is fully determined by the cell position; trust the
      // manifest value only when it agrees, so a corrupt edges map cannot
      // promote an interior piece to a corner.
      flatEdges: flat == derivedFlat ? flat! : derivedFlat,
    );
  }
  return result;
}

/// Stable ordering of [ids] (the current tray order) under [sort].
/// Dart's List.sort is not stable, so ties keep the incoming order via an
/// explicit index decoration. Unknown ids (no geometry) sink last in their
/// original relative order; no id is added, dropped or duplicated.
List<String> sortTrayIds(
  List<String> ids,
  Map<String, TrayPieceGeometry> geometry,
  TraySort sort, {
  Map<String, int> colors = const {},
  int? referenceColorArgb,
  int? gridSize,
}) {
  if (sort == TraySort.defaultOrder || ids.length < 2) return List.of(ids);
  if (sort == TraySort.byColor) return sortTrayIdsByColor(ids, colors);
  if (sort == TraySort.bySimilar) {
    return sortTrayIdsBySimilarity(ids, colors,
        referenceColorArgb: referenceColorArgb);
  }
  final grid = _resolveGrid(geometry, gridSize);
  int rank(String id) {
    final piece = geometry[id];
    if (piece == null) return 1 << 30;
    return switch (sort) {
      // Corners (2 flat) then border (1) then interior (0).
      TraySort.edgesFirst => (2 - piece.flatEdges.clamp(0, 2)) * 100000 +
          piece.row * 1000 +
          piece.column,
      TraySort.cornersFirst => (piece.isCorner
              ? 0
              : piece.isEdge
                  ? 1
                  : 2) *
              100000 +
          piece.row * 1000 +
          piece.column,
      // Quadrant grouping (top-left, top-right, bottom-left, bottom-right),
      // row-major inside each quadrant: the region substitute for colour.
      TraySort.byRegion => _quadrant(piece, grid) * 100000 +
          piece.row * 1000 +
          piece.column,
      TraySort.defaultOrder || TraySort.byColor || TraySort.bySimilar => 0,
    };
  }

  final decorated = [for (var i = 0; i < ids.length; i++) (i, ids[i])];
  decorated.sort((a, b) {
    final byRank = rank(a.$2).compareTo(rank(b.$2));
    return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
  });
  return [for (final entry in decorated) entry.$2];
}

/// Grid size for region/half/neighbour maths. Prefer the caller's known
/// grid: inferring it from a *subset* geometry map (e.g. only unplaced
/// pieces, after the last row is placed) would shrink the board and move
/// the half/quadrant boundaries.
int _resolveGrid(Map<String, TrayPieceGeometry> geometry, int? gridSize) =>
    gridSize != null && gridSize > 0 ? gridSize : _gridOf(geometry);

int _gridOf(Map<String, TrayPieceGeometry> geometry) {
  var grid = 0;
  for (final piece in geometry.values) {
    grid = math.max(grid, math.max(piece.row, piece.column) + 1);
  }
  return grid;
}

int _quadrant(TrayPieceGeometry piece, int grid) {
  if (grid <= 1) return 0;
  final top = piece.row * 2 < grid;
  final left = piece.column * 2 < grid;
  return (top ? 0 : 2) + (left ? 0 : 1);
}

/// Ids among [remainingIds] matching [filter], in O(n + placed). Returns
/// null for [TrayFilter.none] so callers can skip dimming entirely.
Set<String>? trayHighlightIds({
  required Iterable<String> remainingIds,
  required Map<String, TrayPieceGeometry> geometry,
  required Set<String> placedIds,
  required TrayFilter filter,
  int? gridSize,
}) {
  if (filter == TrayFilter.none) return null;
  final grid = _resolveGrid(geometry, gridSize);
  // Occupied cells for the neighbour search; built once, not per piece.
  final placedCells = <int>{
    if (filter == TrayFilter.nextToPlaced && grid > 0)
      for (final id in placedIds)
        if (geometry[id] != null) geometry[id]!.row * grid + geometry[id]!.column,
  };
  final matches = <String>{};
  for (final id in remainingIds) {
    final piece = geometry[id];
    if (piece == null) continue;
    final hit = switch (filter) {
      TrayFilter.corners => piece.isCorner,
      TrayFilter.edges => piece.isEdge || piece.isCorner,
      TrayFilter.interior => piece.isInterior,
      TrayFilter.topHalf => grid > 0 && piece.row * 2 < grid,
      TrayFilter.bottomHalf => grid > 0 && piece.row * 2 >= grid,
      TrayFilter.leftHalf => grid > 0 && piece.column * 2 < grid,
      TrayFilter.rightHalf => grid > 0 && piece.column * 2 >= grid,
      TrayFilter.nextToPlaced => grid > 0 &&
          ((piece.row > 0 &&
                  placedCells.contains((piece.row - 1) * grid + piece.column)) ||
              (piece.row + 1 < grid &&
                  placedCells.contains((piece.row + 1) * grid + piece.column)) ||
              (piece.column > 0 &&
                  placedCells.contains(piece.row * grid + piece.column - 1)) ||
              (piece.column + 1 < grid &&
                  placedCells.contains(piece.row * grid + piece.column + 1))),
      TrayFilter.none => false,
    };
    if (hit) matches.add(id);
  }
  return matches;
}

/// Alpha-weighted dominant colour (ARGB) of a raw RGBA8888 piece image,
/// ignoring near-transparent padding pixels. Returns null when the buffer
/// is malformed or fully transparent. Sampled with [stride] so a
/// 370x370 padded piece costs a few thousand reads; callers should compute
/// once per piece and cache, never on the drag path.
int? dominantColorArgbFromRgba(
  List<int> rgba,
  int width,
  int height, {
  int stride = 4,
}) {
  if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
    return null;
  }
  final step = stride < 1 ? 1 : stride;
  var r = 0.0, g = 0.0, b = 0.0, weight = 0.0;
  for (var y = 0; y < height; y += step) {
    for (var x = 0; x < width; x += step) {
      final i = (y * width + x) * 4;
      final a = rgba[i + 3];
      if (a < 128) continue;
      final w = a / 255.0;
      r += rgba[i] * w;
      g += rgba[i + 1] * w;
      b += rgba[i + 2] * w;
      weight += w;
    }
  }
  if (weight <= 0) return null;
  int channel(double sum) => (sum / weight).round().clamp(0, 255).toInt();
  return 0xFF000000 | (channel(r) << 16) | (channel(g) << 8) | channel(b);
}

/// Perceptual-ish colour distance (redmean approximation), 0 for identical
/// colours. Alpha is ignored: tray colours are opaque dominants.
double trayColorDistance(int argbA, int argbB) {
  final r1 = (argbA >> 16) & 0xFF, g1 = (argbA >> 8) & 0xFF, b1 = argbA & 0xFF;
  final r2 = (argbB >> 16) & 0xFF, g2 = (argbB >> 8) & 0xFF, b2 = argbB & 0xFF;
  final rMean = (r1 + r2) / 2;
  final dr = (r1 - r2).toDouble();
  final dg = (g1 - g2).toDouble();
  final db = (b1 - b2).toDouble();
  return math.sqrt((2 + rMean / 256) * dr * dr +
      4 * dg * dg +
      (2 + (255 - rMean) / 256) * db * db);
}

({double hue, double saturation, double value}) _hsv(int argb) {
  final r = ((argb >> 16) & 0xFF) / 255.0;
  final g = ((argb >> 8) & 0xFF) / 255.0;
  final b = (argb & 0xFF) / 255.0;
  final maxC = math.max(r, math.max(g, b));
  final minC = math.min(r, math.min(g, b));
  final delta = maxC - minC;
  var hue = 0.0;
  if (delta > 0) {
    if (maxC == r) {
      hue = 60 * (((g - b) / delta) % 6);
    } else if (maxC == g) {
      hue = 60 * ((b - r) / delta + 2);
    } else {
      hue = 60 * ((r - g) / delta + 4);
    }
  }
  if (hue < 0) hue += 360;
  return (
    hue: hue,
    saturation: maxC == 0 ? 0.0 : delta / maxC,
    value: maxC,
  );
}

List<String> _stableSortByKey(
    List<String> ids, double Function(String id) key) {
  final decorated = [for (var i = 0; i < ids.length; i++) (i, ids[i])];
  decorated.sort((a, b) {
    final byKey = key(a.$2).compareTo(key(b.$2));
    return byKey != 0 ? byKey : a.$1.compareTo(b.$1);
  });
  return [for (final entry in decorated) entry.$2];
}

/// Group tray pieces by colour family: chromatic pieces in hue order
/// (reds, oranges, ... purples; stronger colour first inside a family),
/// then greys/blacks/whites by brightness. Pieces without a known colour
/// sink last in their original relative order; with no colours at all the
/// order is returned unchanged.
List<String> sortTrayIdsByColor(List<String> ids, Map<String, int> colors) {
  if (ids.length < 2 || colors.isEmpty) return List.of(ids);
  double key(String id) {
    final color = colors[id];
    if (color == null) return 1e9;
    final hsv = _hsv(color);
    if (hsv.saturation < 0.12) {
      // Achromatic family after all hues, dark to light.
      return 100000 + hsv.value * 1000;
    }
    final family = (hsv.hue / 30).floor(); // 12 hue families
    return family * 10000 +
        (1 - hsv.saturation) * 1000 +
        (1 - hsv.value) * 100;
  }

  return _stableSortByKey(ids, key);
}

/// Order tray pieces by closeness to [referenceColorArgb] ("similar to the
/// piece I just placed / selected"). Falls back to the first tray piece's
/// colour as reference, and to the unchanged order when no colour is known.
List<String> sortTrayIdsBySimilarity(
  List<String> ids,
  Map<String, int> colors, {
  int? referenceColorArgb,
}) {
  if (ids.length < 2 || colors.isEmpty) return List.of(ids);
  final reference = referenceColorArgb ??
      ids.map((id) => colors[id]).firstWhere((c) => c != null, orElse: () => null);
  if (reference == null) return List.of(ids);
  return _stableSortByKey(ids, (id) {
    final color = colors[id];
    return color == null ? 1e9 : trayColorDistance(color, reference);
  });
}
