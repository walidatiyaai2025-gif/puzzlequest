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
/// Nothing here touches scoring, rewards or server state: it only reorders
/// the *view* of unplaced pieces and decides which of them are highlighted.
library;

import 'dart:math' as math;

/// How the tray view is ordered. [defaultOrder] is the attempt's own tray
/// order (initial shuffle / paid shuffle), so resetting is exact.
enum TraySort { defaultOrder, edgesFirst, cornersFirst, byRegion }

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
    var row = piece.row;
    var column = piece.column;
    if (row == null || column == null || row < 0 || column < 0 || row >= grid || column >= grid) {
      if (piece.anchor.length < 2 ||
          !piece.anchor[0].isFinite ||
          !piece.anchor[1].isFinite) {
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
      flatEdges: (flat != null && flat >= 0 && flat <= 4) ? flat : derivedFlat,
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
  TraySort sort,
) {
  if (sort == TraySort.defaultOrder || ids.length < 2) return List.of(ids);
  final grid = _gridOf(geometry);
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
      TraySort.defaultOrder => 0,
    };
  }

  final decorated = [for (var i = 0; i < ids.length; i++) (i, ids[i])];
  decorated.sort((a, b) {
    final byRank = rank(a.$2).compareTo(rank(b.$2));
    return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
  });
  return [for (final entry in decorated) entry.$2];
}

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
}) {
  if (filter == TrayFilter.none) return null;
  final grid = _gridOf(geometry);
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
