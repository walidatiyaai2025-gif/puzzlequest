import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/widgets/animated_logo_intro.dart';

Widget _host(AnimatedLogoIntro intro) =>
    MaterialApp(home: Scaffold(body: Center(child: intro)));

const _fallback = Text('static-logo', key: ValueKey('logo-fallback'));

void main() {
  testWidgets('assembles and reveals the title', (tester) async {
    await tester.pumpWidget(_host(const AnimatedLogoIntro(
      ready: false,
      fallback: _fallback,
    )));
    expect(find.byKey(const ValueKey('animated-logo-mark')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1700));
    expect(find.text('PuzzleQuest'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Clean up the pending timeout timer.
    await tester.tap(find.byKey(const ValueKey('animated-logo-intro')));
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('tap skips straight to the fallback', (tester) async {
    var finished = false;
    await tester.pumpWidget(_host(AnimatedLogoIntro(
      ready: false,
      fallback: _fallback,
      onFinished: () => finished = true,
    )));
    await tester.tap(find.byKey(const ValueKey('animated-logo-intro')));
    await tester.pump(); // fade starts
    final opacity = tester.widget<AnimatedOpacity>(
        find.byKey(const ValueKey('animated-logo-opacity')));
    expect(opacity.opacity, 0);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('logo-fallback')), findsOneWidget);
    expect(finished, isTrue);
  });

  testWidgets('fades out as soon as ready, without waiting for timeout',
      (tester) async {
    await tester.pumpWidget(_host(const AnimatedLogoIntro(
      ready: false,
      fallback: _fallback,
    )));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(_host(const AnimatedLogoIntro(
      ready: true,
      fallback: _fallback,
    )));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('logo-fallback')), findsOneWidget);
  });

  testWidgets('timeout caps the intro even if never ready', (tester) async {
    await tester.pumpWidget(_host(const AnimatedLogoIntro(
      ready: false,
      maxDuration: Duration(milliseconds: 500),
      fallback: _fallback,
    )));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('logo-fallback')), findsOneWidget);
  });

  testWidgets('reduced motion is instant static, no ticker, instant skip',
      (tester) async {
    await tester.pumpWidget(_host(const AnimatedLogoIntro(
      ready: false,
      reduceMotion: true,
      fallback: _fallback,
    )));
    // Title fully revealed on the first frame (no assemble animation).
    final titleOpacity = tester
        .widgetList<Opacity>(find.ancestor(
            of: find.text('PuzzleQuest'), matching: find.byType(Opacity)))
        .first;
    expect(titleOpacity.opacity, 1);
    await tester.tap(find.byKey(const ValueKey('animated-logo-intro')));
    // Reduced-motion fade is Duration.zero; advance the fake clock so
    // the zero-duration fade timer actually fires.
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('logo-fallback')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
