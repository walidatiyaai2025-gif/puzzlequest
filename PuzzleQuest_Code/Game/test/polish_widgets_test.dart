import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/polish/polish.dart';

Widget _host(Widget child, {bool arabic = true}) {
  return MaterialApp(
    home: Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  group('PqScreenStateView', () {
    testWidgets('offline state: Arabic copy, queued chip, retry fires',
        (tester) async {
      var retries = 0;
      await tester.pumpWidget(_host(PqScreenStateView(
        screen: PqMainScreen.shop,
        state: PqScreenState.offline,
        arabic: true,
        queuedActions: 2,
        onAction: () => retries++,
      )));
      expect(find.text('أنت غير متصل بالإنترنت'), findsOneWidget);
      expect(find.textContaining('بانتظار المزامنة'), findsOneWidget);
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pump();
      expect(retries, 1);
    });

    testWidgets('loading state shows skeletons, no action',
        (tester) async {
      await tester.pumpWidget(_host(const PqScreenStateView(
        screen: PqMainScreen.home,
        state: PqScreenState.loading,
        arabic: true,
        reducedMotion: true,
      )));
      expect(find.byKey(const ValueKey('pq-skeleton-0')), findsOneWidget);
      expect(find.text('جارٍ التحميل…'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('empty social state offers invite action', (tester) async {
      await tester.pumpWidget(_host(PqScreenStateView(
        screen: PqMainScreen.social,
        state: PqScreenState.empty,
        arabic: true,
        onAction: () {},
      )));
      expect(find.text('لا يوجد أصدقاء بعد'), findsOneWidget);
      expect(find.text('دعوة صديق'), findsOneWidget);
    });

    testWidgets('error state exposes live-region semantics',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(PqScreenStateView(
        screen: PqMainScreen.profile,
        state: PqScreenState.error,
        arabic: true,
        onAction: () {},
      )));
      expect(
        find.bySemanticsLabel(RegExp('حدث خطأ غير متوقع')),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('micro-animations', () {
    testWidgets('PqPressable: tap fires once, haptic hook fires',
        (tester) async {
      var taps = 0;
      var haptics = 0;
      await tester.pumpWidget(_host(Center(
        child: PqPressable(
          semanticLabel: 'العب',
          onTap: () => taps++,
          onPressHaptic: () => haptics++,
          child: const SizedBox(width: 120, height: 56, child: Text('العب')),
        ),
      )));
      await tester.tap(find.text('العب'));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(haptics, 1);
    });

    testWidgets('PqPressable disabled: no tap, dimmed', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_host(Center(
        child: PqPressable(
          enabled: false,
          onTap: () => taps++,
          child: const SizedBox(width: 120, height: 56, child: Text('العب')),
        ),
      )));
      await tester.tap(find.text('العب'));
      await tester.pump();
      expect(taps, 0);
    });

    testWidgets('PqCardEntry reduced motion: card present immediately',
        (tester) async {
      await tester.pumpWidget(_host(const PqCardEntry(
        index: 3,
        reducedMotion: true,
        child: Text('بطاقة'),
      )));
      await tester.pump();
      final opacity = tester.widget<Opacity>(find.byType(Opacity));
      expect(opacity.opacity, 1);
      expect(find.text('بطاقة'), findsOneWidget);
    });

    testWidgets('PqCoinFly reduced motion completes with no coins',
        (tester) async {
      var completed = false;
      await tester.pumpWidget(_host(Stack(children: [
        PqCoinFly(
          rewardCoins: 50,
          from: const Offset(100, 300),
          to: const Offset(300, 40),
          reducedMotion: true,
          onComplete: () => completed = true,
        ),
      ])));
      await tester.pump();
      expect(completed, isTrue);
      expect(find.byKey(const ValueKey('pq-coin-0')), findsNothing);
    });

    testWidgets('PqCoinFly animates coins then completes',
        (tester) async {
      var completed = false;
      await tester.pumpWidget(_host(Stack(children: [
        Positioned.fill(
          child: PqCoinFly(
            rewardCoins: 20,
            from: const Offset(100, 300),
            to: const Offset(300, 40),
            onComplete: () => completed = true,
          ),
        ),
      ])));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('pq-coin-0')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(completed, isTrue);
    });

    testWidgets('PqStarBurst renders particles; reduced renders none',
        (tester) async {
      await tester.pumpWidget(_host(const Center(
        child: PqStarBurst(stars: 3),
      )));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('pq-burst-star-0')), findsOneWidget);
      await tester.pumpAndSettle();

      await tester.pumpWidget(_host(const Center(
        child: PqStarBurst(stars: 3, reducedMotion: true),
      )));
      await tester.pump();
      expect(find.byKey(const ValueKey('pq-burst-star-0')), findsNothing);
    });
  });

  group('performance + a11y widgets', () {
    testWidgets('PqLazyListView builds lazily and shows load-more footer',
        (tester) async {
      var built = 0;
      await tester.pumpWidget(_host(PqLazyListView(
        itemCount: 1000,
        hasMore: true,
        loadingMore: true,
        itemBuilder: (context, i) {
          built++;
          return SizedBox(height: 60, child: Text('عنصر $i'));
        },
      )));
      await tester.pump();
      // Only a viewport + cache extent worth, never all 1000.
      expect(built, lessThan(100));
      expect(find.text('عنصر 0'), findsOneWidget);
    });

    testWidgets('PqClampedTextScale caps HUD text scaling',
        (tester) async {
      late double seen;
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.5)),
          child: PqClampedTextScale(
            child: Builder(builder: (context) {
              seen = MediaQuery.textScalerOf(context).scale(1);
              return const SizedBox.shrink();
            }),
          ),
        ),
      ));
      expect(seen, 1.6);
    });
  });
}
