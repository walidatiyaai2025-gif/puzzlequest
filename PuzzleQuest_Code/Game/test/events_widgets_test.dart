import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/events/events.dart';

// Written but NOT run in the worker environment (no Flutter/Dart); CI must
// run it. Tickers are disabled so no timers leak into the test binding.
void main() {
  final now = DateTime(2026, 12, 29, 12);
  final event = GameEvent(
    id: 'winter',
    titleAr: 'مهرجان الشتاء',
    subtitleAr: 'اجمع النجوم',
    kind: GameEventKind.limited,
    startsAt: DateTime(2026, 12, 28),
    endsAt: DateTime(2027, 1, 2),
    rewardLabelAr: 'حتى 500 عملة',
  );

  Widget wrap(Widget child) => MaterialApp(home: child);

  // Tall surface so ListView children (grid, tier rows) all build.
  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  testWidgets('calendar shows month, today and event row; tap fires',
      (tester) async {
    tall(tester);
    GameEvent? tapped;
    await tester.pumpWidget(wrap(EventCalendarScreen(
      events: [event],
      today: now,
      onEventTap: (e) => tapped = e,
    )));
    expect(find.text('تقويم الفعاليات'), findsOneWidget);
    expect(find.text('ديسمبر 2026'), findsOneWidget);
    expect(find.byKey(const Key('events-day-2026-12-29')), findsOneWidget);
    expect(find.text('مهرجان الشتاء'), findsOneWidget);
    await tester.tap(find.text('مهرجان الشتاء'));
    expect(tapped?.id, 'winter');
    // Next month navigation (RTL: chevron_left button keyed next).
    await tester.tap(find.byKey(const Key('events-next-month')));
    await tester.pump();
    expect(find.text('يناير 2027'), findsOneWidget);
  });

  testWidgets('season pass: claim glow button fires callback, premium locked',
      (tester) async {
    tall(tester);
    SeasonTier? claimedTier;
    bool? claimedPremium;
    final state = SeasonPassState(
      seasonTitleAr: 'موسم الشتاء',
      endsAt: DateTime(2027, 1, 31),
      currentXp: 250,
      premiumOwned: false,
      tiers: const [
        SeasonTier(
          tier: 1,
          xpRequired: 100,
          freeReward: SeasonReward(kind: SeasonRewardKind.coins, amount: 50),
          premiumReward: SeasonReward(kind: SeasonRewardKind.gems, amount: 5),
        ),
        SeasonTier(
          tier: 2,
          xpRequired: 300,
          freeReward: SeasonReward(kind: SeasonRewardKind.hints, amount: 1),
          premiumReward:
              SeasonReward(kind: SeasonRewardKind.coins, amount: 200),
        ),
      ],
    );
    await tester.pumpWidget(wrap(SeasonPassScreen(
      state: state,
      now: now,
      onClaim: (tier, premium) {
        claimedTier = tier;
        claimedPremium = premium;
      },
    )));
    expect(find.text('المسار المجاني'), findsOneWidget);
    expect(find.text('المسار المميز'), findsOneWidget);
    expect(find.byKey(const Key('season-xp-progress')), findsOneWidget);
    expect(find.text('مميز'), findsWidgets);
    await tester.tap(find.byKey(const Key('season-claim-1-free')));
    expect(claimedTier?.tier, 1);
    expect(claimedPremium, isFalse);
  });

  testWidgets('limited banner + detail sheet join callback', (tester) async {
    tall(tester);
    var joined = false;
    await tester.pumpWidget(wrap(Scaffold(
      body: Column(
        children: [
          LimitedEventBanner(event: event, now: () => now, tick: false),
          LimitedEventDetailSheet(
            event: event,
            now: () => now,
            tick: false,
            rewardLinesAr: const ['المركز الأول: 1000 عملة'],
            onJoin: () => joined = true,
          ),
        ],
      ),
    )));
    expect(find.text('مهرجان الشتاء'), findsNWidgets(2));
    expect(find.textContaining('ينتهي خلال'), findsWidgets);
    await tester.tap(find.byKey(const Key('limited-join-winter')));
    expect(joined, isTrue);
  });

  testWidgets('double coins banner active vs chip hidden when off',
      (tester) async {
    tall(tester);
    final active = DoubleCoinsState(
      multiplier: 2,
      startsAt: DateTime(2026, 12, 25),
      endsAt: DateTime(2026, 12, 30),
    );
    await tester.pumpWidget(wrap(Scaffold(
      body: Column(
        children: [
          DoubleCoinsBanner(state: active, now: now),
          DoubleCoinsChip(state: active, now: now),
        ],
      ),
    )));
    expect(find.byKey(const Key('double-coins-banner')), findsOneWidget);
    expect(find.byKey(const Key('double-coins-chip')), findsOneWidget);
    expect(find.text('×2'), findsOneWidget);

    final off = DoubleCoinsState(
      multiplier: 2,
      startsAt: DateTime(2026, 12, 20),
      endsAt: DateTime(2026, 12, 21),
    );
    await tester.pumpWidget(
        wrap(Scaffold(body: DoubleCoinsChip(state: off, now: now))));
    expect(find.byKey(const Key('double-coins-chip')), findsNothing);
  });

  testWidgets('rush shell: start, place via actions, HUD updates',
      (tester) async {
    tall(tester);
    RushActions? actions;
    await tester.pumpWidget(wrap(PuzzleRushScreen(
      now: () => now,
      puzzleBuilder: (context, a) {
        actions = a;
        return const Center(child: Text('لوحة اللغز'));
      },
    )));
    expect(find.text('ابدأ السباق'), findsOneWidget);
    await tester.tap(find.byKey(const Key('rush-start')));
    await tester.pump();
    expect(find.text('لوحة اللغز'), findsOneWidget);
    expect(find.byKey(const Key('rush-timer-bar')), findsOneWidget);
    expect(actions!.placePiece(), 100);
    await tester.pump();
    expect(find.text('100'), findsOneWidget); // score HUD
    // Dispose to cancel the shell ticker.
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
