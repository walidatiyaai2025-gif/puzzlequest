/// Pure progression policy: unlock, replay and world/chapter completion.
///
/// The server remains authoritative for unlocks and best stars
/// (`Game::unlocked()` / `Game::catalog()` in the backend, which require
/// `best_stars >= 1` on the same-world predecessor). This file only turns
/// server-confirmed state into consistent client decisions so every screen
/// (level grid, level preview, completion replay, world cards) agrees.
///
/// Invariants encoded here:
///  * One star completes a level. Two or three stars are mastery, never a
///    gate: a 1-star (or 2-star) predecessor unlocks the next level, and a
///    completed level is always replayable whatever its star count.
///  * Replay is never locked by an imperfect score, by a stale/missing
///    server `unlocked` flag, or by a predecessor link that was re-pointed
///    after the player completed the level. Own completion wins.
///  * Worlds (the schema's chapter unit; there is no separate chapter
///    entity) are independent: a first stage is playable without progress
///    in any earlier world, and a legacy cross-world predecessor pointer
///    never creates a cross-world requirement.
///  * A broken predecessor link (missing row, or a same-world predecessor
///    the player has not completed) locks a not-yet-completed level; it
///    never silently unlocks it.
///  * Unpublished levels/worlds are never playable, completed or counted.
///  * Progress percent is honest: unconfirmed data shows 0 (callers render
///    a placeholder), an empty world is 0% (not complete), and 100% is
///    shown only when every published level is complete — 199/200 is 99%,
///    never a rounded-up 100%.
library;

/// Stars needed to count a level as completed / to unlock its successor.
const int kProgressionCompletionStars = 1;

/// Maximum best-stars value a level can carry.
const int kProgressionMaxStars = 3;

int _clampStars(int stars) =>
    stars < 0 ? 0 : (stars > kProgressionMaxStars ? kProgressionMaxStars : stars);

/// One level's server-confirmed progression state.
class ProgressionLevel {
  const ProgressionLevel({
    required this.id,
    required this.worldId,
    required this.position,
    this.published = true,
    this.serverUnlocked = false,
    this.bestStars = 0,
    this.previousLevelId,
  });

  final String id;

  /// World (chapter) this level belongs to, e.g. `green_valley`.
  final String worldId;

  /// 1-based position inside the world; display/ordering only.
  final int position;
  final bool published;

  /// The `unlocked` flag from the server catalog, when available.
  final bool serverUnlocked;

  /// Server-confirmed best stars (0 = not completed, 1..3 = completed).
  final int bestStars;

  /// CMS predecessor link, when known. Null means "first / no predecessor".
  final String? previousLevelId;

  int get stars => _clampStars(bestStars);

  /// Completed means at least one star. Never requires three.
  bool get completed => stars >= kProgressionCompletionStars;

  bool get perfect => stars >= kProgressionMaxStars;

  /// A completed, published level can always be replayed — at 1, 2 or 3
  /// stars, and even if the catalog flag or predecessor link no longer
  /// says so. (The backend must honour the same rule in
  /// `Game::unlocked()`/`catalog()`; see the progression contract test.)
  bool get replayable => published && completed;

  /// Playable for a first attempt or a replay.
  bool get playable => published && (serverUnlocked || completed);
}

enum ProgressionAccess { locked, available, completed, perfect }

/// Tile/preview state for one level. Completed and perfect levels are
/// playable (replay); only [ProgressionAccess.locked] is not.
ProgressionAccess progressionAccess(ProgressionLevel level) {
  if (!level.playable) return ProgressionAccess.locked;
  if (level.perfect) return ProgressionAccess.perfect;
  if (level.completed) return ProgressionAccess.completed;
  return ProgressionAccess.available;
}

/// Whether [level] is unlocked given its predecessor state.
///
/// [predecessor] is the level named by `previousLevelId`, or null when the
/// link is absent *or* the row is missing; pass [hasPredecessorLink] to
/// distinguish the two. Mirrors the backend rule, plus own-completion
/// replay. [worldPublished] mirrors the backend world gate.
bool progressionUnlocked(
  ProgressionLevel level, {
  ProgressionLevel? predecessor,
  bool hasPredecessorLink = false,
  bool worldPublished = true,
}) {
  if (!level.published || !worldPublished) return false;
  // Replay: own completion outranks every predecessor/flag state.
  if (level.completed) return true;
  if (!hasPredecessorLink && level.previousLevelId == null) return true;
  // Broken link: never silently unlock a level the player has not done.
  if (predecessor == null) return false;
  // Legacy cross-world pointer: only a first stage is freed by it; it
  // never makes another world's progress a requirement.
  if (predecessor.worldId != level.worldId) return level.position == 1;
  // Same-world predecessor: one star is enough, three is never required.
  return predecessor.completed;
}

/// Convenience form of [progressionUnlocked] resolving the predecessor
/// from a level list (duplicate ids: the highest star count wins, so a
/// stale duplicate row cannot re-lock a completed level).
bool progressionUnlockedIn(
  ProgressionLevel level,
  Iterable<ProgressionLevel> levels, {
  bool worldPublished = true,
}) {
  ProgressionLevel? predecessor;
  for (final candidate in levels) {
    if (candidate.id != level.previousLevelId) continue;
    if (predecessor == null || candidate.stars > predecessor.stars) {
      predecessor = candidate;
    }
  }
  return progressionUnlocked(
    level,
    predecessor: predecessor,
    hasPredecessorLink: level.previousLevelId != null,
    worldPublished: worldPublished,
  );
}

/// The next stage to offer after [completed] inside the same world.
///
/// Published levels only, ordered by position. Never skips a locked stage
/// to reach a later one, and never crosses into another world. A next
/// stage whose predecessor (the just-completed level, even at 1 star) is
/// done is offered even if its catalog flag is stale. Returns null at the
/// end of the world or when the next stage is genuinely locked.
ProgressionLevel? nextProgressionStage(
  Iterable<ProgressionLevel> levels,
  ProgressionLevel completed,
) {
  final sameWorld = _dedupe(levels.where(
      (level) => level.worldId == completed.worldId && level.published))
    ..sort((a, b) {
      final byPosition = a.position.compareTo(b.position);
      return byPosition != 0 ? byPosition : a.id.compareTo(b.id);
    });
  final index = sameWorld.indexWhere((level) => level.id == completed.id);
  if (index < 0 || index + 1 >= sameWorld.length) return null;
  final next = sameWorld[index + 1];
  final unlocked = next.playable ||
      progressionUnlocked(next,
          predecessor: completed, hasPredecessorLink: true);
  return unlocked ? next : null;
}

/// Completed level ids from a collections `pictures` payload.
///
/// A row only counts with `best_stars >= 1`; a zero-star or malformed row
/// must not inflate world progress or mark a picture collected.
Set<String> completedLevelIdsFromPictures(Iterable<Object?> pictures) {
  final ids = <String>{};
  for (final entry in pictures) {
    if (entry is! Map) continue;
    final id = entry['level_id'];
    final stars = entry['best_stars'];
    final starCount = stars is num ? stars.toInt() : int.tryParse('$stars');
    if (id is String && id.isNotEmpty && (starCount ?? 0) >= 1) ids.add(id);
  }
  return ids;
}

/// World/chapter completion summary over published levels only.
class ProgressionProgress {
  const ProgressionProgress({
    required this.completed,
    required this.total,
    required this.stars,
    required this.confirmed,
  });

  final int completed;
  final int total;

  /// Sum of clamped best stars over the counted levels.
  final int stars;

  /// False while server progress is unconfirmed (offline/loading); the UI
  /// must show a placeholder instead of inventing completion.
  final bool confirmed;

  int get maxStars => total * kProgressionMaxStars;
  int get remaining => total - completed;
  bool get isComplete => confirmed && total > 0 && completed >= total;

  /// 0 when unconfirmed or empty; 100 only when truly complete;
  /// otherwise floored so partial progress never rounds up to 100.
  int get percent => _honestPercent(completed, total, confirmed);

  /// Star mastery percent, same honesty rules as [percent].
  int get starPercent => _honestPercent(stars, maxStars, confirmed);

  double get fraction => percent / 100.0;

  static int _honestPercent(int done, int total, bool confirmed) {
    if (!confirmed || total <= 0 || done <= 0) return 0;
    if (done >= total) return 100;
    final floored = (done * 100) ~/ total;
    return floored > 99 ? 99 : floored;
  }
}

/// Progress for one world (chapter). Duplicate level ids count once, with
/// the highest confirmed star count; unpublished and other-world levels
/// are excluded from both numerator and denominator.
ProgressionProgress progressionForWorld(
  Iterable<ProgressionLevel> levels,
  String worldId, {
  required bool confirmed,
}) {
  final counted = _dedupe(
      levels.where((level) => level.worldId == worldId && level.published));
  return ProgressionProgress(
    completed: counted.where((level) => level.completed).length,
    total: counted.length,
    stars: counted.fold<int>(0, (sum, level) => sum + level.stars),
    confirmed: confirmed,
  );
}

/// Chapter alias: the schema has worlds only, so a chapter's progress is
/// its world's progress. Kept explicit so chapter UI never invents a
/// second, divergent calculation.
ProgressionProgress progressionForChapter(
  Iterable<ProgressionLevel> levels,
  String chapterWorldId, {
  required bool confirmed,
}) =>
    progressionForWorld(levels, chapterWorldId, confirmed: confirmed);

/// Progress across every published level (all worlds/chapters).
ProgressionProgress progressionOverall(
  Iterable<ProgressionLevel> levels, {
  required bool confirmed,
}) {
  final counted = _dedupe(levels.where((level) => level.published));
  return ProgressionProgress(
    completed: counted.where((level) => level.completed).length,
    total: counted.length,
    stars: counted.fold<int>(0, (sum, level) => sum + level.stars),
    confirmed: confirmed,
  );
}

List<ProgressionLevel> _dedupe(Iterable<ProgressionLevel> levels) {
  final byId = <String, ProgressionLevel>{};
  for (final level in levels) {
    final existing = byId[level.id];
    if (existing == null || level.stars > existing.stars) {
      byId[level.id] = level;
    }
  }
  return byId.values.toList();
}
