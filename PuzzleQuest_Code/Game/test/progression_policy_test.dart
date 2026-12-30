import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/progression_policy.dart';

// Pure policy: server owns unlocks/best stars; this only pins the client
// decisions every screen must share. No Flutter/Dart in the worker
// environment when written — CI must run it.
ProgressionLevel lvl(
  String id, {
  String world = 'green_valley',
  int position = 1,
  bool published = true,
  bool serverUnlocked = false,
  int bestStars = 0,
  String? previous,
}) =>
    ProgressionLevel(
      id: id,
      worldId: world,
      position: position,
      published: published,
      serverUnlocked: serverUnlocked,
      bestStars: bestStars,
      previousLevelId: previous,
    );

void main() {
  group('completion and replay never require 3 stars', () {
    test('1 and 2 stars complete and replay; 0 does not', () {
      for (final stars in [1, 2, 3]) {
        final level = lvl('a', bestStars: stars);
        expect(level.completed, isTrue, reason: '$stars stars');
        expect(level.replayable, isTrue, reason: '$stars stars');
        expect(level.playable, isTrue, reason: '$stars stars');
      }
      expect(lvl('a').completed, isFalse);
      expect(lvl('a').replayable, isFalse);
      expect(lvl('a', bestStars: 9).stars, 3);
      expect(lvl('a', bestStars: -1).stars, 0);
    });

    test('replay survives a stale locked flag and a re-pointed predecessor',
        () {
      // Completed at 1 star, catalog now says locked, predecessor link was
      // re-pointed at a level the player never completed (or deleted).
      final done = lvl('b', position: 2, bestStars: 1, previous: 'zzz');
      expect(done.replayable, isTrue);
      expect(progressionAccess(done), ProgressionAccess.completed);
      expect(
          progressionUnlocked(done, hasPredecessorLink: true), isTrue);
      expect(
          progressionUnlockedIn(done, [lvl('zzz', position: 9)]), isTrue);
      expect(lvl('b', position: 2, bestStars: 3).perfect, isTrue);
      expect(progressionAccess(lvl('b', bestStars: 3)),
          ProgressionAccess.perfect);
    });

    test('unpublished completed level is not replayable or counted', () {
      final draft = lvl('a', published: false, bestStars: 3);
      expect(draft.replayable, isFalse);
      expect(progressionAccess(draft), ProgressionAccess.locked);
      expect(progressionUnlocked(draft), isFalse);
      expect(
          progressionUnlocked(lvl('a', bestStars: 1),
              worldPublished: false),
          isFalse);
    });
  });

  group('predecessor unlock', () {
    test('first stage of a world needs no progress anywhere', () {
      expect(progressionUnlocked(lvl('a')), isTrue);
      expect(
          progressionUnlocked(lvl('snow1', world: 'snow_land')), isTrue);
    });

    test('1-star and 2-star predecessors unlock the next level', () {
      for (final stars in [1, 2, 3]) {
        final next = lvl('b', position: 2, previous: 'a');
        expect(
            progressionUnlocked(next,
                predecessor: lvl('a', bestStars: stars),
                hasPredecessorLink: true),
            isTrue,
            reason: 'predecessor $stars stars');
      }
      final next = lvl('b', position: 2, previous: 'a');
      expect(
          progressionUnlocked(next,
              predecessor: lvl('a'), hasPredecessorLink: true),
          isFalse);
    });

    test('broken predecessor link locks a not-yet-completed level', () {
      final next = lvl('b', position: 2, previous: 'missing');
      expect(progressionUnlocked(next, hasPredecessorLink: true), isFalse);
      expect(progressionUnlockedIn(next, [lvl('a')]), isFalse);
    });

    test('legacy cross-world predecessor frees only the first stage', () {
      final other = lvl('gv9', position: 9);
      final first = lvl('snow1', world: 'snow_land', previous: 'gv9');
      final second =
          lvl('snow2', world: 'snow_land', position: 2, previous: 'gv9');
      expect(
          progressionUnlocked(first,
              predecessor: other, hasPredecessorLink: true),
          isTrue);
      expect(
          progressionUnlocked(second,
              predecessor: other, hasPredecessorLink: true),
          isFalse);
    });
  });

  group('next stage', () {
    test('offers the next published stage after a 1-star completion', () {
      final levels = [
        lvl('c', position: 3, previous: 'b'),
        lvl('a', bestStars: 1),
        lvl('b', position: 2, previous: 'a'), // stale locked flag
        lvl('snow1', world: 'snow_land'),
      ];
      expect(nextProgressionStage(levels, levels[1])?.id, 'b');
    });

    test('never skips a locked stage or crosses worlds; null at the end',
        () {
      final levels = [
        lvl('a', bestStars: 1),
        lvl('b', position: 2, previous: 'a', published: false),
        lvl('c', position: 3, previous: 'b', serverUnlocked: true),
      ];
      // b is unpublished, so c is the next published stage and is offered.
      expect(nextProgressionStage(levels, levels[0])?.id, 'c');
      expect(nextProgressionStage(levels, levels[2]), isNull);
      final locked = [
        lvl('a'), // not completed: b stays locked, c must not be skipped to
        lvl('b', position: 2, previous: 'a'),
        lvl('c', position: 3, previous: 'b', serverUnlocked: true),
      ];
      expect(nextProgressionStage(locked, locked[0]), isNull);
    });
  });

  group('world/chapter progress percent', () {
    test('counts published same-world completions only, deduped', () {
      final levels = [
        lvl('a', bestStars: 1),
        lvl('a', bestStars: 3), // duplicate: highest stars, counted once
        lvl('b', position: 2, bestStars: 2),
        lvl('c', position: 3),
        lvl('draft', position: 4, published: false, bestStars: 3),
        lvl('snow1', world: 'snow_land', bestStars: 3),
      ];
      final progress =
          progressionForWorld(levels, 'green_valley', confirmed: true);
      expect(progress.completed, 2);
      expect(progress.total, 3);
      expect(progress.stars, 5);
      expect(progress.maxStars, 9);
      expect(progress.percent, 66);
      expect(progress.starPercent, 55);
      expect(progress.remaining, 1);
      expect(progress.isComplete, isFalse);
      expect(
          progressionForChapter(levels, 'green_valley', confirmed: true)
              .percent,
          66);
      expect(progressionOverall(levels, confirmed: true).total, 4);
    });

    test('100% only when truly complete; empty/unconfirmed are 0', () {
      final almost = [
        for (var i = 0; i < 200; i++)
          lvl('l$i', position: i + 1, bestStars: i == 0 ? 0 : 1),
      ];
      final progress =
          progressionForWorld(almost, 'green_valley', confirmed: true);
      expect(progress.percent, 99); // never a rounded-up 100
      expect(progress.isComplete, isFalse);

      final full = [lvl('a', bestStars: 1), lvl('b', position: 2, bestStars: 1)];
      final done = progressionForWorld(full, 'green_valley', confirmed: true);
      expect(done.percent, 100); // 1-star completions still complete a world
      expect(done.isComplete, isTrue);
      expect(done.starPercent, 33);

      final empty = progressionForWorld(const [], 'green_valley',
          confirmed: true);
      expect(empty.percent, 0);
      expect(empty.isComplete, isFalse);

      final stale = progressionForWorld(full, 'green_valley',
          confirmed: false);
      expect(stale.percent, 0);
      expect(stale.isComplete, isFalse);
    });

    test('zero-star picture rows never count as completed', () {
      final ids = completedLevelIdsFromPictures([
        {'level_id': 'a', 'best_stars': 1},
        {'level_id': 'b', 'best_stars': 0},
        {'level_id': 'c'},
        {'best_stars': 3},
        'garbage',
        {'level_id': 'd', 'best_stars': '2'},
      ]);
      expect(ids, {'a', 'd'});
    });
  });
}
