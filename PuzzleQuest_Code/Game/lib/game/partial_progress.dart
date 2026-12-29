import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'smart_tray.dart';

/// Partial-progress persistence (wave 3): exit and resume the exact board.
///
/// The placement journal already persists placed pieces, pending sync
/// events and elapsed time; this record adds the presentation state the
/// journal does not own — tray order, tray sort/filter, selected piece and
/// hints used — keyed by attempt id so it can never leak into another
/// attempt, level or account (the attempt pointer itself is account-scoped).
///
/// Reconcile rule on resume (see [reconcilePartialProgress]):
/// * Placed state: the server is authoritative when a fresh server attempt
///   was fetched. Effective placed = server placed ∪ (local placed that
///   still has a pending, unacknowledged journal event). A local-only piece
///   with no pending event is stale: it returns to the tray — the piece is
///   never lost or duplicated, it simply is not counted as placed until it
///   is placed again and the server acknowledges it. Pending events are
///   never dropped here; piece-sync keeps owning them with its existing
///   silent coalesced retry, so an offline placement survives exit/resume
///   and syncs exactly once by event id.
/// * Offline ticket / practice (no fresh server state): local placed is
///   kept whole (union), because there is nothing authoritative to win.
/// * Tray order: saved order filtered to still-unplaced valid ids, then any
///   missing unplaced ids appended in default tray order. No duplicates,
///   no missing pieces, placed pieces never reappear in the tray.
/// * Elapsed: server elapsed wins online; offline/practice keeps the max
///   of local records so time never runs backwards.
/// * Hints used: max(server, local) for display; spending stays
///   server-authoritative, so a stale local count can never mint a hint.
/// * Unknown/corrupt ids, sorts and filters are dropped to safe defaults;
///   a record for a different attempt/level is ignored entirely.
/// The record is cleared on server-confirmed completion and on
/// restart/abandon, matching the existing journal/pointer flow.
class PartialProgress {
  const PartialProgress({
    required this.attemptId,
    required this.levelId,
    required this.trayOrder,
    required this.placedIds,
    this.sort = TraySort.defaultOrder,
    this.filter = TrayFilter.none,
    this.elapsedMs = 0,
    this.hintsUsed = 0,
    this.selectedId,
    this.savedAtMs = 0,
  });

  static const int version = 1;

  /// Hard cap well above the largest level (100 pieces): a corrupt or
  /// hostile record can never make resume allocate unbounded lists.
  static const int maxIds = 400;

  final String attemptId;
  final String levelId;
  final List<String> trayOrder;
  final List<String> placedIds;
  final TraySort sort;
  final TrayFilter filter;
  final int elapsedMs;
  final int hintsUsed;
  final String? selectedId;
  final int savedAtMs;

  String encode() => jsonEncode({
        'v': version,
        'attempt_id': attemptId,
        'level_id': levelId,
        'tray_order': trayOrder,
        'placed': placedIds,
        'sort': sort.name,
        'filter': filter.name,
        'elapsed_ms': elapsedMs,
        'hints_used': hintsUsed,
        'selected_id': selectedId,
        'saved_at_ms': savedAtMs,
      });

  /// Null on anything unusable; resume then falls back to the journal +
  /// server state exactly as before this feature existed.
  static PartialProgress? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return null;
      final attemptId = '${data['attempt_id'] ?? ''}';
      final levelId = '${data['level_id'] ?? ''}';
      if (attemptId.isEmpty || levelId.isEmpty) return null;
      return PartialProgress(
        attemptId: attemptId,
        levelId: levelId,
        trayOrder: _ids(data['tray_order']),
        placedIds: _ids(data['placed']),
        sort: traySortFromName(data['sort']),
        filter: trayFilterFromName(data['filter']),
        elapsedMs: _nonNegative(data['elapsed_ms']),
        hintsUsed: _nonNegative(data['hints_used']),
        selectedId: _idOrNull(data['selected_id']),
        savedAtMs: _nonNegative(data['saved_at_ms']),
      );
    } catch (_) {
      return null;
    }
  }

  static List<String> _ids(Object? raw) {
    if (raw is! List) return const [];
    final seen = <String>{};
    final result = <String>[];
    for (final entry in raw) {
      final id = '$entry';
      if (id.isEmpty || id == 'null' || !seen.add(id)) continue;
      result.add(id);
      if (result.length >= maxIds) break;
    }
    return result;
  }

  static String? _idOrNull(Object? raw) {
    final id = '${raw ?? ''}';
    return id.isEmpty || id == 'null' ? null : id;
  }

  static int _nonNegative(Object? raw) {
    final value = raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0;
    return value < 0 ? 0 : value;
  }
}

/// The board state resume should actually show, after reconciliation.
class ReconciledProgress {
  const ReconciledProgress({
    required this.placedIds,
    required this.trayOrder,
    required this.sort,
    required this.filter,
    required this.elapsedMs,
    required this.hintsUsed,
    required this.selectedId,

    /// Local-only pieces returned to the tray by the server-wins rule.
    required this.returnedToTray,
  });

  final Set<String> placedIds;
  final List<String> trayOrder;
  final TraySort sort;
  final TrayFilter filter;
  final int elapsedMs;
  final int hintsUsed;
  final String? selectedId;
  final Set<String> returnedToTray;
}

ReconciledProgress reconcilePartialProgress({
  required PartialProgress? local,
  required String attemptId,
  required String levelId,
  required List<String> validIds,
  required List<String> defaultTrayOrder,
  required Set<String> serverPlacedIds,
  required Set<String> journalPlacedIds,
  required Set<String> pendingEventPieceIds,

  /// True only when [serverPlacedIds] came from a fresh server response
  /// (not an offline snapshot, practice, or a cached record).
  required bool serverAuthoritative,
  required int serverElapsedMs,
  required int journalElapsedMs,
  required int? serverHintsUsed,
  TraySort preferredSort = TraySort.defaultOrder,
}) {
  final valid = validIds.toSet();
  final usable = (local != null &&
          local.attemptId == attemptId &&
          local.levelId == levelId)
      ? local
      : null;
  final localPlaced = <String>{
    ...journalPlacedIds.where(valid.contains),
    if (usable != null) ...usable.placedIds.where(valid.contains),
  };
  final serverPlaced = serverPlacedIds.where(valid.contains).toSet();

  final Set<String> placed;
  final returned = <String>{};
  if (serverAuthoritative) {
    placed = {
      ...serverPlaced,
      // Unacknowledged placements are real work: keep them placed and let
      // piece-sync deliver their existing events; never re-place or drop.
      ...localPlaced.intersection(pendingEventPieceIds),
    };
    returned.addAll(localPlaced.difference(placed));
  } else {
    placed = {...serverPlaced, ...localPlaced};
  }

  final unplaced = valid.difference(placed);
  final tray = <String>[];
  final seen = <String>{};
  for (final id in [
    if (usable != null) ...usable.trayOrder,
    ...defaultTrayOrder,
    ...validIds,
  ]) {
    if (unplaced.contains(id) && seen.add(id)) tray.add(id);
  }

  final elapsed = serverAuthoritative
      ? math.max(0, serverElapsedMs)
      : math.max(
          math.max(0, serverElapsedMs),
          math.max(journalElapsedMs, usable?.elapsedMs ?? 0),
        );
  final hints = math.max(serverHintsUsed ?? 0, usable?.hintsUsed ?? 0);
  final selected = usable?.selectedId;
  return ReconciledProgress(
    placedIds: placed,
    trayOrder: tray,
    sort: usable?.sort ?? preferredSort,
    filter: usable?.filter ?? TrayFilter.none,
    elapsedMs: elapsed,
    hintsUsed: hints < 0 ? 0 : hints,
    selectedId: (selected != null && unplaced.contains(selected))
        ? selected
        : null,
    returnedToTray: returned,
  );
}

/// True when the saved record must be cleared: the attempt is finished or
/// abandoned, so resuming it would resurrect a dead board. Timed-out is
/// deliberately absent — the existing flow keeps that attempt alive for
/// earned-ad extra time.
bool partialProgressShouldClear(String? attemptState) =>
    attemptState == 'completed' ||
    attemptState == 'abandoned' ||
    attemptState == 'restarted';

/// SharedPreferences storage. Writes are best-effort presentation state:
/// a failed write must never block placement or sync, so callers may
/// fire-and-forget; the journal remains the durable placement record.
class PartialProgressStore {
  static String keyFor(String attemptId) => 'pq.partial_progress.$attemptId';

  /// Player-level tray sort preference, applied to new attempts and
  /// overridden by an attempt's own saved sort on resume.
  static const String sortPreferenceKey = 'puzzlequest.tray_sort';

  static Future<void> save(PartialProgress progress) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(keyFor(progress.attemptId), progress.encode());
  }

  static Future<PartialProgress?> load(String attemptId) async {
    final prefs = await SharedPreferences.getInstance();
    return PartialProgress.decode(prefs.getString(keyFor(attemptId)));
  }

  static Future<void> clear(String attemptId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(keyFor(attemptId));
  }

  static Future<TraySort> loadSortPreference() async {
    final prefs = await SharedPreferences.getInstance();
    return traySortFromName(prefs.getString(sortPreferenceKey));
  }

  static Future<void> saveSortPreference(TraySort sort) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(sortPreferenceKey, sort.name);
  }
}
