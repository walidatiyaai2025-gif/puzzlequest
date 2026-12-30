import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/events/events_models.dart';
import 'package:puzzlequest_game/features/profile/profile_models.dart';
import 'package:puzzlequest_game/features/server_data/server_data.dart';
import 'package:puzzlequest_game/features/shop/shop_models.dart';
import 'package:puzzlequest_game/features/social/social_models.dart';

void main() {
  group('shop catalog parser', () {
    final json = <String, dynamic>{
      'offers': [
        {
          'id': 'hint_pack',
          'title_ar': 'تلميح إضافي',
          'price_coins': 100,
          'grants': {'hints': 1},
          'eligible': true,
          'owned': false,
        },
        {
          'id': 'starter_pack',
          'title_ar': 'حزمة البداية',
          'price_coins': 350,
          'grants': {'hints': 5, 'full_image_uses': 1},
          'eligible': true,
          'owned': false,
          'window_ends_at':
              DateTime.now().add(const Duration(days: 2)).toIso8601String(),
        },
        {
          'id': 'remove_ads',
          'title_ar': 'إزالة الإعلانات',
          'price_coins': 4500,
          'grants': <String, dynamic>{},
          'eligible': true,
          'owned': false,
        },
      ],
      'piggy': {'stored_coins': 320, 'capacity': 1000},
      'remove_ads': {'owned': false, 'price_coins': 4500},
      'wallet_history': [
        {
          'id': 'a',
          'reference': 'purchase:op1',
          'delta': {'coins': -100, 'hints': 1},
          'created_at': '2026-12-30T10:00:00Z',
        },
      ],
    };

    test('maps real offers only: no placeholder, no gems, coin prices', () {
      final catalog = shopCatalogFromServer(json);
      expect(catalog.isPlaceholder, isFalse);
      expect(catalog.coinPacks, isEmpty);
      expect(catalog.heroBundles.single.id, 'starter_pack');
      expect(catalog.heroBundles.single.price.kind, ShopPriceKind.coins);
      expect(catalog.heroBundles.single.price.amount, 350);
      expect(catalog.limitedOffers.single.id, 'starter_pack');
      expect(catalog.gemPacks.single.currency, ShopCurrency.hints);
      expect(catalog.gemPacks.single.price.amount, 100);
      expect(catalog.piggyBank?.storedCoins, 320);
      expect(catalog.removeAds?.owned, isFalse);
      expect(catalog.removeAds?.price.amount, 4500);
    });

    test('ineligible starter is hidden, not shown as purchasable', () {
      final copy = Map<String, dynamic>.from(json);
      copy['offers'] = [
        for (final o in (json['offers'] as List).cast<Map<String, dynamic>>())
          {...o, if (o['id'] == 'starter_pack') 'eligible': false},
      ];
      final catalog = shopCatalogFromServer(copy);
      expect(catalog.heroBundles, isEmpty);
      expect(catalog.limitedOffers, isEmpty);
    });

    test('wallet history keeps signed server deltas', () {
      final history = walletHistoryFromServer(json);
      expect(history.single.kind, WalletEntryKind.purchase);
      expect(history.single.deltaCoins, -100);
      expect(history.single.deltaGems, 1);
    });
  });

  test('achievements parser keeps progress, rarity and claim state', () {
    final rows = achievementsFromServer({
      'achievements': [
        {
          'id': 'first_steps',
          'title_ar': 'الخطوات الأولى',
          'description_ar': 'أكمل أول لغز',
          'glyph': 'puzzle',
          'rarity': 'common',
          'progress': 1,
          'target': 1,
          'reward_coins': 50,
          'claimed': false,
          'claimable': true,
        },
        {
          'id': 'crown_10000_coins',
          'title_ar': 'التاج الذهبي',
          'description_ar': '',
          'glyph': 'crown',
          'rarity': 'legendary',
          'progress': 400,
          'target': 10000,
          'reward_coins': 1000,
          'claimed': false,
          'claimable': false,
        },
      ],
    });
    expect(rows.first.state, AchievementState.claimReady);
    expect(rows.first.rewardLabel, '50 عملة');
    expect(rows.last.rarity, BadgeRarity.legendary);
    expect(rows.last.state, AchievementState.inProgress);
  });

  test('events + season parsers keep server schedule and XP', () {
    final json = <String, dynamic>{
      'events': [
        {
          'id': 'weekend-2027-01-01',
          'kind': 'limited',
          'title_ar': 'مكافأة نهاية الأسبوع',
          'subtitle_ar': '',
          'reward_label_ar': '100 عملة',
          'starts_at': '2027-01-01T00:00:00Z',
          'ends_at': '2027-01-03T00:00:00Z',
          'claimable': true,
        },
      ],
      'season': {
        'id': 'season-2026-12-28',
        'title_ar': 'موسم الأسبوع',
        'ends_at': '2027-01-04T00:00:00Z',
        'xp': 60,
        'premium_owned': false,
        'tiers': [
          {
            'tier': 1,
            'xp_required': 20,
            'free_reward': {'coins': 50},
            'premium_reward': {'coins': 150},
            'free_claimed': true,
            'premium_claimed': false,
          },
          {
            'tier': 2,
            'xp_required': 50,
            'free_reward': {'hints': 1},
            'premium_reward': {'coins': 250},
            'free_claimed': false,
            'premium_claimed': false,
          },
        ],
      },
    };
    final events = eventsFromServer(json);
    expect(events.single.kind, GameEventKind.limited);
    expect(events.single.rewardLabelAr, '100 عملة');
    final season = seasonFromServer(json)!;
    expect(season.currentXp, 60);
    expect(season.currentTier, 2);
    expect(season.claimStateFor(season.tiers.first, premium: false),
        TierClaimState.claimed);
    expect(season.claimStateFor(season.tiers.last, premium: false),
        TierClaimState.claimable);
    expect(season.claimStateFor(season.tiers.last, premium: true),
        TierClaimState.premiumLocked);
  });

  test('social parser maps friends, gifts, challenges and league', () {
    final data = socialFromServer({
      'friends': [
        {
          'player_id': 7,
          'name': 'سارة',
          'online': true,
          'next_gift_at': null,
        },
      ],
      'gifts': [
        {
          'id': 'g1',
          'sender_name': 'سارة',
          'coins': 25,
          'claimed': false,
        },
      ],
      'challenges': [
        {
          'id': 'c1',
          'state': 'pending',
          'creator_id': 7,
          'opponent_id': 3,
          'display_code': '1-6',
          'winner_id': null,
          'participants': [
            {
              'player': {'player_id': 7, 'name': 'سارة'},
              'score': null,
            },
            {
              'player': {'player_id': 3, 'name': 'أنا'},
              'score': null,
            },
          ],
        },
      ],
      'league': {
        'name_ar': 'دوري الأسبوع',
        'promotion_count': 5,
        'demotion_count': 5,
        'rows': [
          {'player_id': 3, 'name': 'أنا', 'rank': 2, 'score': 900},
          {'player_id': 7, 'name': 'سارة', 'rank': 1, 'score': 1200},
        ],
      },
      'badge_count': 2,
    }, 3);
    expect(data.friends.single.name, 'سارة');
    expect(data.friends.single.canReceiveGift(DateTime.now()), isTrue);
    expect(data.gifts.single.amountLabel, '25 عملة');
    expect(data.challenges.single.isActionable, isTrue);
    expect(data.challenges.single.opponentName, 'سارة');
    expect(data.leagueEntries.first.isMe, isTrue);
    expect(data.badgeCount, 2);
  });

  test('retention parser keeps server flags only', () {
    final data = RetentionData.fromJson({
      'daily_reward': {'claimed_today': false, 'next_day': 3},
      'wheel': {'free_spin_available': true, 'streak_days': 4},
      'missions': [{}, {}],
      'missions_claimable': 1,
      'daily_challenge': {
        'available': true,
        'entry': {'state': ''},
      },
      'achievements_claimable': 2,
      'weekend_claimable': true,
      'season': {'title_ar': 'موسم الأسبوع', 'xp': 60},
      'badge_count': 5,
    });
    expect(data.dailyClaimedToday, isFalse);
    expect(data.streakDays, 4);
    expect(data.missionsTotal, 2);
    expect(data.badgeCount, 5);
  });

  testWidgets('retention hub renders Arabic RTL tiles and routes taps',
      (tester) async {
    var wheelTaps = 0;
    await tester.pumpWidget(MaterialApp(
      home: RetentionScreen(
        data: const RetentionData(
          dailyClaimedToday: false,
          dailyNextDay: 2,
          wheelFreeSpin: true,
          streakDays: 3,
          missionsClaimable: 1,
          missionsTotal: 5,
          weekendClaimable: true,
        ),
        onWheel: () => wheelTaps++,
      ),
    ));
    await tester.pump();
    expect(find.text('مركز المكافآت'), findsOneWidget);
    expect(find.byKey(const ValueKey('retention-daily-reward')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('retention-weekend')), findsOneWidget);
    final directionality = tester.widget<Directionality>(
        find.ancestor(
            of: find.text('مركز المكافآت'),
            matching: find.byType(Directionality)).first);
    expect(directionality.textDirection, TextDirection.rtl);
    await tester.tap(find.byKey(const ValueKey('retention-wheel')));
    await tester.pump();
    expect(wheelTaps, 1);
  });
}
