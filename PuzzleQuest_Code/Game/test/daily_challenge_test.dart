import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/daily_challenge_policy.dart';

// Pure display policy only — the server owns every reward. Optional
// hooks (difficulties/calendar/missions) must parse when sent and stay
// empty when absent: the client never invents rows.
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
        'streak_bonus': {'coins_per_day': 10, 'cap_coins': 100},
        'next_reset_at': '2026-12-30T00:00:00Z',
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
    expect(view.streakBonusCoinsPerDay, 10);
    expect(view.streakBonusCapCoins, 100);
    expect(view.nextResetAt, DateTime.utc(2026, 12, 30));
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

  test('claimable flag is ignored unless completed; unknown state flagged', () {
    final playing = DailyChallengeView(
        state(entry: {'state': 'playing', 'claimable': true}));
    expect(playing.claimable, isFalse);
    final weird =
        DailyChallengeView(state(entry: {'state': 'mystery_state'}));
    expect(weird.unknownEntryState, isTrue);
    expect(weird.notStarted, isFalse);
    final unconfirmed =
        DailyChallengeView(state(entry: {'state': 'completed'}));
    expect(unconfirmed.claimable, isFalse);
    expect(unconfirmed.claimed, isFalse);
  });

  test('disabled or unavailable challenge is not playable', () {
    final view = DailyChallengeView({'enabled': false, 'available': false});
    expect(view.available, isFalse);
    expect(view.notStarted, isFalse);
  });

  test('next streak day derives from streak when server omits it', () {
    final view = DailyChallengeView(
        {'enabled': true, 'available': true, 'streak_days': 5});
    expect(view.nextStreakDay, 6);
    expect(DailyChallengeView(state()).nextStreakDay, 3);
  });

  test('pending claim dates validated, deduped, sorted, today excluded', () {
    final view = DailyChallengeView({
      'date_utc': '2026-12-29',
      'pending_claim_dates': [
        '2026-12-27',
        '2026-12-29',
        '2026-12-28',
        '2026-12-28',
        'not-a-date',
        '',
      ],
    });
    expect(view.pendingClaimDates, ['2026-12-28', '2026-12-27']);
  });

  test('difficulty derives from piece count (16/36/64/100)', () {
    expect(dailyDifficultyForPieces(16), DailyDifficulty.easy);
    expect(dailyDifficultyForPieces(36), DailyDifficulty.medium);
    expect(dailyDifficultyForPieces(64), DailyDifficulty.hard);
    expect(dailyDifficultyForPieces(100), DailyDifficulty.hard);
    expect(dailyDifficultyForPieces(0), DailyDifficulty.unknown);
    expect(dailyDifficultyLabel(DailyDifficulty.easy, true), 'سهل');
    expect(dailyDifficultyLabel(DailyDifficulty.hard, false), 'Hard');
    expect(DailyChallengeView(state()).levelDifficulty,
        DailyDifficulty.easy);
  });

  test('server difficulties parse ordered, deduped, playable-gated', () {
    final view = DailyChallengeView({
      ...state(),
      'difficulties': [
        {'key': 'hard', 'level_id': 'level_h', 'piece_count': 64},
        {'key': 'easy', 'level_id': 'level_e', 'piece_count': 16},
        {'key': 'easy', 'level_id': 'level_dup', 'piece_count': 16},
        {
          'key': 'medium',
          'level': {'id': 'level_m', 'piece_count': 36},
          'state': 'completed',
        },
        {'key': 'bogus'},
      ],
    });
    expect(view.hasDifficultyChoice, isTrue);
    expect(view.difficulties.map((o) => o.key),
        ['easy', 'medium', 'hard']);
    expect(view.difficulties.first.levelId, 'level_e');
    expect(view.difficulties[1].playable, isFalse); // completed
    expect(view.difficulties[2].playable, isTrue);
    // Default = the server-picked level's difficulty (easy here).
    expect(view.defaultDifficultyOption?.key, 'easy');
  });

  test('no difficulties/calendar/missions sent means none invented', () {
    final view = DailyChallengeView(state());
    expect(view.difficulties, isEmpty);
    expect(view.hasDifficultyChoice, isFalse);
    expect(view.calendarDays, isEmpty);
    expect(view.missionHooks, isEmpty);
  });

  test('streak calendar parses, normalizes, sorts, caps at 14', () {
    final view = DailyChallengeView({
      ...state(),
      'calendar': [
        {'date_utc': '2026-12-29', 'state': 'playing'},
        {'date_utc': '2026-12-27', 'claimed': true},
        {'date_utc': '2026-12-28', 'state': 'missed'},
        {'date_utc': 'garbage', 'state': 'completed'},
        for (var d = 1; d <= 20; d++)
          {
            'date_utc': '2026-11-${d.toString().padLeft(2, '0')}',
            'completed': true,
          },
      ],
    });
    final days = view.calendarDays;
    expect(days.length, 14);
    expect(days.last.dateUtc, '2026-12-29');
    expect(days.last.status, 'today');
    expect(days.last.isToday, isTrue);
    expect(days[days.length - 2].status, 'missed');
    expect(days[days.length - 3].status, 'claimed');
    expect(days[days.length - 3].done, isTrue);
  });

  test('unified-streak calendar map shape windows around today', () {
    final view = DailyChallengeView({
      ...state(),
      'calendar': {
        'month': '2026-12',
        'today': '2026-12-29',
        'days': [
          for (var d = 1; d <= 31; d++)
            {
              'date': '2026-12-${d.toString().padLeft(2, '0')}',
              'state': d < 29
                  ? 'active'
                  : d == 29
                      ? 'today_pending'
                      : 'future',
              'is_today': d == 29,
            },
        ],
      },
    });
    final days = view.calendarDays;
    expect(days.length, 14);
    // Only 2 future days exist in December, so the 14-day window
    // extends one extra day back and today sits at index 11.
    expect(days[11].dateUtc, '2026-12-29');
    expect(days[11].status, 'today');
    expect(days.first.status, 'completed'); // active
    expect(days.last.status, 'upcoming'); // future, only 2 ahead
  });

  test('mission hooks parse progress, claimable and localized title', () {
    final view = DailyChallengeView({
      ...state(),
      'mission_hooks': [
        {
          'id': 'daily_finish',
          'name': {'ar': 'أكمل تحدي اليوم', 'en': 'Finish the daily'},
          'progress': 1,
          'target': 1,
          'claimable': true,
          'reward': {'coins': 50},
        },
        {'id': 'daily_finish', 'name': 'duplicate'},
        {'progress': 3}, // no id/title: dropped, not invented
      ],
    });
    expect(view.missionHooks.length, 1);
    final hook = view.missionHooks.single;
    expect(hook.claimable, isTrue);
    expect(hook.fraction, 1.0);
    expect(hook.title['en'], 'Finish the daily');
  });

  test('elapsed and reward labels', () {
    expect(formatDailyElapsed(0), '0:00');
    expect(formatDailyElapsed(61000), '1:01');
    expect(formatDailyElapsed(240000), '4:00');
    expect(formatDailyElapsed(-5000), '0:00');
    expect(dailyRewardLabel({'coins': 300, 'hints': 2}, true),
        '300 عملة + 2 تلميح');
    expect(dailyRewardLabel({'coins': 100, 'hints': 0}, false), '100 coins');
    expect(dailyRewardLabel({'coins': 1, 'hints': 1}, false),
        '1 coin + 1 hint');
    expect(dailyRewardLabel({}, true), '');
    expect(dailyRewardLabel({}, false), '');
  });
}
