import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/events/events_models.dart';
import 'package:puzzlequest_game/features/social/retention_social_api.dart';
import 'package:puzzlequest_game/features/social/social_models.dart';

/// Payload shapes mirror backend docs/33 exactly; if a key changes on
/// either side this test is the tripwire.
void main() {
  test('gifts/league/club map server payloads to hub models', () {
    final gifts = giftsFromJson({
      'gifts': [
        {
          'id': 'g1',
          'sender_name': 'ليلى',
          'kind': 'coins',
          'amount': 50,
          'amount_label_ar': '50 عملة',
          'claimed': false,
        }
      ]
    });
    expect(gifts.single.kind, SocialGiftKind.coins);
    expect(gifts.single.amountLabel, '50 عملة');
    expect(gifts.single.claimed, isFalse);

    final league = leagueFromJson({
      'league': {'id': 'gold', 'name_ar': 'الدوري الذهبي', 'tier': 2},
      'promotion_count': 5,
      'demotion_count': 5,
      'entries': [
        {
          'player_id': 7,
          'name': 'أنا',
          'rank': 2,
          'points': 900,
          'previous_rank': 4,
          'is_me': true,
        }
      ],
    });
    expect(league.config.leagueName, 'الدوري الذهبي');
    expect(league.entries.single.rankDelta, 2);
    expect(league.entries.single.isMe, isTrue);

    expect(clubFromJson({'club': null}), isNull);
    final club = clubFromJson({
      'club': {
        'id': 'c1',
        'name': 'نادي النجوم',
        'emblem': '🏰',
        'capacity': 30,
        'weekly_goal_points': 5000,
        'weekly_earned_points': 1500,
        'goal_reward_coins': 200,
        'members': [
          {
            'player_id': 7,
            'name': 'أنا',
            'level': 3,
            'weekly_points': 1500,
            'online': true,
            'is_me': true,
            'role': 'owner',
          }
        ],
      }
    });
    expect(club!.weeklyGoalProgress, closeTo(0.3, 0.001));
    expect(club.members.single.roleLabel, 'القائد');
  });

  test('events/season pass map server payloads to events models', () {
    final events = eventsFromJson({
      'events': [
        {
          'id': 'season_13',
          'kind': 'season',
          'title_ar': 'موسم جديد',
          'subtitle_ar': 'اجمع نقاط الخبرة',
          'reward_label_ar': 'مكافآت',
          'starts_at': '2026-12-28T00:00:00Z',
          'ends_at': '2027-01-25T00:00:00Z',
          'live': true,
        }
      ]
    });
    expect(events.single.kind, GameEventKind.season);
    expect(events.single.titleAr, 'موسم جديد');

    final pass = seasonPassFromJson({
      'season': 'season_13',
      'ends_at': '2027-01-25T00:00:00Z',
      'xp': 230,
      'premium_owned': false,
      'premium_price_coins': 2000,
      'tiers': [
        {
          'tier': 1,
          'xp_required': 100,
          'unlocked': true,
          'free': {
            'reward': {'coins': 50},
            'claimed': true,
            'claimable': false,
          },
          'premium': {
            'reward': {'coins': 150},
            'claimed': false,
            'claimable': false,
          },
        },
        {
          'tier': 2,
          'xp_required': 250,
          'unlocked': false,
          'free': {
            'reward': {'hints': 1},
            'claimed': false,
            'claimable': false,
          },
          'premium': {
            'reward': {'coins': 200},
            'claimed': false,
            'claimable': false,
          },
        },
      ],
    });
    expect(pass.currentXp, 230);
    expect(pass.currentTier, 1);
    expect(pass.tiers.first.freeReward.amount, 50);
    expect(pass.tiers[1].freeReward.kind, SeasonRewardKind.hints);
    expect(pass.claimableCount, 0);
  });
}
