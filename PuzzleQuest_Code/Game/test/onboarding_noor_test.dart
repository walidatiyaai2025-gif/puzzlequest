import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:puzzlequest_game/core/guide_policy.dart';
import 'package:puzzlequest_game/core/life_motion_policy.dart';
import 'package:puzzlequest_game/core/theme.dart';
import 'package:puzzlequest_game/features/onboarding/onboarding.dart';
import 'package:puzzlequest_game/features/settings/settings_screen.dart';
import 'package:puzzlequest_game/features/settings/settings_store.dart';
import 'package:puzzlequest_game/widgets/guide_mascot.dart';
import 'package:puzzlequest_game/widgets/guide_overlay.dart';

void main() {
  final now = DateTime(2026, 12, 30, 12);

  group('onboarding progress policy', () {
    test('first run auto-shows; completed and skipped never do', () {
      expect(const OnboardingProgress().shouldAutoShow, isTrue);
      expect(
        const OnboardingProgress(status: OnboardingStatus.inProgress)
            .shouldAutoShow,
        isTrue,
      );
      expect(
        const OnboardingProgress(status: OnboardingStatus.completed)
            .shouldAutoShow,
        isFalse,
      );
      expect(
        const OnboardingProgress(status: OnboardingStatus.skipped)
            .shouldAutoShow,
        isFalse,
      );
    });

    test('advance walks every step then completes', () {
      var progress = const OnboardingProgress();
      for (final step in OnboardingStep.values) {
        progress = progress.advancePast(step, now: now);
      }
      expect(progress.status, OnboardingStatus.completed);
      expect(progress.completedSteps, OnboardingStep.values.toSet());
      expect(progress.fraction, 1);
    });

    test('pause resumes at the same step; skip is final', () {
      final paused = const OnboardingProgress()
          .pauseAt(OnboardingStep.hint, now: now);
      expect(paused.isResumable, isTrue);
      expect(paused.step, OnboardingStep.hint);
      expect(paused.shouldAutoShow, isTrue);
      expect(paused.skip(now: now).shouldAutoShow, isFalse);
    });

    test('replay restarts, counts, and stays resumable', () {
      final done = const OnboardingProgress().complete(now: now);
      final replay = done.replay(now: now);
      expect(replay.step, OnboardingStep.welcome);
      expect(replay.replayCount, 1);
      expect(replay.completedSteps, isEmpty);
      expect(replay.shouldAutoShow, isTrue);
    });

    test('json round-trips and corrupt data falls back safely', () {
      final progress = const OnboardingProgress()
          .advancePast(OnboardingStep.welcome, now: now)
          .advancePast(OnboardingStep.drag, now: now);
      expect(OnboardingProgress.fromJson(progress.toJson()), progress);
      expect(
        OnboardingProgress.fromJson(const {'status': 'bogus', 'step': 99}),
        const OnboardingProgress(),
      );
      expect(
        OnboardingProgress.fromJson(const {
          'status': 'inProgress',
          'step': 99,
          'done': ['drag', 'nope'],
        }).step,
        OnboardingStep.finish,
      );
    });

    test('interactive steps are exactly the hands-on verbs', () {
      expect(
        OnboardingStep.values.where((s) => s.interactive).toList(),
        [
          OnboardingStep.drag,
          OnboardingStep.snap,
          OnboardingStep.hint,
          OnboardingStep.wheel,
          OnboardingStep.missions,
        ],
      );
      for (final step in OnboardingStep.values) {
        final text = onboardingStepText(step);
        expect(text.titleAr, isNotEmpty, reason: '$step');
        expect(text.bodyAr, isNotEmpty, reason: '$step');
      }
    });
  });

  group('upgraded Noor tips anti-nag', () {
    bool may(NoorTipContext context, NoorTipHistory history, DateTime at,
            {bool enabled = true}) =>
        noorTipMayShow(
          context: context,
          guideEnabled: enabled,
          history: history,
          now: at,
        );

    test('disabled guide silences every new context', () {
      for (final context in NoorTipContext.values) {
        expect(may(context, NoorTipHistory(), now, enabled: false), isFalse,
            reason: '$context');
        expect(may(context, NoorTipHistory(), now), isTrue,
            reason: '$context');
      }
    });

    test('daily caps, cooldowns and the global quiet gap hold', () {
      var history = NoorTipHistory().record(NoorTipContext.nearComplete, now);
      // Global gap blocks a different tip minutes later.
      expect(
        may(NoorTipContext.repeatedMiss, history,
            now.add(const Duration(minutes: 2))),
        isFalse,
      );
      // Near-complete is once per day even after the gap.
      expect(
        may(NoorTipContext.nearComplete, history,
            now.add(const Duration(hours: 6))),
        isFalse,
      );
      expect(
        may(NoorTipContext.nearComplete, history,
            now.add(const Duration(days: 1))),
        isTrue,
      );
      // Tutorial-resume has a lifetime cap of 3.
      history = NoorTipHistory()
          .record(NoorTipContext.tutorialResume, now)
          .record(NoorTipContext.tutorialResume,
              now.add(const Duration(days: 1)))
          .record(NoorTipContext.tutorialResume,
              now.add(const Duration(days: 2)));
      expect(
        may(NoorTipContext.tutorialResume, history,
            now.add(const Duration(days: 30))),
        isFalse,
      );
    });

    test('backwards clock never unlocks a tip; welcome-back needs 3 days',
        () {
      final history = NoorTipHistory().record(NoorTipContext.newWorld, now);
      expect(
        may(NoorTipContext.newWorld, history,
            now.subtract(const Duration(days: 1))),
        isFalse,
      );
      expect(noorIsReturning(lastSeenAt: null, now: now), isFalse);
      expect(
        noorIsReturning(
            lastSeenAt: now.subtract(const Duration(days: 2)), now: now),
        isFalse,
      );
      expect(
        noorIsReturning(
            lastSeenAt: now.subtract(const Duration(days: 4)), now: now),
        isTrue,
      );
    });

    test('tip history json round-trips; every tip has Arabic copy', () {
      final history = NoorTipHistory().record(NoorTipContext.welcomeBack, now);
      final restored = NoorTipHistory.fromJson(history.toJson());
      expect(restored.of(NoorTipContext.welcomeBack).total, 1);
      for (final context in NoorTipContext.values) {
        expect(noorTipText(context).ar, isNotEmpty, reason: '$context');
      }
    });

    test('new expressions map onto base owl poses', () {
      expect(NoorExpression.excited.base, GuideExpression.happy);
      expect(NoorExpression.proud.base, GuideExpression.happy);
      expect(NoorExpression.curious.base, GuideExpression.thinking);
      expect(NoorExpression.encouraging.base, GuideExpression.idle);
      expect(NoorExpressionX.fromGuide(GuideExpression.sleepy),
          NoorExpression.sleepy);
    });
  });

  group('store', () {
    test('shared-prefs store persists progress and tip history', () async {
      SharedPreferences.setMockInitialValues({});
      const store = SharedPrefsOnboardingStore();
      expect((await store.loadProgress()).shouldAutoShow, isTrue);
      await store.saveProgress(
          const OnboardingProgress().pauseAt(OnboardingStep.wheel, now: now));
      final loaded = await store.loadProgress();
      expect(loaded.step, OnboardingStep.wheel);
      expect(loaded.isResumable, isTrue);
      await store
          .saveTipHistory(NoorTipHistory().record(NoorTipContext.newWorld, now));
      expect((await store.loadTipHistory()).of(NoorTipContext.newWorld).total,
          1);
    });
  });

  // -------------------------------------------------------------------
  // Widgets
  // -------------------------------------------------------------------

  Future<MemoryOnboardingStore> pumpTutorial(
    WidgetTester tester, {
    OnboardingProgress initial = const OnboardingProgress(),
    VoidCallback? onFinished,
    VoidCallback? onSkipped,
    VoidCallback? onPaused,
  }) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemoryOnboardingStore(progress: initial);
    await tester.pumpWidget(MaterialApp(
      theme: puzzleTheme(true),
      home: OnboardingScreen(
        // Fresh state per pump: re-pumping the same type in one test
        // would otherwise retain the previous tutorial's step.
        key: UniqueKey(),
        initialProgress: initial,
        store: store,
        arabic: true,
        reduceMotion: true,
        onFinished: onFinished,
        onSkipped: onSkipped,
        onPaused: onPaused,
      ),
    ));
    await tester.pump();
    return store;
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  bool nextEnabled(WidgetTester tester) =>
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('onboarding-next')))
          .onPressed !=
      null;

  testWidgets('full Arabic tutorial: drag, snap, hint, wheel, missions',
      (tester) async {
    var finished = false;
    final store = await pumpTutorial(tester, onFinished: () => finished = true);

    // Welcome (RTL) -> drag. Next is locked until the piece is placed.
    expect(find.text('أهلًا بيك في PuzzleQuest!'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('أهلًا بيك في PuzzleQuest!'))),
        TextDirection.rtl);
    await tapKey(tester, 'onboarding-next');
    expect(find.text('اسحب القطعة'), findsOneWidget);
    expect(nextEnabled(tester), isFalse);

    // Tap-to-place fallback: tap the piece, then its slot.
    await tapKey(tester, 'onboarding-tray-piece');
    await tapKey(tester, 'onboarding-slot-0');
    expect(nextEnabled(tester), isTrue);
    await tapKey(tester, 'onboarding-next');

    // Snap step via a real drag onto the target slot.
    expect(find.text('التثبيت المغناطيسي'), findsOneWidget);
    final piece = find.byKey(const ValueKey('onboarding-tray-piece'));
    final slot = find.byKey(const ValueKey('onboarding-slot-1'));
    await tester.drag(
        piece, tester.getCenter(slot) - tester.getCenter(piece));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(nextEnabled(tester), isTrue);
    await tapKey(tester, 'onboarding-next');

    // Hint step: placement is gated until the hint is used.
    expect(find.text('زر التلميح'), findsOneWidget);
    expect(find.byKey(const ValueKey('onboarding-tray-piece')), findsNothing);
    await tapKey(tester, 'onboarding-hint-button');
    await tapKey(tester, 'onboarding-tray-piece');
    await tapKey(tester, 'onboarding-slot-2');
    expect(nextEnabled(tester), isTrue);
    await tapKey(tester, 'onboarding-next');

    // Practice wheel, then practice mission.
    expect(find.text('عجلة الحظ اليومية'), findsOneWidget);
    expect(nextEnabled(tester), isFalse);
    await tapKey(tester, 'onboarding-wheel-spin');
    expect(nextEnabled(tester), isTrue);
    await tapKey(tester, 'onboarding-next');
    expect(find.text('المهام والمكافآت'), findsOneWidget);
    await tapKey(tester, 'onboarding-mission-claim');
    await tapKey(tester, 'onboarding-next');

    // Finish completes and persists.
    expect(find.text('بقيت جاهز يا بطل!'), findsOneWidget);
    await tapKey(tester, 'onboarding-next');
    expect(finished, isTrue);
    expect(store.progress.status, OnboardingStatus.completed);
    expect(store.progress.shouldAutoShow, isFalse);
  });

  testWidgets('skip ends forever; close pauses and resumes in place',
      (tester) async {
    var skipped = false;
    var store = await pumpTutorial(tester, onSkipped: () => skipped = true);
    await tapKey(tester, 'onboarding-skip');
    expect(skipped, isTrue);
    expect(store.progress.status, OnboardingStatus.skipped);

    var paused = false;
    store = await pumpTutorial(
      tester,
      initial: const OnboardingProgress(
        status: OnboardingStatus.inProgress,
        stepIndex: 2, // snap, first piece pre-placed
      ),
      onPaused: () => paused = true,
    );
    expect(find.text('التثبيت المغناطيسي'), findsOneWidget);
    await tapKey(tester, 'onboarding-close');
    expect(paused, isTrue);
    expect(store.progress.status, OnboardingStatus.inProgress);
    expect(store.progress.step, OnboardingStep.snap);
    expect(store.progress.shouldAutoShow, isTrue);
  });

  testWidgets('wrong slot is a gentle miss, not a lock', (tester) async {
    await pumpTutorial(
      tester,
      initial: const OnboardingProgress(
        status: OnboardingStatus.inProgress,
        stepIndex: 1, // drag
      ),
    );
    await tapKey(tester, 'onboarding-tray-piece');
    await tapKey(tester, 'onboarding-slot-2'); // wrong slot
    expect(nextEnabled(tester), isFalse);
    await tapKey(tester, 'onboarding-tray-piece');
    await tapKey(tester, 'onboarding-slot-0'); // right slot
    expect(nextEnabled(tester), isTrue);
  });

  testWidgets('Noor renders every expression, still under reduced motion',
      (tester) async {
    for (final expression in NoorExpression.values) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: NoorAvatar(
            expression: expression,
            quality: LifeQuality.still,
            size: 96,
          ),
        ),
      ));
      await tester.pump();
      expect(find.byType(GuideMascot), findsOneWidget, reason: '$expression');
      expect(tester.takeException(), isNull, reason: '$expression');
    }
  });

  testWidgets('speech bubble is RTL Arabic with dismiss and action',
      (tester) async {
    var dismissed = false;
    var acted = false;
    await tester.pumpWidget(MaterialApp(
      theme: puzzleTheme(true),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: NoorSpeechBubble(
            expression: NoorExpression.encouraging,
            quality: LifeQuality.still,
            title: 'نور',
            text: 'إنت قدها! كمّل كده.',
            actionLabel: 'أكمل الشرح',
            onAction: () => acted = true,
            onDismiss: () => dismissed = true,
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('إنت قدها! كمّل كده.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('noor-bubble-action')));
    await tester.tap(find.byKey(const ValueKey('noor-bubble-dismiss')));
    expect(acted, isTrue);
    expect(dismissed, isTrue);
  });

  group('Noor tip runtime wiring (integration)', () {
    test('shows once, records history, never interrupts a visible tip',
        () async {
      final store = MemoryOnboardingStore();
      final tips = GuideTips(noorStore: store, now: () => now);
      expect(
        await tips.maybeShowNoorTip(
            context: NoorTipContext.repeatedMiss, guideEnabled: true),
        isTrue,
      );
      expect(tips.current.value?.noorContext, NoorTipContext.repeatedMiss);
      expect(tips.current.value?.noorExpression,
          NoorExpression.encouraging);
      expect(store.tipHistory.of(NoorTipContext.repeatedMiss).total, 1);
      // Visible tip is never interrupted, even by another context.
      expect(
        await tips.maybeShowNoorTip(
            context: NoorTipContext.nearComplete, guideEnabled: true),
        isFalse,
      );
      tips.dismiss();
      // Global quiet gap caps an immediate second Noor tip.
      expect(
        await tips.maybeShowNoorTip(
            context: NoorTipContext.nearComplete, guideEnabled: true),
        isFalse,
      );
    });

    test('disabled guide shows and records nothing', () async {
      final store = MemoryOnboardingStore();
      final tips = GuideTips(noorStore: store, now: () => now);
      expect(
        await tips.maybeShowNoorTip(
            context: NoorTipContext.welcomeBack, guideEnabled: false),
        isFalse,
      );
      expect(tips.current.value, isNull);
      expect(store.tipHistory.of(NoorTipContext.welcomeBack).total, 0);
    });
  });

  testWidgets('settings shows the tutorial replay entry when wired',
      (tester) async {
    tester.view.physicalSize = const Size(900, 5200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var replayed = false;
    await tester.pumpWidget(MaterialApp(
      theme: puzzleTheme(true),
      home: PqSettingsScreen(
        controller: PqSettingsController(),
        onReplayTutorial: () => replayed = true,
      ),
    ));
    await tester.pump();
    final tile = find.byKey(const ValueKey('settings-replay-tutorial'));
    expect(tile, findsOneWidget);
    expect(find.text('إعادة شرح اللعبة مع نور'), findsOneWidget);
    await tester.tap(tile);
    expect(replayed, isTrue);
  });
}
