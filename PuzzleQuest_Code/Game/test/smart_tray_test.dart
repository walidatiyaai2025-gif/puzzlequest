import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/game/smart_tray.dart';
import 'package:puzzlequest_game/widgets/smart_tray_controls.dart';

/// 10x10 geometry exactly as a 100-piece manifest describes it.
Map<String, TrayPieceGeometry> geometry100() => trayGeometry(
      pieces: [
        for (var i = 0; i < 100; i++)
          (
            id: 'piece_${i.toString().padLeft(3, '0')}',
            row: i ~/ 10,
            column: i % 10,
            flatEdges: (i ~/ 10 == 0 ? 1 : 0) +
                (i % 10 == 0 ? 1 : 0) +
                (i ~/ 10 == 9 ? 1 : 0) +
                (i % 10 == 9 ? 1 : 0),
            anchor: [(i % 10) * 96.0, (i ~/ 10) * 96.0],
          ),
      ],
      boardSize: 960,
      pieceCount: 100,
    );

List<String> ids100() =>
    [for (var i = 99; i >= 0; i--) 'piece_${i.toString().padLeft(3, '0')}'];

void main() {
  test('geometry prefers manifest row/column/edges, falls back to anchor', () {
    final geometry = trayGeometry(
      pieces: [
        (id: 'a', row: 0, column: 0, flatEdges: 2, anchor: [0.0, 0.0]),
        // Legacy piece: no row/column/edges, anchor is cell (row 3, col 2).
        (id: 'b', row: null, column: null, flatEdges: null, anchor: [480.0, 720.0]),
        (id: 'bad', row: null, column: null, flatEdges: null, anchor: [double.nan, 0.0]),
      ],
      boardSize: 960,
      pieceCount: 16,
    );
    expect(geometry['a']!.isCorner, isTrue);
    expect(geometry['b']!.row, 3);
    expect(geometry['b']!.column, 2);
    expect(geometry['b']!.flatEdges, 1); // bottom border only
    expect(geometry.containsKey('bad'), isFalse);
    expect(trayGridSize(100), 10);
    expect(trayGridSize(50), 0);
  });

  test('edges-first and corners-first on 100 pieces, no loss or duplication', () {
    final geometry = geometry100();
    final ids = ids100();
    for (final sort in TraySort.values) {
      final sorted = sortTrayIds(ids, geometry, sort);
      expect(sorted.toSet(), ids.toSet(), reason: '$sort');
      expect(sorted.length, 100, reason: '$sort');
    }
    final edges = sortTrayIds(ids, geometry, TraySort.edgesFirst);
    // 4 corners, then 32 border pieces, then 64 interior.
    expect(edges.take(4).toSet(),
        {'piece_000', 'piece_009', 'piece_090', 'piece_099'});
    expect(edges.skip(4).take(32).every((id) => geometry[id]!.isEdge), isTrue);
    expect(edges.skip(36).every((id) => geometry[id]!.isInterior), isTrue);

    final corners = sortTrayIds(ids, geometry, TraySort.cornersFirst);
    expect(corners.take(4).toSet(),
        {'piece_000', 'piece_009', 'piece_090', 'piece_099'});
  });

  test('default sort is exact reset; region groups quadrants row-major', () {
    final geometry = geometry100();
    final ids = ids100();
    expect(sortTrayIds(ids, geometry, TraySort.defaultOrder), ids);
    final region = sortTrayIds(ids, geometry, TraySort.byRegion);
    expect(region.first, 'piece_000');
    // All top-left quadrant pieces (rows/cols 0-4) come before top-right.
    final topLeft = region.take(25).toSet();
    expect(
        topLeft.every((id) =>
            geometry[id]!.row < 5 && geometry[id]!.column < 5),
        isTrue);
    expect(region[25], 'piece_005');
  });

  test('sort is stable for ties and unknown ids sink last', () {
    final geometry = geometry100();
    final sorted = sortTrayIds(
        ['piece_055', 'mystery', 'piece_044'], geometry, TraySort.edgesFirst);
    expect(sorted, ['piece_044', 'piece_055', 'mystery']);
  });

  test('highlight filters: corners, halves, interior, next to placed', () {
    final geometry = geometry100();
    final ids = ids100();
    Set<String> highlight(TrayFilter filter, [Set<String> placed = const {}]) =>
        trayHighlightIds(
            remainingIds: ids,
            geometry: geometry,
            placedIds: placed,
            filter: filter)!;
    expect(highlight(TrayFilter.corners).length, 4);
    expect(highlight(TrayFilter.edges).length, 36);
    expect(highlight(TrayFilter.interior).length, 64);
    expect(highlight(TrayFilter.topHalf).length, 50);
    expect(highlight(TrayFilter.leftHalf).length, 50);
    // Placed centre piece: its 4 orthogonal neighbours only.
    expect(highlight(TrayFilter.nextToPlaced, {'piece_055'}),
        {'piece_045', 'piece_065', 'piece_054', 'piece_056'});
    // Placed corner: no row-wrap false positives.
    expect(highlight(TrayFilter.nextToPlaced, {'piece_009'}),
        {'piece_008', 'piece_019'});
    expect(
        trayHighlightIds(
            remainingIds: ids,
            geometry: geometry,
            placedIds: const {},
            filter: TrayFilter.none),
        isNull);
  });

  testWidgets('Arabic RTL controls report sort/filter and clear', (tester) async {
    TraySort? sort;
    TrayFilter? filter;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SmartTrayControls(
          arabic: true,
          sort: TraySort.defaultOrder,
          filter: TrayFilter.corners,
          onSortChanged: (value) => sort = value,
          onFilterChanged: (value) => filter = value,
        ),
      ),
    ));
    expect(find.text('الحواف أولاً'), findsOneWidget);
    expect(find.text('بجانب المثبتة'), findsOneWidget);
    final direction = tester.widget<Directionality>(
        find.ancestor(
            of: find.byKey(const ValueKey('smart-tray-controls')),
            matching: find.byType(Directionality)).first);
    expect(direction.textDirection, TextDirection.rtl);

    await tester.tap(find.byKey(const ValueKey('smart-tray-sort-edgesFirst')));
    expect(sort, TraySort.edgesFirst);
    await tester.ensureVisible(
        find.byKey(const ValueKey('smart-tray-clear-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('smart-tray-clear-filter')));
    expect(filter, TrayFilter.none);
  });
  test('corrupt geometry is rejected, not clamped or promoted', () {
    final geometry = trayGeometry(
      pieces: [
        // Anchor outside the 960 board: corrupt, not a border piece.
        (id: 'outside', row: null, column: null, flatEdges: null,
            anchor: [5000.0, 0.0]),
        (id: 'negative', row: null, column: null, flatEdges: null,
            anchor: [-10.0, 0.0]),
        // Interior cell claiming 2 flat edges must not become a corner.
        (id: 'liar', row: 1, column: 1, flatEdges: 2, anchor: [240.0, 240.0]),
        // Duplicate id: first spec wins.
        (id: 'dup', row: 0, column: 0, flatEdges: 2, anchor: [0.0, 0.0]),
        (id: 'dup', row: 3, column: 3, flatEdges: 2, anchor: [720.0, 720.0]),
      ],
      boardSize: 960,
      pieceCount: 16,
    );
    expect(geometry.containsKey('outside'), isFalse);
    expect(geometry.containsKey('negative'), isFalse);
    expect(geometry['liar']!.isCorner, isFalse);
    expect(geometry['liar']!.isInterior, isTrue);
    expect(geometry['dup']!.row, 0);
  });

  test('explicit gridSize keeps halves correct on subset geometry', () {
    // Only the top two rows remain unplaced; inferred grid would be 2.
    final subset = trayGeometry(
      pieces: [
        for (var i = 0; i < 8; i++)
          (id: 'p$i', row: i ~/ 4, column: i % 4, flatEdges: null,
              anchor: [(i % 4) * 240.0, (i ~/ 4) * 240.0]),
      ],
      boardSize: 960,
      pieceCount: 16,
    );
    final ids = [for (var i = 0; i < 8; i++) 'p$i'];
    // Board-space left half is columns 0-1 regardless of RTL chrome.
    expect(
        trayHighlightIds(
            remainingIds: ids,
            geometry: subset,
            placedIds: const {},
            filter: TrayFilter.leftHalf,
            gridSize: 4),
        {'p0', 'p1', 'p4', 'p5'});
    expect(
        trayHighlightIds(
            remainingIds: ids,
            geometry: subset,
            placedIds: const {},
            filter: TrayFilter.bottomHalf,
            gridSize: 4),
        isEmpty);
  });

  test('colour sort groups hues, greys last, unknown sinks, no-colour no-op',
      () {
    final ids = ['grey', 'blue', 'unknown', 'red', 'green', 'white'];
    final colors = {
      'grey': 0xFF808080,
      'blue': 0xFF0000FF,
      'red': 0xFFFF0000,
      'green': 0xFF00FF00,
      'white': 0xFFFFFFFF,
    };
    expect(sortTrayIdsByColor(ids, colors),
        ['red', 'green', 'blue', 'grey', 'white', 'unknown']);
    expect(sortTrayIdsByColor(ids, const {}), ids);
    expect(
        sortTrayIds(ids, const {}, TraySort.byColor, colors: colors),
        ['red', 'green', 'blue', 'grey', 'white', 'unknown']);
  });

  test('similar sort orders by closeness to reference colour', () {
    final ids = ['blue', 'orange', 'red', 'unknown'];
    final colors = {
      'blue': 0xFF0000FF,
      'orange': 0xFFFF8000,
      'red': 0xFFFF0000,
    };
    expect(
        sortTrayIdsBySimilarity(ids, colors,
            referenceColorArgb: 0xFFFF0000),
        ['red', 'orange', 'blue', 'unknown']);
    expect(sortTrayIdsBySimilarity(ids, const {}), ids);
    expect(trayColorDistance(0xFFFF0000, 0xFFFF0000), 0);
  });

  test('dominant colour ignores transparent padding', () {
    // 2x1 RGBA: opaque red + fully transparent green padding.
    expect(
        dominantColorArgbFromRgba(
            [255, 0, 0, 255, 0, 255, 0, 0], 2, 1, stride: 1),
        0xFFFF0000);
    expect(dominantColorArgbFromRgba([0, 0, 0, 0], 1, 1), isNull);
    expect(dominantColorArgbFromRgba([1, 2], 4, 4), isNull);
  });
}
