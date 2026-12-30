import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/ad_policy.dart';
import 'package:puzzlequest_game/features/shop/monetization.dart';

Map<String, dynamic> stateJson({bool owned = false, bool comeback = false}) => {
      'enabled': true,
      'real_money_purchases': false,
      'piggy': {
        'stored_coins': 250, 'capacity': 1000, 'min_break_coins': 200,
        'can_break': true,
      },
      'starter': {
        'eligible': true, 'reason': null, 'price_coins': 350,
        'window_ends_at':
            DateTime.now().add(const Duration(hours: 30)).toIso8601String(),
      },
      'remove_ads': {'owned': owned, 'price_coins': 4500},
      'rewarded': {
        'daily_cap': 30, 'remaining_today': 27, 'cooldown_seconds': 20,
      },
      'comeback': {
        'eligible': comeback, 'coins': 300, 'hints': 2,
        'expires_at':
            DateTime.now().add(const Duration(hours: 40)).toIso8601String(),
      },
    };

void main() {
  test('parses server monetization state verbatim', () {
    final s = MonetizationState.fromJson(stateJson());
    expect(s.enabled, isTrue);
    expect(s.piggyStored, 250);
    expect(s.piggyFill, 0.25);
    expect(s.starterPriceCoins, 350);
    expect(s.removeAdsPriceCoins, 4500);
    expect(s.rewardedRemainingToday, 27);
  });

  testWidgets('shop section is Arabic RTL with honest clarity copy',
      (tester) async {
    var broke = 0, boughtRemoveAds = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: MonetizationSection(
            state: MonetizationState.fromJson(stateJson()),
            onBreakPiggy: () => broke++,
            onBuyRemoveAds: () => boughtRemoveAds++,
          ),
        ),
      ),
    ));
    expect(find.text('حصّالة العملات'), findsOneWidget);
    expect(find.textContaining('فتحها مجاني تمامًا'), findsOneWidget);
    expect(find.textContaining('بدون اشتراك'), findsOneWidget);
    expect(find.textContaining('لن تُخصم منك أي نقود حقيقية'), findsOneWidget);
    expect(find.textContaining('اختيارية دائمًا'), findsOneWidget);
    await tester.tap(find.textContaining('فتح الحصّالة مجانًا'));
    await tester.tap(find.text('شراء بـ 4500 عملة'));
    expect(broke, 1);
    expect(boughtRemoveAds, 1);
  });

  testWidgets('owned remove-ads shows owned state and disables purchase',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: MonetizationSection(
              state: MonetizationState.fromJson(stateJson(owned: true))),
        ),
      ),
    ));
    expect(find.text('مملوكة ✓'), findsOneWidget);
    expect(find.textContaining('لا بانر ولا إعلانات بينية'), findsOneWidget);
    final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'مملوكة ✓'));
    expect(button.onPressed, isNull);
  });

  testWidgets('home banner only when gift or breakable piggy waits',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MonetizationHomeBanner(
            state: MonetizationState.fromJson(stateJson(comeback: true))),
      ),
    ));
    expect(find.byKey(const ValueKey('monetization-home-banner')),
        findsOneWidget);
    expect(find.textContaining('هدية عودة'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
          body: MonetizationHomeBanner(state: MonetizationState())),
    ));
    expect(find.byKey(const ValueKey('monetization-home-banner')),
        findsNothing);
  });

  test('remove-ads entitlement suppresses banner/interstitial only', () {
    final policy = PuzzleAdPolicy.instance;
    policy.applyMonetizationState(stateJson(owned: true));
    expect(policy.removeAdsOwned, isTrue);
    expect(policy.unit('banner'), isNull);
    expect(policy.unit('interstitial'), isNull);
    policy.applyMonetizationState(stateJson());
    expect(policy.removeAdsOwned, isFalse);
  });

  test('starter reasons explain timing honestly', () {
    expect(starterReasonAr('awaiting_first_completion'),
        contains('أول لغز'));
    expect(starterReasonAr('declined'), contains('لن تظهر مجددًا'));
    expect(starterReasonAr(null), '');
  });
}
