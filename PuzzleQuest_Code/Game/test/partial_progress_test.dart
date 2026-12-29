import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:puzzlequest_game/core/models.dart';
import 'package:puzzlequest_game/game/partial_progress.dart';
import 'package:puzzlequest_game/game/smart_tray.dart';

List<String> ids(int count) =>
    [for (var i = 0; i < count; i++) 'piece_${i.toString().padLeft(3, '0')}'];

ReconciledProgress reconcile({
  PartialProgress? local,
  Set<String> serverPlaced = const {},
  Set<String> journalPlaced = const {},
  Set<String> pending = const {},
  bool authoritative = true,
  int serverElapsed = 60000,
  int journalElapsed = 0,
  int? serverHints,
  TraySort preferred = TraySort.defaultOrder,
}) =>
    reconcilePartialProgress(
      local: local,
      attemptId: 'attempt-1',
      levelId: 'level_001',
      validIds: ids(16),
      defaultTrayOrder: ids(16).reversed.toList(),
      serverPlacedIds: serverPlaced,
      journalPlacedIds: journalPlaced,
      pendingEventPieceIds: pending,
      serverAuthoritative: authoritative,
      serverElapsedMs: serverElapsed,
      journalElapsedMs: journalElapsed,
      serverHintsUsed: serverHints,
      preferredSort: preferred,
    );

PartialProgress saved({
  List<String>? tray,
  List<String> placed = const [],
  int elapsed = 90000,
  int hints = 2,
  String? selected,
  String attemptId = 'attempt-1',
  String levelId = 'level_001',
}) =>
    PartialProgress(
      attemptId: attemptId,
      levelId: levelId,
      trayOrder: tray ?? ids(16),
      placedIds: placed,
      sort: TraySort.edgesFirst,
      filter: TrayFilter.nextToPlaced,
      elapsedMs: elapsed,
      hintsUsed: hints,
      selectedId: selected,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('encode/decode round-trips and corrupt records are ignored', () {
    final decoded = PartialProgress.decode(saved(selected: 'piece_003').encode());
    expect(decoded!.sort, TraySort.edgesFirst);
    expect(decoded.filter, TrayFilter.nextToPlaced);
    expect(decoded.hintsUsed, 2);
    expect(decoded.selectedId, 'piece_003');
    expect(PartialProgress.decode(null), isNull);
    expect(PartialProgress.decode('not json'), isNull);
    expect(PartialProgress.decode('{"attempt_id":""}'), isNull);
    // Unknown enum names and duplicate ids degrade safely.
    final odd = PartialProgress.decode(
        '{"attempt_id":"a","level_id":"l","tray_order":["x","x",""],"sort":"nope","filter":"nope","elapsed_ms":-5}');
    expect(odd!.trayOrder, ['x']);
    expect(odd.sort, TraySort.defaultOrder);
    expect(odd.elapsedMs, 0);
  });

  test('resume restores exact tray order, filter, hints and selection', () {
    final tray = ids(16).skip(2).toList();
    final result = reconcile(
      local: saved(tray: tray, placed: ['piece_000', 'piece_001'], selected: 'piece_005'),
      serverPlaced: {'piece_000', 'piece_001'},
      journalPlaced: {'piece_000', 'piece_001'},
      serverHints: 2,
    );
    expect(result.trayOrder, tray);
    expect(result.placedIds, {'piece_000', 'piece_001'});
    expect(result.sort, TraySort.edgesFirst);
    expect(result.filter, TrayFilter.nextToPlaced);
    expect(result.selectedId, 'piece_005');
    expect(result.elapsedMs, 60000); // server clock wins online
  });

  test('server wins placed state; pending placements are never lost', () {
    // piece_002 placed locally with an unacknowledged event (offline exit),
    // piece_003 local-only with no event (stale), piece_004 server-only.
    final result = reconcile(
      local: saved(placed: ['piece_002', 'piece_003']),
      serverPlaced: {'piece_004'},
      journalPlaced: {'piece_002', 'piece_003'},
      pending: {'piece_002'},
    );
    expect(result.placedIds, {'piece_002', 'piece_004'});
    expect(result.returnedToTray, {'piece_003'});
    // Returned piece is back in the tray exactly once; nothing duplicated.
    expect(result.trayOrder.where((id) => id == 'piece_003').length, 1);
    expect(result.trayOrder.toSet().length, result.trayOrder.length);
    expect(result.trayOrder.length + result.placedIds.length, 16);
    expect(result.trayOrder, isNot(contains('piece_002')));
  });

  test('offline/practice resume keeps local placed and max elapsed', () {
    final result = reconcile(
      local: saved(placed: ['piece_002'], elapsed: 90000),
      journalPlaced: {'piece_002'},
      authoritative: false,
      serverElapsed: 30000,
      journalElapsed: 45000,
    );
    expect(result.placedIds, contains('piece_002'));
    expect(result.returnedToTray, isEmpty);
    expect(result.elapsedMs, 90000);
  });

  test('foreign or missing record falls back to defaults without loss', () {
    final foreign = reconcile(local: saved(attemptId: 'other-attempt'));
    expect(foreign.sort, TraySort.defaultOrder);
    expect(foreign.trayOrder.length, 16);
    final preferred = reconcile(preferred: TraySort.byRegion);
    expect(preferred.sort, TraySort.byRegion);
    expect(preferred.filter, TrayFilter.none);
  });

  test('invalid ids dropped; missing tray ids appended once', () {
    final result = reconcile(
      local: saved(tray: ['piece_001', 'ghost', 'piece_001'], placed: ['ghost']),
      serverPlaced: {'piece_000', 'ghost'},
    );
    expect(result.placedIds, {'piece_000'});
    expect(result.trayOrder.first, 'piece_001');
    expect(result.trayOrder.length, 15);
    expect(result.trayOrder.toSet().length, 15);
  });

  test('clear rule: completion/abandon clear, timed-out does not', () {
    expect(partialProgressShouldClear('completed'), isTrue);
    expect(partialProgressShouldClear('abandoned'), isTrue);
    expect(partialProgressShouldClear('restarted'), isTrue);
    expect(partialProgressShouldClear('timed_out'), isFalse);
    expect(partialProgressShouldClear('playing'), isFalse);
    expect(partialProgressShouldClear(null), isFalse);
  });

  test('store persists per attempt and the sort preference', () async {
    SharedPreferences.setMockInitialValues({});
    await PartialProgressStore.save(saved());
    expect((await PartialProgressStore.load('attempt-1'))!.hintsUsed, 2);
    expect(await PartialProgressStore.load('attempt-2'), isNull);
    await PartialProgressStore.clear('attempt-1');
    expect(await PartialProgressStore.load('attempt-1'), isNull);
    await PartialProgressStore.saveSortPreference(TraySort.cornersFirst);
    expect(await PartialProgressStore.loadSortPreference(),
        TraySort.cornersFirst);
  });

  test('manifest piece parsing keeps row/column/flat edges, legacy null', () {
    final piece = PuzzlePieceSpec.fromMap({
      'id': 'piece_000',
      'image_path': '16_pieces/piece_000.png',
      'target_rect_px': [-65, -65, 370, 370],
      'snap_anchor_px': [0, 0],
      'row': 0,
      'column': 0,
      'edges': {'top': 0, 'right': -1, 'bottom': 1, 'left': 0},
    });
    expect(piece.row, 0);
    expect(piece.flatEdgeCount, 2);
    final legacy = PuzzlePieceSpec.fromMap({
      'id': 'piece_001',
      'image_path': '16_pieces/piece_001.png',
      'target_rect_px': [0, 0, 100, 100],
      'snap_anchor_px': [240, 0],
    });
    expect(legacy.row, isNull);
    expect(legacy.flatEdgeCount, isNull);
  });
}
