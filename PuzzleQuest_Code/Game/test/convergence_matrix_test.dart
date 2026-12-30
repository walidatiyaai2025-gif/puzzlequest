// Convergence gate (PR #49): gap-focused tests only — small-screen Arabic
// RTL, offline journal partial acknowledgement, failure-haptics shape under
// reduced motion / lowest intensity, and social gift/league boundaries.
// Broader coverage lives in home_mega_home_test, haptics_*_test,
// shop_*_test, social_*_test, api_and_journal_test, reconnect_auto_sync_test.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:puzzlequest_game/core/life_motion_policy.dart';
import 'package:puzzlequest_game/core/models.dart';
import 'package:puzzlequest_game/core/offline_journal.dart';
import 'package:puzzlequest_game/core/theme.dart';
import 'package:puzzlequest_game/features/haptics/haptics.dart';
import 'package:puzzlequest_game/features/home/mega_home.dart';
import 'package:puzzlequest_game/features/shop/shop.dart';
import 'package:puzzlequest_game/features/social/social.dart';

void _viewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Widget _host(Widget child, {double textScale = 1.3}) => MaterialApp(
      theme: puzzleTheme(true),
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: inner!,
      ),
      home: Scaffold(body: child),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('small-screen Arabic RTL (no overflow, direction honoured)', () {
    testWidgets('mega home at 320x568, textScale 1.3, long Arabic name',
        (tester) async {
      _viewport(tester, const Size(320, 568));
      await tester.pumpWidget(_host(MegaHomeScreen(
        player: const MegaHomePlayer(
          name: 'وليد عبد الرحمن صاحب أطول اسم عربي ممكن',
          level: 7,
          xp: 40,
          xpForNextLevel: 100,
          coins: 12500,
          gems: 35,
        ),
        worlds: MegaHomeWorld.previewWorlds,
        daily: const MegaHomeDaily(
          wheelFreeSpin: true,
          missionsDone: 2,
          missionsTotal: 5,
          missionsClaimable: 1,
          streakDays: 4,
        ),
        reduceMotion: true,
        onQuickPlay: () {},
        onWheelTap: () {},
      )));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final dir = tester.widget<Directionality>(find
          .ancestor(
            of: find.byKey(const ValueKey('mega-home-carousel')),
            matching: find.byType(Directionality),
          )
          .first);
      expect(dir.textDirection, TextDirection.rtl);
      // Quick play stays reachable by scrolling, never clipped away.
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('mega-home-quick-play')), 120,
          scrollable: find.byType(Scrollable).first);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('social hub at 360x640, textScale 1.3', (tester) async {
      _viewport(tester, const Size(360, 640));
      await tester.pumpWidget(_host(SocialHubScreen(
        now: DateTime(2026, 12, 29, 12),
        quality: LifeQuality.still,
        friends: const [
          SocialFriend(id: 'f1', name: 'سارة محمد عبد الله', level: 12),
        ],
        gifts: const [SocialGift(id: 'g1', senderName: 'عمر')],
      )));
      await tester.pump();
      expect(tester.takeException(), isNull);
      for (final label in ['الأصدقاء', 'الهدايا', 'النادي', 'الدوري']) {
        expect(find.text(label), findsWidgets, reason: label);
      }
    });

    testWidgets('shop at 360x640, textScale 1.3 keeps placeholder honesty',
        (tester) async {
      _viewport(tester, const Size(360, 640));
      await tester.pumpWidget(_host(Directionality(
        textDirection: TextDirection.rtl,
        child: MegaShopScreen(
          catalog: ShopCatalog.placeholder(now: DateTime(2026, 12, 29)),
          balanceCoins: 0,
          balanceGems: 0,
          onPurchasePack: (_) {},
          onPurchaseBundle: (_) {},
          onPurchaseLimitedOffer: (_) {},
          onClaimPiggyBank: () async => false,
          onPurchaseRemoveAds: () {},
          reduceMotion: true,
          now: () => DateTime(2026, 12, 30),
        ),
      )));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('shop-placeholder-badge')),
          findsWidgets);
    });
  });

  group('offline placement journal queue', () {
    PuzzlePieceSpec piece(String id) => PuzzlePieceSpec(
        id: id, imagePath: '16_pieces/$id.png',
        target: const [0, 0, 100, 100], anchor: const [0, 0]);

    test('partial acknowledgement keeps unacked events and placed set',
        () async {
      SharedPreferences.setMockInitialValues({});
      final log = PlacementJournal('conv-partial');
      await log.add(piece('piece_000'));
      await log.add(piece('piece_001'));
      await log.add(piece('piece_000')); // duplicate drop: queued once
      expect(log.events, hasLength(2));
      final keptId = log.events[1]['event_id'];

      await log.acknowledgePieces({'piece_000'});
      expect(log.events, hasLength(1));
      expect(log.events.single['piece_id'], 'piece_001');
      // Placed pieces stay placed locally even after their event is acked,
      // so a reconnect can never re-offer an already-placed piece.
      expect(log.placed, containsAll(['piece_000', 'piece_001']));

      // Restore (app killed while offline) preserves the same event_id, so
      // the retry is idempotent server-side, never a second placement.
      final restored = await PlacementJournal.restore('conv-partial');
      expect(restored.events.single['event_id'], keptId);
      expect(restored.placed, containsAll(['piece_000', 'piece_001']));
      await restored.discardAfterServerConfirmation();
    });

    test('after server confirmation nothing new is queued or persisted',
        () async {
      SharedPreferences.setMockInitialValues({});
      final log = PlacementJournal('conv-confirmed');
      await log.add(piece('piece_000'));
      await log.discardAfterServerConfirmation();
      await log.add(piece('piece_001'));
      expect(log.events, hasLength(1),
          reason: 'confirmed journal must not accept new events');
      final restored = await PlacementJournal.restore('conv-confirmed');
      expect(restored.events, isEmpty);
      expect(restored.placed, isEmpty);
    });
  });

  group('failure haptics policy', () {
    test('wrong placement stays a 2-pulse double-thump under reduced motion',
        () {
      final p = HapticsPolicy.resolve(HapticEvent.wrongPlacement,
          reducedMotion: true);
      expect(p, isNotNull);
      expect(p!.pulses, hasLength(2));
      expect(p.pulses[1].intensity, greaterThan(p.pulses[0].intensity));
      expect(p.pulses[1].durationMs, greaterThan(p.pulses[0].durationMs));
      expect(p.pulses[1].delayBeforeMs, greaterThan(0),
          reason: 'the gap is what makes it a double-thump, not one buzz');
    });

    test('lowest user intensity still perceptible; disabled is silent', () {
      final low = HapticsPolicy.resolve(HapticEvent.wrongPlacement,
          userIntensity: 0);
      expect(low!.peakIntensity, greaterThan(0));
      final high = HapticsPolicy.resolve(HapticEvent.wrongPlacement,
          userIntensity: 1);
      expect(high!.peakIntensity, greaterThan(low.peakIntensity));
      expect(
          HapticsPolicy.resolve(HapticEvent.wrongPlacement, enabled: false),
          isNull);
    });
  });

  group('social boundaries (client mirrors; server stays authoritative)', () {
    test('gift cooldown boundary: exact time is sendable, 1s before is not',
        () {
      final at = DateTime(2026, 12, 29, 12);
      final friend = SocialFriend(id: 'f', name: 'سارة', nextGiftAt: at);
      expect(friend.canReceiveGift(at), isTrue);
      expect(
          friend.canReceiveGift(at.subtract(const Duration(seconds: 1))),
          isFalse);
      expect(const SocialFriend(id: 'g', name: 'عمر').canReceiveGift(at),
          isTrue);
    });

    test('league zones at promotion/demotion edges and tiny tables', () {
      const cfg = SocialLeagueConfig(promotionCount: 5, demotionCount: 5);
      expect(cfg.zoneFor(5, 30), LeagueZone.promotion);
      expect(cfg.zoneFor(6, 30), LeagueZone.safe);
      expect(cfg.zoneFor(25, 30), LeagueZone.safe);
      expect(cfg.zoneFor(26, 30), LeagueZone.demotion);
      // Overlapping zones in a tiny table: promotion wins (documented).
      expect(cfg.zoneFor(3, 6), LeagueZone.promotion);
      expect(cfg.zoneFor(6, 6), LeagueZone.demotion);
    });
  });

  group('shop affordability boundaries', () {
    test('exact balance affords, one short does not, owned/real-money pass',
        () {
      expect(
          canAfford(const ShopPrice.coins(100),
              balanceCoins: 100, balanceGems: 0),
          isTrue);
      expect(
          canAfford(const ShopPrice.coins(100),
              balanceCoins: 99, balanceGems: 0),
          isFalse);
      expect(
          shortfall(const ShopPrice.coins(100),
              balanceCoins: 99, balanceGems: 0),
          1);
      expect(
          shortfall(const ShopPrice.owned(),
              balanceCoins: 0, balanceGems: 0),
          0);
    });
  });
}
