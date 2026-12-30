import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/variety/variety.dart';

// Written but NOT run in the worker environment (no Flutter/Dart); CI
// must run it. Display policy only — the server owns every reward.
void main() {
  Map<String, dynamic> attemptRaw() => {
        'eligible': true,
        'golden_piece_id': 'piece_003',
        'golden_placed': false,
        'mystery': {
          'threshold_pieces': 8,
          'placed_pieces': 4,
          'claimable': false,
          'claimed': false,
        },
        'bonuses': {
          'golden': {'score_bonus': 100, 'coins': 25},
          'combo': {'score_bonus': 45, 'coins': 6},
        },
        'adaptive': {'stuck': false, 'assists_used': 0, 'assists_max': 2,
            'offer_available': false},
      };

  test('attempt view parses golden, mystery progress and bonuses', () {
    final view = VarietyAttemptView(attemptRaw());
    expect(view.present, isTrue);
    expect(view.eligible, isTrue);
    expect(view.goldenPieceId, 'piece_003');
    expect(view.mysteryProgress, 0.5);
    expect(view.mysteryClaimable, isFalse);
    expect(view.totalBonusCoins, 31);
    expect(VarietyAttemptView(null).present, isFalse);
    expect(VarietyAttemptView(const {}).goldenPieceId, isNull);
  });

  test('combo multiplier and stuck prompt timing', () {
    expect(varietyComboMultiplier(1), 1);
    expect(varietyComboMultiplier(3), 3);
    expect(varietyComboMultiplier(99), 5);
    expect(
        varietyStuckDue(sinceLastPlacementMs: 46000, placed: 2, pieceCount: 16),
        isTrue);
    expect(
        varietyStuckDue(sinceLastPlacementMs: 10000, placed: 2, pieceCount: 16),
        isFalse);
    expect(
        varietyStuckDue(sinceLastPlacementMs: 99000, placed: 16, pieceCount: 16),
        isFalse);
  });

  test('album, building and home summary parse server payloads', () {
    final world = VarietyAlbumWorld.fromJson({
      'world_id': 'green_valley',
      'title': {'ar': 'الوادي الأخضر', 'en': 'Green Valley'},
      'owned': 1,
      'golden': 1,
      'total': 5,
      'complete': false,
      'reward_claimable': false,
      'reward_claimed': false,
      'stickers': [
        {'level_id': 'l1', 'display_code': '1-1', 'title': {'ar': 'بيت'},
            'owned': true, 'tier': 3},
        {'level_id': 'l2', 'display_code': '1-2', 'title': {},
            'owned': false, 'tier': 0},
      ],
    });
    expect(world.progress, 0.2);
    expect(world.stickers.first.golden, isTrue);
    expect(world.stickers.last.owned, isFalse);

    final building = VarietyBuilding.fromJson({
      'id': 'cottage',
      'stage': 0,
      'next': {'to_stage': 1, 'price_coins': 100, 'stars_required': 1,
          'stars_met': true, 'level_completed': true, 'eligible': true},
    });
    expect(building.nextStage, 1);
    expect(building.eligible, isTrue);
    expect(VarietyBuilding.fromJson({'id': 'x', 'stage': 4, 'next': null})
        .nextStage, isNull);

    final summary = VarietyHomeSummary({
      'enabled': true,
      'album': {'total_owned': 3, 'total_stickers': 10,
          'claimable_worlds': ['green_valley']},
      'village': {'total_stars': 9},
    });
    expect(summary.hasClaimable, isTrue);
    expect(summary.totalStars, 9);
  });

  testWidgets('banner shows golden + mystery and claim tap fires',
      (tester) async {
    var claimed = false;
    final raw = attemptRaw();
    (raw['mystery'] as Map<String, dynamic>)['claimable'] = true;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: VarietyBanner(
          view: VarietyAttemptView(raw),
          arabic: true,
          onClaimMystery: () => claimed = true,
        ),
      ),
    ));
    expect(find.textContaining('القطعة الذهبية'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('variety-mystery-claim')));
    expect(claimed, isTrue);
  });

  testWidgets('banner hides for ineligible attempts; stuck offer actions',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: VarietyBanner(
          view: VarietyAttemptView(const {'eligible': false}),
          arabic: true,
        ),
      ),
    ));
    expect(find.byType(Container), findsNothing);

    var action = '';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: VarietyStuckOffer(
          arabic: true,
          onHint: () => action = 'hint',
          onTray: () => action = 'tray',
          onDismiss: () => action = 'later',
        ),
      ),
    ));
    expect(find.textContaining('مساعدة مجانية'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('variety-assist-tray')));
    expect(action, 'tray');
  });
}
