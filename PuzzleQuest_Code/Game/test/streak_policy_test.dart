import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/streak_policy.dart';

// Pure display policy only — the server owns timezone, dates, streak
// counts and freeze balance. Nothing here reads the device clock.
void main() {
  Map<String, dynamic> state({
    String todayState = 'pending',
    bool atRisk = true,
    bool freezeAvailable = true,
  }) =>
      {
        'enabled': true,
        'timezone': 'Africa/Cairo',
        'timezone_confirmed': true,
        'local_date': '2026-12-04',
        'next_reset_at': '2026-12-04T22:00:00+00:00',
        'current_streak': 3,
        'longest_streak': 9,
        'last_active_date': '2026-12-02',
        'today_state': todayState,
        'at_risk': atRisk,
        'freeze_balance': 1,
        'freeze_cap': 3,
        'freeze_available': freezeAvailable,
        'freeze_for_date': '2026-12-03',
        'next_milestone_days': 7,
        'days_to_next_milestone': 4,
        'calendar': {
          'month': '2026-12',
          'timezone': 'Africa/Cairo',
          'today': '2026-12-04',
          'days': [
            {'date': '2026-12-01', 'weekday': 2, 'state': 'active', 'is_today': false},
            {'date': '2026-12-02', 'weekday': 3, 'state': 'active', 'is_today': false},
            {'date': '2026-12-03', 'weekday': 4, 'state': 'missed', 'is_today': false},
            {'date': '2026-12-04', 'weekday': 5, 'state': 'today_pending', 'is_today': true},
            {'date': '2026-12-05', 'weekday': 6, 'state': 'future', 'is_today': false},
          ],
        },
      };

  test('parses server payload verbatim', () {
    final view = StreakView(state());
    expect(view.enabled, isTrue);
    expect(view.timezone, 'Africa/Cairo');
    expect(view.localDate, '2026-12-04');
    expect(view.currentStreak, 3);
    expect(view.longestStreak, 9);
    expect(view.atRisk, isTrue);
    expect(view.todayDone, isFalse);
    expect(view.freezeAvailable, isTrue);
    expect(view.freezeForDate, '2026-12-03');
    expect(view.calendarMonth, '2026-12');
    expect(view.milestoneProgress, closeTo(3 / 7, 0.001));
  });

  test('calendar day states', () {
    final days = StreakView(state()).calendarDays;
    expect(days.map((d) => d.state),
        ['active', 'active', 'missed', 'today_pending', 'future']);
    expect(days[0].covered, isTrue);
    expect(days[2].missed, isTrue);
    expect(days[3].isToday, isTrue);
    expect(days[4].future, isTrue);
  });

  test('freeze button follows server flag only, never balance alone', () {
    expect(StreakView(state(freezeAvailable: false)).freezeAvailable, isFalse);
    expect(StreakView({'enabled': false, 'freeze_available': true}).freezeAvailable,
        isFalse);
  });

  test('headlines ar/en for at-risk, done and empty streaks', () {
    expect(StreakView(state()).headline(false), contains('at risk'));
    expect(StreakView(state()).headline(true), contains('في خطر'));
    final done = StreakView(state(todayState: 'active', atRisk: false));
    expect(done.todayDone, isTrue);
    expect(done.headline(false), contains('done for today'));
    expect(StreakView({'current_streak': 0}).headline(false),
        'Start your streak today');
    expect(StreakView(state()).freezeLabel(false), 'Streak freeze (1/3)');
    expect(StreakView(state()).milestoneLabel(false),
        'In 4 days: +1 freeze');
  });

  test('empty payload is safe', () {
    final view = StreakView({});
    expect(view.enabled, isFalse);
    expect(view.currentStreak, 0);
    expect(view.calendarDays, isEmpty);
    expect(view.milestoneProgress, 0);
  });
}
