import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/theme.dart';
import 'package:puzzlequest_game/widgets/design_polish.dart';
import 'package:puzzlequest_game/widgets/home_action_buttons.dart';
import 'package:puzzlequest_game/widgets/world_card_lighting.dart';

Widget _host(Widget child,
        {TextDirection direction = TextDirection.ltr,
        bool disableAnimations = false,
        double width = 320}) =>
    MaterialApp(
      theme: puzzleTheme(direction == TextDirection.rtl),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Directionality(
          textDirection: direction,
          child: Scaffold(
            body: Center(child: SizedBox(width: width, child: child)),
          ),
        ),
      ),
    );

void main() {
  group('pure celebration helpers', () {
    test('earned stars pop sequentially and settle at scale 1', () {
      expect(starPopScale(0, 0, earned: true), 0);
      expect(starPopScale(0, 2, earned: true), 0);
      // Mid-celebration the first star is ahead of the last one.
      expect(starPopScale(.35, 0, earned: true),
          greaterThan(starPopScale(.35, 2, earned: true)));
      // Overshoot exists but is bounded.
      final peak = [for (var t = 0.0; t <= 1; t += .02)
        starPopScale(t, 1, earned: true)].reduce((a, b) => a > b ? a : b);
      expect(peak, greaterThan(1));
      expect(peak, lessThanOrEqualTo(1.18));
      for (var i = 0; i < 3; i++) {
        expect(starPopScale(1, i, earned: true), 1);
        expect(starPopOpacity(1, i, earned: true), 1);
      }
    });

    test('unearned stars never move and stay dim', () {
      for (final t in [0.0, .5, 1.0]) {
        expect(starPopScale(t, 2, earned: false), 1);
        expect(starPopOpacity(t, 2, earned: false), .38);
      }
    });

    test('coin count-up is monotonic and lands exactly on the award', () {
      expect(coinCountUpValue(0, 500), 0);
      expect(coinCountUpValue(1, 500), 500);
      expect(coinCountUpValue(2, 500), 500);
      var previous = 0;
      for (var t = 0.0; t <= 1; t += .05) {
        final value = coinCountUpValue(t, 500);
        expect(value, greaterThanOrEqualTo(previous));
        expect(value, lessThanOrEqualTo(500));
        previous = value;
      }
      expect(coinCountUpValue(.5, 0), 0);
    });

    test('wheel countdown formatting', () {
      expect(formatWheelCountdown(const Duration(hours: 5, minutes: 12)),
          '5h 12m');
      expect(formatWheelCountdown(const Duration(hours: 3)), '3h');
      expect(formatWheelCountdown(const Duration(minutes: 12)), '12m');
      expect(formatWheelCountdown(const Duration(seconds: 30)), '<1m');
      expect(formatWheelCountdown(Duration.zero), '0m');
      expect(formatWheelCountdown(const Duration(minutes: -5)), '0m');
    });
  });

  group('HomeWheelEntry', () {
    testWidgets('free spin shows badge and entry is tappable',
        (tester) async {
      var taps = 0;
      await tester.pumpWidget(_host(HomeWheelEntry(
        title: 'Daily Wheel',
        statusLabel: 'Free spin ready — streak day 3',
        freeAvailable: true,
        onTap: () => taps++,
      )));
      expect(find.byKey(const ValueKey('home-wheel-free-badge')),
          findsOneWidget);
      expect(find.text('Free spin ready — streak day 3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home-wheel-entry')));
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('countdown state has no badge and fits RTL at 320dp',
        (tester) async {
      await tester.pumpWidget(_host(
        HomeWheelEntry(
          title: 'عجلة الحظ اليومية',
          statusLabel: 'اللفة المجانية القادمة بعد 5h 12m',
          freeAvailable: false,
          onTap: () {},
        ),
        direction: TextDirection.rtl,
      ));
      expect(find.byKey(const ValueKey('home-wheel-free-badge')),
          findsNothing);
      expect(find.byKey(const ValueKey('home-wheel-status')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('WorldProgressBar', () {
    for (final (state, fraction, label) in [
      (WorldCardState.inProgress, .4, '2 of 5 stages · 40%'),
      (WorldCardState.completed, 1.0, '5 of 5 stages · 100%'),
      (WorldCardState.locked, 0.0, 'World locked'),
      (WorldCardState.unconfirmed, null, 'Awaiting progress sync'),
    ]) {
      testWidgets('$state renders its label without overflow in RTL',
          (tester) async {
        await tester.pumpWidget(_host(
          WorldProgressBar(state: state, fraction: fraction, label: label),
          direction: TextDirection.rtl,
        ));
        expect(find.text(label), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('win celebration', () {
    testWidgets('reduced motion renders final stars immediately',
        (tester) async {
      await tester.pumpWidget(_host(
        const WinCelebrationStars(rating: 2),
        disableAnimations: true,
      ));
      for (var i = 0; i < 3; i++) {
        final opacity = tester.widget<Opacity>(
            find.byKey(ValueKey('win-star-opacity-$i')));
        expect(opacity.opacity, i < 2 ? 1 : .38);
        final scale = tester.widget<Transform>(
            find.byKey(ValueKey('win-star-scale-$i')));
        expect(scale.transform.getMaxScaleOnAxis(), closeTo(1, .001));
      }
    });

    testWidgets('explicit reduceMotion flag also settles instantly',
        (tester) async {
      await tester.pumpWidget(_host(
          const WinCelebrationStars(rating: 3, reduceMotion: true)));
      final opacity = tester.widget<Opacity>(
          find.byKey(const ValueKey('win-star-opacity-2')));
      expect(opacity.opacity, 1);
    });

    testWidgets('stars appear sequentially when motion is allowed',
        (tester) async {
      await tester.pumpWidget(_host(const WinCelebrationStars(rating: 3)));
      await tester.pump(const Duration(milliseconds: 200));
      final first = tester
          .widget<Opacity>(find.byKey(const ValueKey('win-star-opacity-0')))
          .opacity;
      final last = tester
          .widget<Opacity>(find.byKey(const ValueKey('win-star-opacity-2')))
          .opacity;
      expect(first, greaterThan(last));
      await tester.pump(const Duration(seconds: 2));
      final settled = tester
          .widget<Opacity>(find.byKey(const ValueKey('win-star-opacity-2')))
          .opacity;
      expect(settled, 1);
    });

    testWidgets('coin count-up settles on the exact award',
        (tester) async {
      await tester.pumpWidget(_host(const CoinCountUpText(amount: 500)));
      expect(find.text('500'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('500'), findsOneWidget);
    });

    testWidgets('coin count-up is instant with reduced motion',
        (tester) async {
      await tester.pumpWidget(_host(const CoinCountUpText(amount: 500),
          disableAnimations: true));
      expect(find.text('500'), findsOneWidget);
    });
  });

  testWidgets('play button keeps its label and tap target at small height',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(_host(
      HomePlayButton(height: 54, label: 'Play', onPressed: () => taps++),
      width: 180,
    ));
    expect(find.text('Play'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-play-cta')));
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  test('world card sheen is directional and brighter when available', () {
    final lit = PQWorldCardLighting.sheen(available: true);
    final dim = PQWorldCardLighting.sheen(available: false);
    expect(lit.begin, AlignmentDirectional.topStart);
    expect(lit.colors.first.a, greaterThan(dim.colors.first.a));
    // Layered depth: available cards carry more shadow layers than locked.
    expect(PQWorldCardLighting.outer(PQColors.purple, available: true)
        .boxShadow!.length,
        greaterThan(PQWorldCardLighting.outer(PQColors.purple,
            available: false).boxShadow!.length));
  });
}
