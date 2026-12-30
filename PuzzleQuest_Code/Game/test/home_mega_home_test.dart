import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/home/mega_home.dart';

Widget _host(MegaHomeScreen screen, {bool disableAnimations = false}) {
  return MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(disableAnimations: disableAnimations),
      child: child!,
    ),
    home: Scaffold(body: screen),
  );
}

MegaHomeScreen _full({
  VoidCallback? onQuickPlay,
  ValueChanged<MegaHomeWorld>? onWorldTap,
  VoidCallback? onWheelTap,
}) {
  return MegaHomeScreen(
    player: const MegaHomePlayer(
      name: 'وليد',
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
    event: const MegaHomeEvent(title: 'مهرجان الوادي', subtitle: 'جوائز مضاعفة'),
    quickPlaySubtitle: 'أكمل: الوادي الأخضر ١٣',
    reduceMotion: true,
    onQuickPlay: onQuickPlay,
    onWorldTap: onWorldTap,
    onWheelTap: onWheelTap,
  );
}

void main() {
  group('models', () {
    test('progress and xp fractions clamp safely', () {
      expect(const MegaHomeWorld(id: 'a', title: 'أ').progress, 0);
      expect(
        const MegaHomeWorld(
          id: 'a',
          title: 'أ',
          completedLevels: 50,
          totalLevels: 40,
        ).progress,
        1,
      );
      expect(const MegaHomePlayer(xp: 150).xpFraction, 1);
      expect(const MegaHomePlayer(xpForNextLevel: 0).xpFraction, 0);
      expect(const MegaHomePlayer(xp: 30).xpRemaining, 70);
    });

    test('count formatting groups thousands', () {
      expect(megaHomeFormatCount(0), '0');
      expect(megaHomeFormatCount(999), '999');
      expect(megaHomeFormatCount(12500), '12,500');
      expect(megaHomeFormatCount(1234567), '1,234,567');
    });
  });

  testWidgets('renders Arabic RTL home: header, carousel, hub, event',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(_full()));
    await tester.pump();

    expect(find.text('أهلاً، وليد'), findsOneWidget);
    expect(find.text('12,500'), findsOneWidget); // coins chip
    expect(find.text('المستوى 7'), findsOneWidget);
    expect(find.byKey(const ValueKey('mega-home-carousel')), findsOneWidget);
    expect(find.text('الوادي الأخضر'), findsOneWidget);
    expect(find.text('30%'), findsOneWidget); // 12/40 progress ring
    expect(find.text('العب الآن'), findsOneWidget);
    expect(find.text('مهام اليوم'), findsOneWidget);
    expect(find.text('مجاني'), findsOneWidget); // wheel free badge
    expect(find.text('جاهز للاستلام'), findsOneWidget); // missions badge
    expect(find.text('مهرجان الوادي'), findsOneWidget);

    final directionality = tester.widget<Directionality>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('mega-home-carousel')),
            matching: find.byType(Directionality),
          )
          .first,
    );
    expect(directionality.textDirection, TextDirection.rtl);
    expect(tester.takeException(), isNull);
  });

  testWidgets('callbacks fire for quick play, world, and wheel',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var quickPlays = 0;
    var wheelTaps = 0;
    MegaHomeWorld? tappedWorld;
    await tester.pumpWidget(_host(_full(
      onQuickPlay: () => quickPlays++,
      onWheelTap: () => wheelTaps++,
      onWorldTap: (world) => tappedWorld = world,
    )));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('mega-home-quick-play')));
    await tester.tap(
        find.byKey(const ValueKey('mega-home-world-green_valley')));
    await tester.ensureVisible(find.byKey(const ValueKey('mega-home-wheel')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mega-home-wheel')));
    await tester.pump();

    expect(quickPlays, 1);
    expect(wheelTaps, 1);
    expect(tappedWorld?.id, 'green_valley');
  });

  testWidgets('empty worlds show the empty state with retry', (tester) async {
    var retries = 0;
    await tester.pumpWidget(_host(MegaHomeScreen(
      reduceMotion: true,
      onRetryEmpty: () => retries++,
    )));
    await tester.pump();
    expect(find.byKey(const ValueKey('mega-home-empty')), findsOneWidget);
    expect(find.text('لا توجد عوالم منشورة بعد'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    expect(retries, 1);
  });

  testWidgets('loading shows shimmer instead of carousel/hub content',
      (tester) async {
    await tester.pumpWidget(_host(const MegaHomeScreen(
      loading: true,
      reduceMotion: true,
    )));
    await tester.pump();
    expect(find.byKey(const ValueKey('mega-home-loading')), findsOneWidget);
    expect(find.byKey(const ValueKey('mega-home-carousel')), findsNothing);
    expect(find.text('مهام اليوم'), findsNothing);
  });

  testWidgets('animated mode pumps without exceptions, then disposes',
      (tester) async {
    await tester.pumpWidget(_host(MegaHomeScreen(
      worlds: MegaHomeWorld.previewWorlds,
      onQuickPlay: () {},
    )));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('العب الآن'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Dispose so repeating tickers do not leak into other tests.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('OS disableAnimations collapses motion (no pending tickers)',
      (tester) async {
    await tester.pumpWidget(
      _host(
        MegaHomeScreen(
          worlds: MegaHomeWorld.previewWorlds,
          onQuickPlay: () {},
        ),
        disableAnimations: true,
      ),
    );
    await tester.pump();
    expect(find.text('العب الآن'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
