import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/social_policy.dart';

// Written but NOT run in the worker environment (no Flutter/Dart); CI
// must run it. Pure display policy only — the server owns every reward.
void main() {
  SocialView view() => const SocialView(
        board: {
          'rows': [
            {'player_id': 2, 'name': 'Beta', 'rank': 1, 'score': 1500},
            {'player_id': 1, 'name': 'Alpha', 'rank': 2, 'score': 1000,
              'is_me': true},
          ],
          'me': {'player_id': 1, 'rank': 2, 'score': 1000},
          'friends_count': 1,
        },
        gifts: {
          'amounts': {'coins': 20, 'hints': 1},
          'remaining_today': 3,
          'sent_to': [
            {'player_id': 9, 'kind': 'coins'},
          ],
        },
        clubState: {
          'club': {
            'name': 'نادي الأبطال',
            'code': 'ABCD2345',
            'members': [
              {'player_id': 1, 'role': 'owner', 'weekly_score': 80},
            ],
            'weekly_goal': {
              'progress_score': 130, 'goal_score': 100, 'percent': 100,
              'reached': true, 'claimable': true, 'claimed': false,
              'my_contribution': 80,
            },
          },
        },
      );

  test('board, gift and club state parse from server payloads', () {
    final v = view();
    expect(v.rows.length, 2);
    expect(v.me['rank'], 2);
    expect(v.friendsCount, 1);
    expect(v.giftCoins, 20);
    expect(v.giftHints, 1);
    expect(v.canGift(2), isTrue);
    expect(v.canGift(9), isFalse); // already gifted today
    expect(v.inClub, isTrue);
    expect(v.clubMembers.single['role'], 'owner');
    expect(v.goalReached, isTrue);
    expect(v.goalClaimable, isTrue);
    expect(v.goalPercent, 100);
  });

  test('no gifts remaining disables every gift button', () {
    const v = SocialView(gifts: {'remaining_today': 0, 'sent_to': []});
    expect(v.canGift(2), isFalse);
    expect(const SocialView().inClub, isFalse);
    expect(const SocialView().goalClaimable, isFalse);
  });

  test('rank labels and race clock', () {
    expect(rankLabel(1), '🥇');
    expect(rankLabel(3), '🥉');
    expect(rankLabel(7), '#7');
    expect(formatRaceClock(65000), '1:05');
    expect(formatRaceClock(0), '0:00');
    expect(formatRaceClock(null), '—');
  });

  test('share card lines use only server numbers, Arabic and English', () {
    final card = {
      'kind': 'challenge', 'outcome': 'win',
      'player_name': 'Alpha', 'opponent_name': 'Beta',
      'my_score': 1200, 'opponent_score': 900,
      'my_elapsed_ms': 65000, 'opponent_elapsed_ms': 80000,
      'reward_coins': 60,
    };
    final ar = shareCardLines(card, true);
    expect(ar.first, contains('فزت'));
    expect(ar.join('\n'), contains('1200'));
    expect(ar.join('\n'), contains('1:05'));
    expect(ar.join('\n'), contains('60'));
    final en = shareCardLines(card, false);
    expect(en.first, contains('won'));
    // Missing server numbers render as —, never an invented 0 result.
    final sparse = shareCardLines(
        {'kind': 'challenge', 'outcome': 'draw'}, true);
    expect(sparse.join('\n'), contains('—'));
    expect(sparse.join('\n'), isNot(contains('المكافأة')));
    final weekly = shareCardLines(
        {'kind': 'weekly_friends', 'rank': 1, 'score': 700,
          'stars': 9, 'stages': 3}, true);
    expect(weekly.join('\n'), contains('#1'));
    expect(weekly.join('\n'), contains('700'));
  });
}
