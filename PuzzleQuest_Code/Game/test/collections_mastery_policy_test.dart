import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/collections_mastery_policy.dart';

// Written but NOT run in the worker environment (no Flutter/Dart); CI
// must run it. Pure display policy only — the server owns earning,
// mastery points and the one-time badge claim stamp.
void main() {
  Map<String, dynamic> state() => {
        'albums': [
          {
            'world_id': 'green_valley',
            'collected': 3,
            'total': 5,
            'percent': 60,
            'complete': false,
            'next_level_id': 'level_004_sky_balloon',
          },
          {'world_id': 'snow_land', 'collected': 0, 'total': 0, 'percent': 0},
        ],
        'album_totals': {'collected': 3, 'total': 5, 'percent': 60},
        'mastery': {
          'levels': [
            {
              'level_id': 'green_valley_house_001',
              'points': 100,
              'tier': 'master',
              'no_hint': true,
              'piece_count': 36,
            },
          ],
          'total_points': 100,
          'master_levels': 1,
          'no_hint_levels': 1,
          'speed_levels': 1,
          'large_piece_levels': 1,
        },
        'badges': [
          {
            'id': 'no_hint_solver',
            'earned': true,
            'claimed': false,
            'claimable': true,
            'progress_current': 1,
            'progress_target': 1,
            'economic_reward': false,
          },
          {
            'id': 'album_master',
            'earned': false,
            'claimed': false,
            'claimable': false,
            'progress_current': 0,
            'progress_target': 1,
            'economic_reward': false,
          },
        ],
        'claimable_badge_ids': ['no_hint_solver'],
      };

  test('album and mastery totals come from server state', () {
    final view = CollectionsMasteryView(state());
    expect(view.collected, 3);
    expect(view.albumPercent, 60);
    expect(view.totalMasteryPoints, 100);
    expect(view.masterLevels, 1);
    expect(view.albumForWorld('green_valley')?['next_level_id'],
        'level_004_sky_balloon');
    expect(view.albumForWorld('missing'), isNull);
    expect(view.masteryForLevel('green_valley_house_001')?['points'], 100);
  });

  test('claimable badges are server-flagged only', () {
    final view = CollectionsMasteryView(state());
    expect(view.hasClaimableBadge, isTrue);
    expect(view.claimableBadgeIds, ['no_hint_solver']);
    expect(view.claimableBadges.single['id'], 'no_hint_solver');
    // Earned-but-claimed and unearned badges never become claimable here.
    final claimed = CollectionsMasteryView({
      'badges': [
        {'id': 'x', 'earned': true, 'claimed': true, 'claimable': false},
      ],
      'claimable_badge_ids': <String>[],
    });
    expect(claimed.hasClaimableBadge, isFalse);
  });

  test('fractions and labels handle empty albums', () {
    final view = CollectionsMasteryView(state());
    expect(albumFraction(view.albums.first), 0.6);
    expect(albumFraction(view.albums.last), 0);
    expect(albumProgressLabel(view.albums.first), '3 / 5 · 60%');
    expect(badgeFraction(view.badges.first), 1);
    expect(badgeFraction(view.badges.last), 0);
    final level = view.masteryLevels.single;
    expect(masteryTierLabel(level, false), 'Master');
    expect(masteryTierLabel(level, true), 'إتقان كامل');
    expect(masterySummaryLabel(level, false),
        'Master · 100 · no hints · 36 pieces');
  });

  test('empty state is safe', () {
    final view = CollectionsMasteryView(const {});
    expect(view.albums, isEmpty);
    expect(view.albumPercent, 0);
    expect(view.hasClaimableBadge, isFalse);
  });
}
