import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:puzzlequest_game/core/guide_policy.dart';
import 'package:puzzlequest_game/core/life_motion_policy.dart';
import 'package:puzzlequest_game/core/session.dart';
import 'package:puzzlequest_game/widgets/guide_mascot.dart';
import 'package:puzzlequest_game/widgets/guide_overlay.dart';

void main() {
  final noon = DateTime(2026, 12, 29, 12);

  bool may(
    GuideContext context,
    GuideTipHistory history,
    DateTime now, {
    bool enabled = true,
  }) =>
      guideMayShow(
        context: context,
        guideEnabled: enabled,
        history: history,
        now: now,
      );

  group('guide policy caps and cooldowns', () {
    test('welcome shows once ever, even on later days', () {
      var history = GuideTipHistory();
      expect(may(GuideContext.welcome, history, noon), isTrue);
      history = history.record(GuideContext.welcome, noon);
      expect(may(GuideContext.welcome, history, noon), isFalse);
      expect(
        may(GuideContext.welcome, history, noon.add(const Duration(days: 30))),
        isFalse,
      );
    });

    test('disabled guide never shows and is the only global gate', () {
      for (final context in GuideContext.values) {
        expect(may(context, GuideTipHistory(), noon, enabled: false), isFalse,
            reason: '$context');
        expect(may(context, GuideTipHistory(), noon), isTrue,
            reason: '$context');
      }
    });

    test('wheel, mission and daily challenge are once per local day', () {
      for (final context in [
        GuideContext.wheelReady,
        GuideContext.missionClaimable,
        GuideContext.dailyChallenge,
      ]) {
        final history = GuideTipHistory().record(context, noon);
        expect(may(context, history, noon.add(const Duration(hours: 8))),
            isFalse, reason: '$context same day');
        expect(may(context, history, noon.add(const Duration(days: 1))),
            isTrue, reason: '$context next day');
      }
    });

    test('stuck tip: 10-minute cooldown and at most 3 per day', () {
      var history = GuideTipHistory().record(GuideContext.stuck, noon);
      expect(may(GuideContext.stuck, history, noon.add(const Duration(minutes: 9))),
          isFalse);
      expect(may(GuideContext.stuck, history, noon.add(const Duration(minutes: 11))),
          isTrue);
      history = history
          .record(GuideContext.stuck, noon.add(const Duration(minutes: 11)))
          .record(GuideContext.stuck, noon.add(const Duration(minutes: 22)));
      expect(may(GuideContext.stuck, history, noon.add(const Duration(hours: 2))),
          isFalse, reason: 'daily cap of 3 reached');
      expect(may(GuideContext.stuck, history, noon.add(const Duration(days: 1))),
          isTrue);
    });

    test('win celebration: 30-minute cooldown, at most 3 per day', () {
      final history = GuideTipHistory().record(GuideContext.win, noon);
      expect(may(GuideContext.win, history, noon.add(const Duration(minutes: 10))),
          isFalse);
      expect(may(GuideContext.win, history, noon.add(const Duration(minutes: 31))),
          isTrue);
    });

    test('global quiet gap spaces different tips; welcome/win bypass it', () {
      final history = GuideTipHistory().record(GuideContext.wheelReady, noon);
      final soon = noon.add(const Duration(seconds: 30));
      expect(may(GuideContext.missionClaimable, history, soon), isFalse);
      expect(may(GuideContext.stuck, history, soon), isFalse);
      expect(may(GuideContext.win, history, soon), isTrue);
      expect(may(GuideContext.welcome, history, soon), isTrue);
      expect(
        may(GuideContext.missionClaimable, history,
            noon.add(const Duration(seconds: 91))),
        isTrue,
      );
    });

    test('a clock moved backwards never unlocks a tip early', () {
      final history = GuideTipHistory().record(GuideContext.stuck, noon);
      expect(may(GuideContext.stuck, history, noon.subtract(const Duration(hours: 2))),
          isFalse);
    });

    test('history survives a JSON round trip', () {
      final history = GuideTipHistory()
          .record(GuideContext.welcome, noon)
          .record(GuideContext.stuck, noon);
      final restored = GuideTipHistory.fromJson(history.toJson());
      expect(restored.of(GuideContext.welcome).total, 1);
      expect(restored.of(GuideContext.stuck).countOnDay, 1);
      expect(restored.lastAnyMs, history.lastAnyMs);
      expect(may(GuideContext.welcome, restored, noon), isFalse);
      // Garbage in storage decodes to an empty, safe history.
      expect(GuideTipHistory.fromJson(const {}).byContext, isEmpty);
    });

    test('day key is the local calendar day', () {
      expect(guideDayKey(DateTime(2026, 1, 5, 23, 59)), '2026-01-05');
      expect(guideDayKey(DateTime(2026, 1, 6, 0, 1)), '2026-01-06');
    });
  });

  group('stuck detection and expressions', () {
    test('stuck after the configured idle-play window', () {
      expect(guideIsStuck(lastPlacementAt: noon, now: noon.add(const Duration(seconds: 74))),
          isFalse);
      expect(guideIsStuck(lastPlacementAt: noon, now: noon.add(const Duration(seconds: 75))),
          isTrue);
      const fast = GuideConfig(stuckAfter: Duration(seconds: 20));
      expect(
        guideIsStuck(
            lastPlacementAt: noon,
            now: noon.add(const Duration(seconds: 20)),
            config: fast),
        isTrue,
      );
    });

    test('each context has its expression; night welcome is sleepy', () {
      expect(guideExpressionFor(GuideContext.win, localHour: 12),
          GuideExpression.happy);
      expect(guideExpressionFor(GuideContext.stuck, localHour: 12),
          GuideExpression.thinking);
      expect(guideExpressionFor(GuideContext.welcome, localHour: 12),
          GuideExpression.idle);
      expect(guideExpressionFor(GuideContext.welcome, localHour: 23),
          GuideExpression.sleepy);
      expect(guideExpressionFor(GuideContext.welcome, localHour: 3),
          GuideExpression.sleepy);
    });

    test('every context has Arabic and English copy; stuck rotates', () {
      for (final context in GuideContext.values) {
        final text = guideTipText(context);
        expect(text.ar, isNotEmpty, reason: '$context ar');
        expect(text.en, isNotEmpty, reason: '$context en');
      }
      final variants = {
        for (var i = 0; i < 3; i++) guideTipText(GuideContext.stuck, variant: i).ar,
      };
      expect(variants, hasLength(3));
      expect(guideTipText(GuideContext.wheelReady).actionAr, isNotNull);
      expect(guideTipText(GuideContext.missionClaimable).actionAr, isNotNull);
      expect(guideTipText(GuideContext.dailyChallenge).actionAr, isNotNull);
    });

    test('priority: welcome/win outrank the rest', () {
      expect(guidePriority(GuideContext.win),
          greaterThan(guidePriority(GuideContext.stuck)));
      expect(guidePriority(GuideContext.welcome),
          greaterThan(guidePriority(GuideContext.wheelReady)));
    });
  });

  group('GuideTips service', () {
    GuideTips service(GuideTipHistory stored, {DateTime? at}) {
      var history = stored;
      return GuideTips(
        loadHistory: () async => history,
        saveHistory: (h) async => history = h,
        now: () => at ?? noon,
      );
    }

    test('shows once, records caps, then stays quiet', () async {
      final tips = service(GuideTipHistory());
      expect(
          await tips.maybeShow(
              context: GuideContext.wheelReady, guideEnabled: true),
          isTrue);
      expect(tips.current.value?.context, GuideContext.wheelReady);
      tips.dismiss();
      expect(tips.current.value, isNull);
      expect(
          await tips.maybeShow(
              context: GuideContext.wheelReady, guideEnabled: true),
          isFalse);
    });

    test('disabled guide records nothing, so welcome survives re-enable',
        () async {
      final tips = service(GuideTipHistory());
      expect(
          await tips.maybeShow(
              context: GuideContext.welcome, guideEnabled: false),
          isFalse);
      expect(
          await tips.maybeShow(
              context: GuideContext.welcome, guideEnabled: true),
          isTrue);
    });

    test('win replaces a stuck tip; lesser tips never interrupt', () async {
      final tips = service(GuideTipHistory());
      expect(
          await tips.maybeShow(
              context: GuideContext.stuck, guideEnabled: true),
          isTrue);
      expect(
          await tips.maybeShow(
              context: GuideContext.wheelReady, guideEnabled: true),
          isFalse,
          reason: 'global quiet gap blocks it right after the stuck tip');
      expect(
          await tips.maybeShow(context: GuideContext.win, guideEnabled: true),
          isTrue);
      expect(tips.current.value?.context, GuideContext.win);
      expect(tips.current.value?.expression, GuideExpression.happy);
    });
  });

  group('mascot widget', () {
    Widget host(Widget child) => MaterialApp(
          home: Scaffold(body: Center(child: child)),
        );

    for (final expression in GuideExpression.values) {
      testWidgets('paints the $expression expression (still quality)',
          (tester) async {
        await tester.pumpWidget(host(GuideMascot(
          expression: expression,
          quality: LifeQuality.still,
          semanticsLabel: 'Noor',
        )));
        final paint = tester.widget<CustomPaint>(
          find.descendant(
            of: find.byType(GuideMascot),
            matching: find.byType(CustomPaint),
          ),
        );
        final painter = paint.painter! as GuideOwlPainter;
        expect(painter.expression, expression);
        expect(painter.phase, 0.25, reason: 'reduced motion = frozen pose');
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('full and lite qualities animate without errors',
        (tester) async {
      for (final quality in [LifeQuality.full, LifeQuality.lite]) {
        await tester.pumpWidget(host(GuideMascot(
          expression: GuideExpression.happy,
          quality: quality,
        )));
        await tester.pump(const Duration(milliseconds: 700));
        expect(find.byType(GuideMascot), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('overlay bubble', () {
    late PuzzleSession session;
    late GuideTips tips;

    // Fixtures must be created inside each testWidgets body: GuideTips
    // queues work on a Future created in its constructor, and a queue
    // created in setUp (real-async zone) never completes when awaited /
    // pumped from the FakeAsync test zone (the overlay tests hung).
    void initFixture() {
      SharedPreferences.setMockInitialValues({});
      session = PuzzleSession()
        ..arabic = true
        ..reduceMotion = true; // still pose: no tickers in tests
      var history = GuideTipHistory();
      tips = GuideTips(
        loadHistory: () async => history,
        saveHistory: (h) async => history = h,
        now: () => noon,
      );
      addTearDown(session.dispose);
    }

    Widget host({bool rtl = true}) => MaterialApp(
          home: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(
              body: Stack(children: [
                const SizedBox.expand(),
                GuideOverlay(session: session, tips: tips),
              ]),
            ),
          ),
        );

    // maybeShow completes via a queued microtask; awaiting it directly
    // in the FakeAsync zone deadlocks (microtasks only flush on pump).
    Future<void> showTip(WidgetTester tester, Future<bool> shown) async {
      await tester.pump();
      expect(await shown, isTrue);
    }

    testWidgets('Arabic welcome bubble, RTL anchored, dismissible',
        (tester) async {
      initFixture();
      await tester.pumpWidget(host());
      expect(find.byKey(const ValueKey('guide-tip-dismiss')), findsNothing);
      await showTip(tester, tips.maybeShow(context: GuideContext.welcome, guideEnabled: true));
      await tester.pump();
      expect(find.textContaining('أهلًا بيك'), findsOneWidget);
      expect(find.byType(GuideMascot), findsOneWidget);
      // RTL: mascot (start side) sits to the right of the bubble text.
      final mascot = tester.getCenter(find.byType(GuideMascot));
      final text = tester.getCenter(find.textContaining('أهلًا بيك'));
      expect(mascot.dx, greaterThan(text.dx));
      await tester.tap(find.byKey(const ValueKey('guide-tip-dismiss')));
      await tester.pump();
      expect(find.textContaining('أهلًا بيك'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('English bubble mirrors to LTR', (tester) async {
      initFixture();
      session.arabic = false;
      await tester.pumpWidget(host(rtl: false));
      await showTip(tester, tips.maybeShow(context: GuideContext.win, guideEnabled: true));
      await tester.pump();
      expect(find.textContaining('Well done'), findsOneWidget);
      final mascot = tester.getCenter(find.byType(GuideMascot));
      final text = tester.getCenter(find.textContaining('Well done'));
      expect(mascot.dx, lessThan(text.dx));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('action button navigates and dismisses', (tester) async {
      initFixture();
      var acted = false;
      await tester.pumpWidget(host());
      await showTip(tester, tips.maybeShow(
        context: GuideContext.wheelReady,
        guideEnabled: true,
        onAction: () => acted = true,
      ));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('guide-tip-action')));
      await tester.pump();
      expect(acted, isTrue);
      expect(find.byKey(const ValueKey('guide-tip-action')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('hide-guide button turns the guide off globally',
        (tester) async {
      initFixture();
      await tester.pumpWidget(host());
      await showTip(tester, tips.maybeShow(context: GuideContext.win, guideEnabled: true));
      await tester.pump();
      expect(session.guideEnabled, isTrue);
      await tester.tap(find.byKey(const ValueKey('guide-tip-hide')));
      await tester.pump();
      await tester.pump();
      expect(session.guideEnabled, isFalse);
      final guideEnabledPref = await tester.runAsync(() async =>
          (await SharedPreferences.getInstance())
              .getBool('puzzlequest.guide_enabled'));
      expect(guideEnabledPref, isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('auto-dismisses after its window', (tester) async {
      initFixture();
      await tester.pumpWidget(host());
      await showTip(tester, tips.maybeShow(context: GuideContext.win, guideEnabled: true));
      await tester.pump();
      expect(find.textContaining('برافو'), findsOneWidget);
      await tester.pump(const Duration(seconds: 9));
      await tester.pump();
      expect(find.textContaining('برافو'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
