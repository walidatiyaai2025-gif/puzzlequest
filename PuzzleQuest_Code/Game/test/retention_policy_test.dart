import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/retention_policy.dart';

void main() {
  final view = RetentionView({
    'streak': {
      'streak_days': 6, 'active_today': true, 'freezes': 1,
      'freeze_cap': 3, 'freeze_cost_coins': 150, 'repair': null,
    },
    'comeback': {
      'pending': true, 'tier_days': 7,
      'reward': {'coins': 500, 'hints': 2},
    },
    'league': {
      'enabled': true, 'division': 2, 'promote_top': 5,
      'relegate_bottom': 5,
      'divisions': [
        {'key': 'bronze', 'name_ar': 'البرونزي', 'name_en': 'Bronze'},
        {'key': 'silver', 'name_ar': 'الفضي', 'name_en': 'Silver'},
        {'key': 'gold', 'name_ar': 'الذهبي', 'name_en': 'Gold'},
      ],
      'rows': [],
    },
    'season': {
      'xp': 70, 'level': 2, 'active': true,
      'name_ar': 'موسم النيل الأول', 'name_en': 'First Nile Season',
      'levels': [
        {'level': 1, 'xp_required': 0, 'unlocked': true, 'claimed': true,
         'reward': {'coins': 50}},
        {'level': 2, 'xp_required': 50, 'unlocked': true, 'claimed': false,
         'reward': {'coins': 75, 'hints': 1}},
        {'level': 3, 'xp_required': 120, 'unlocked': false, 'claimed': false,
         'reward': {'coins': 100}},
      ],
    },
    'events': {
      'double_coins_weekend': {'active': true, 'multiplier': 2},
      'puzzle_rush': {
        'enabled': true, 'duration_minutes': 15, 'runs_today': 1,
        'max_runs_per_day': 3, 'active_run': null,
      },
    },
  });

  test('streak and comeback projection', () {
    expect(view.streakDays, 6);
    expect(view.activeToday, isTrue);
    expect(view.freezes, 1);
    expect(view.canBuyFreeze, isTrue);
    expect(view.repair, isNull);
    expect(view.comebackPending, isTrue);
    expect(view.comebackTierDays, 7);
    expect(retentionRewardLabel(view.comebackReward, true), '500 عملة + 2 تلميح');
    expect(retentionRewardLabel(view.comebackReward, false), '500 coins + 2 hints');
  });

  test('league division name and zones', () {
    expect(view.divisionName(true), 'الذهبي');
    expect(view.divisionName(false), 'Gold');
    expect(view.leagueZone(1, 30), 'promotion');
    expect(view.leagueZone(5, 30), 'promotion');
    expect(view.leagueZone(15, 30), 'safe');
    expect(view.leagueZone(26, 30), 'relegation');
    // Small cohorts never relegate.
    expect(view.leagueZone(9, 10), 'safe');
  });

  test('season xp to next level and events', () {
    expect(view.seasonLevel, 2);
    expect(view.xpToNextLevel, 50);
    expect(view.doubleCoinsActive, isTrue);
    expect(view.coinMultiplier, 2);
    expect(view.canStartRush, isTrue);
    expect(view.activeRun, isNull);
  });

  test('empty payload is safe', () {
    final empty = RetentionView({});
    expect(empty.streakDays, 0);
    expect(empty.comebackPending, isFalse);
    expect(empty.leagueEnabled, isFalse);
    expect(empty.xpToNextLevel, isNull);
    expect(retentionRewardLabel({}, true), '');
  });
}
