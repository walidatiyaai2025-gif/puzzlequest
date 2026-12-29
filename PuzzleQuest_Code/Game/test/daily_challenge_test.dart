import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/daily_challenge_policy.dart';

// Written but NOT run in the worker environment (no Flutter/Dart); CI
// must run it. Pure display policy only — the server owns every reward.
void main() {
  Map<String, dynamic> state({Map<String, dynamic>? entry}) => {
        'enabled': true,
        'available': true,
        'date_utc': '2026-12-29',
        'level': {'id': 'level_001', 'display_code': '1-1', 'piece_count': 16},
        'entry': entry,
        'streak_days': 2,
        'next_streak_day': 3,
        'wheel_streak_days': 5,
        'reward_tiers': [
          {'rating': 1, 'coins': 100, 'hints': 0},
          {'rating': 3, 'coins': 300, 'hints': 2},
        ],
        'pending_claim_dates': ['2026-12-28'],
      };

  test('not started is playable and guide tip is due', () {
    final view = DailyChallengeView(state());
    expect(view.available, isTrue);
    expect(view.notStarted, isTrue);
    expect(view.guideTipDue, isTrue);
    expect(view.claimable, isFalse);
    expect(view.streakDays, 2);
    expect(view.wheelStreakDays, 5);
    expect(view.pendingClaimDates, ['2026-12-28']);
  });

  test('playing/paused entries resume; completed claimable; timed out ends', () {
    expect(
        DailyChallengeView(state(entry: {'state': 'playing'})).resumable,
        isTrue);
    expect(
        DailyChallengeView(state(entry: {'state': 'paused'})).resumable,
        isTrue);
    final done = DailyChallengeView(
        state(entry: {'state': 'completed', 'claimable': true}));
    expect(done.completed, isTrue);
    expect(done.claimable, isTrue);
    expect(done.guideTipDue, isFalse);
    final out = DailyChallengeView(state(entry: {'state': 'timed_out'}));
    expect(out.timedOut, isTrue);
    expect(out.resumable, isFalse);
  });

  test('disabled or unavailable challenge is not playable', () {
    final view = DailyChallengeView({'enabled': false, 'available': false});
    expect(view.available, isFalse);
    expect(view.notStarted, isFalse);
  });

  test('elapsed and reward labels', () {
    expect(formatDailyElapsed(0), '0:00');
    expect(formatDailyElapsed(61000), '1:01');
    expect(formatDailyElapsed(240000), '4:00');
    expect(dailyRewardLabel({'coins': 300, 'hints': 2}, true),
        '300 عملة + 2 تلميح');
    expect(dailyRewardLabel({'coins': 100, 'hints': 0}, false), '100 coins');
  });
}
