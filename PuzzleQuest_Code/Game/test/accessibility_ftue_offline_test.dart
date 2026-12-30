import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:puzzlequest_game/core/accessibility_policy.dart';
import 'package:puzzlequest_game/core/guide_policy.dart';
import 'package:puzzlequest_game/core/models.dart';
import 'package:puzzlequest_game/core/offline_journal.dart';

PuzzlePieceSpec piece(String id) => PuzzlePieceSpec(
      id: id,
      imagePath: '16_pieces/$id.png',
      target: const [0, 0, 100, 100],
      anchor: const [0, 0],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FTUE: first puzzle in under 60 seconds', () {
    test('budgets sum under 60s and player is in-puzzle by 15s', () {
      expect(FtuePlan.totalBudget, const Duration(seconds: 53));
      expect(FtuePlan.totalBudget.inSeconds,
          lessThan(FtuePlan.maxTotalBudget.inSeconds));
      expect(FtuePlan.budgetToFirstPuzzle, const Duration(seconds: 15));
      expect(FtuePlan.firstPuzzlePieceCount, 16);
    });

    test('no account, ad, shop or wheel gates the first puzzle', () {
      expect(FtuePlan.requiresAccountBeforeFirstPuzzle, isFalse);
      expect(FtuePlan.requiresRewardedAdBeforeFirstPuzzle, isFalse);
      expect(FtuePlan.showsShopOrWheelBeforeFirstPuzzle, isFalse);
      for (final spec in FtuePlan.steps) {
        expect(spec.skippable, isTrue, reason: '${spec.step} skippable');
        expect(spec.text.ar, isNotEmpty, reason: '${spec.step} ar');
        expect(spec.text.en, isNotEmpty, reason: '${spec.step} en');
      }
      // Only the two pre-puzzle steps may block the board.
      expect(
        FtuePlan.steps.where((s) => s.blocksPuzzle).map((s) => s.step),
        [FtueStep.languageAndWelcome, FtueStep.startFirstPuzzle],
      );
    });

    test('progress advances idempotently, resumes, and round-trips', () {
      final start = DateTime(2026, 12, 29, 12);
      var progress = const FtueProgress();
      expect(progress.nextStep, FtueStep.languageAndWelcome);
      progress = progress.advance(FtueStep.languageAndWelcome, now: start);
      progress = progress.advance(FtueStep.languageAndWelcome, now: start);
      expect(progress.completedSteps, hasLength(1));
      expect(progress.nextStep, FtueStep.startFirstPuzzle);
      expect(progress.isInsideFirstPuzzle, isFalse);
      progress = progress.advance(FtueStep.startFirstPuzzle);
      expect(progress.isInsideFirstPuzzle, isTrue);

      final restored = FtueProgress.fromJson(
          jsonDecode(jsonEncode(progress.toJson())) as Map<String, dynamic>);
      expect(restored.nextStep, FtueStep.dragFirstPiece,
          reason: 'killed mid-FTUE resumes at the next step');
      expect(restored.withinBudget(start.add(const Duration(seconds: 59))),
          isTrue);
      expect(restored.withinBudget(start.add(const Duration(seconds: 61))),
          isFalse);
    });

    test('skip is final; returning players never re-enter FTUE', () {
      final skipped = const FtueProgress().skip();
      expect(skipped.nextStep, isNull);
      expect(
          ftueShouldRun(progress: skipped, hasCompletedAnyPuzzle: false),
          isFalse);
      expect(
          ftueShouldRun(
              progress: const FtueProgress(), hasCompletedAnyPuzzle: true),
          isFalse);
      expect(
          ftueShouldRun(
              progress: const FtueProgress(), hasCompletedAnyPuzzle: false),
          isTrue);
      expect(
          ftueShouldRun(
              progress: const FtueProgress(),
              hasCompletedAnyPuzzle: false,
              guideEnabled: false),
          isFalse);
      // Garbage storage is a fresh progress, not a crash or a skip.
      expect(FtueProgress.fromJson(const {'steps': 'junk'}).nextStep,
          FtueStep.languageAndWelcome);
    });

    test('AR copy is RTL, EN copy is LTR', () {
      final ar = ftueStepCopy(FtueStep.dragFirstPiece, arabic: true);
      final en = ftueStepCopy(FtueStep.dragFirstPiece, arabic: false);
      expect(ar.isRtl, isTrue);
      expect(en.isRtl, isFalse);
      expect(ar.body, contains('اسحب'));
      expect(en.body, contains('Drag'));
    });
  });

  group('accessibility policy', () {
    test('large pieces cap the offered board; explicit choice wins', () {
      expect(recommendedPieceCount(100, PieceSizePreference.standard), 100);
      expect(recommendedPieceCount(100, PieceSizePreference.large), 36);
      expect(recommendedPieceCount(100, PieceSizePreference.extraLarge), 16);
      expect(recommendedPieceCount(36, PieceSizePreference.extraLarge), 16);
      expect(recommendedPieceCount(16, PieceSizePreference.extraLarge), 16);
      expect(
          recommendedPieceCount(100, PieceSizePreference.extraLarge,
              explicitChoice: true),
          100,
          reason: 'accessibility defaults never lock a player out');
      expect(trayPieceScale(PieceSizePreference.extraLarge),
          greaterThan(trayPieceScale(PieceSizePreference.standard)));
      expect(snapToleranceMultiplier(PieceSizePreference.large),
          greaterThan(1.0));
      expect(minTouchTargetDp(PieceSizePreference.standard), 48);
      expect(minTouchTargetDp(PieceSizePreference.extraLarge), 64);
    });

    test('colour-vision cues never rely on colour or red-vs-green alone', () {
      for (final mode in ColorVisionMode.values) {
        final correct = cueFor(PqStateCue.correct, mode);
        final wrong = cueFor(PqStateCue.wrong, mode);
        expect(correct.shape, 'check', reason: '$mode');
        expect(wrong.shape, 'cross', reason: '$mode');
        expect(correct.pattern, isNot(wrong.pattern), reason: '$mode');
        expect(correct.argb, isNot(wrong.argb), reason: '$mode');
        expect(correct.labelAr, isNotEmpty);
        expect(wrong.labelEn, isNotEmpty);
      }
      // Protan/deutan palettes use the blue-vs-orange axis.
      expect(cueFor(PqStateCue.correct, ColorVisionMode.deuteranopia).argb,
          0xFF0072B2);
      expect(cueFor(PqStateCue.wrong, ColorVisionMode.protanopia).argb,
          0xFFD55E00);
    });

    test('reduced motion: in-app OR system wins, durations settle to zero',
        () {
      expect(resolveAccessibility().reduceMotion, isFalse);
      expect(
          resolveAccessibility(systemDisableAnimations: true).reduceMotion,
          isTrue);
      expect(
          resolveAccessibility(
                  preferences:
                      const AccessibilityPreferences(reduceMotion: true))
              .reduceMotion,
          isTrue);
      final reduced = resolveAccessibility(systemDisableAnimations: true);
      expect(reduced.animationDuration(const Duration(milliseconds: 300)),
          Duration.zero);
      expect(reduced.allowDecorativeMotion, isFalse);
      expect(
          resolveAccessibility()
              .animationDuration(const Duration(milliseconds: 300)),
          const Duration(milliseconds: 300));
    });

    test('text scale combines OS and player values, clamped both ways', () {
      expect(resolveAccessibility(systemTextScale: 1.3).textScale,
          closeTo(1.3, 0.001));
      expect(
          resolveAccessibility(
                  preferences:
                      const AccessibilityPreferences(textScale: 1.5),
                  systemTextScale: 2.0)
              .textScale,
          AccessibilityPreferences.maxTextScale);
      expect(resolveAccessibility(systemTextScale: 0.5).textScale,
          AccessibilityPreferences.minTextScale);
      expect(resolveAccessibility(systemTextScale: double.nan).textScale, 1.0);
      expect(clampUserTextScale(99), AccessibilityPreferences.maxUserTextScale);
      expect(resolveAccessibility(systemTextScale: 1.6).lineHeightMultiplier,
          greaterThan(resolveAccessibility().lineHeightMultiplier));
    });

    test('AR is RTL and EN is LTR, including signs and icon mirroring', () {
      expect(PqLanguage.ar.isRtl, isTrue);
      expect(PqLanguage.ar.directionName, 'rtl');
      expect(PqLanguage.en.isRtl, isFalse);
      expect(PqLanguage.ar.endSign, -1.0);
      expect(PqLanguage.en.endSign, 1.0);
      expect(pqLanguageFrom('en-US'), PqLanguage.en);
      expect(pqLanguageFrom('junk'), PqLanguage.ar);
      expect(pqLanguageFrom(null, arabic: false), PqLanguage.en);
      expect(mirrorsInRtl('arrow_forward'), isTrue);
      expect(mirrorsInRtl('play'), isFalse);
      expect(mirrorsInRtl('check'), isFalse);
    });

    test('preferences round-trip and tolerate corrupt storage', () {
      const prefs = AccessibilityPreferences(
        language: PqLanguage.en,
        pieceSize: PieceSizePreference.large,
        colorVision: ColorVisionMode.tritanopia,
        reduceMotion: true,
        highContrast: true,
        textScale: 1.25,
      );
      final restored = AccessibilityPreferences.fromJson(
          jsonDecode(jsonEncode(prefs.toJson())) as Map<String, dynamic>);
      expect(restored.language, PqLanguage.en);
      expect(restored.pieceSize, PieceSizePreference.large);
      expect(restored.colorVision, ColorVisionMode.tritanopia);
      expect(restored.reduceMotion, isTrue);
      expect(restored.largePieces, isTrue);
      expect(restored.textScale, 1.25);

      final corrupt = AccessibilityPreferences.fromJson(const {
        'language': 42,
        'piece_size': 'huge',
        'text_scale': 'big',
      });
      expect(corrupt.language, PqLanguage.ar);
      expect(corrupt.pieceSize, PieceSizePreference.standard);
      expect(corrupt.textScale, 1.0);
      expect(corrupt.patternCues, isTrue);
    });

    test('semantics labels state position and state in words, AR and EN',
        () {
      expect(
          pieceSemanticsLabel(
              language: PqLanguage.ar, index: 0, total: 16, placed: true),
          contains('محطوطة'));
      expect(
          pieceSemanticsLabel(
              language: PqLanguage.en, index: 99, total: 16, placed: false),
          'Piece 16 of 16, not placed yet');
      for (final entry in accessibilityCopy.entries) {
        expect(entry.value.ar, isNotEmpty, reason: entry.key);
        expect(entry.value.en, isNotEmpty, reason: entry.key);
      }
    });
  });

  group('offline resume and reconciliation', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('resume restores placed pieces, pending IDs and elapsed time',
        () async {
      final journal = PlacementJournal('attempt-resume');
      await journal.add(piece('piece_000'));
      await journal.add(piece('piece_001'));
      journal.recordElapsedMs(45000);
      journal.recordElapsedMs(1000); // clock rewind must not rewind play
      await journal.persist();

      final restored = await PlacementJournal.restore('attempt-resume');
      expect(restored.placed, {'piece_000', 'piece_001'});
      expect(restored.events.map((e) => e['event_id']),
          journal.events.map((e) => e['event_id']));
      final resume = restored.resumeState(totalPieces: 16);
      expect(resume.placedCount, 2);
      expect(resume.pendingCount, 2);
      expect(resume.elapsedMs, 45000);
      expect(resume.canResume, isTrue);
      expect(resume.rewardState, OfflineRewardState.notEarned);
      expect(resume.mayClaimRewardLocally, isFalse);
    });

    test('replay is idempotent: same IDs, same operation key, no dupes',
        () async {
      final journal = PlacementJournal('attempt-replay');
      await journal.add(piece('piece_000'));
      await journal.add(piece('piece_000')); // duplicate placement ignored
      await journal.add(piece('piece_001'));
      expect(journal.events, hasLength(2));

      final first = journal.reconcile(serverState: 'playing');
      expect(first.action, OfflineReconcileAction.replayPending);
      expect(first.pendingEvents, hasLength(2));
      expect(first.operationKey, isNotEmpty);
      expect(first.mayClaimRewardLocally, isFalse);

      // Simulate crash after replay, before acknowledgement: reconcile
      // again and the exact same operation must come back.
      final second = journal.reconcile(serverState: 'playing');
      expect(second.operationKey, first.operationKey);
      expect(second.pendingEvents.map((e) => e['event_id']),
          first.pendingEvents.map((e) => e['event_id']));

      await journal.applyReconciliation(first);
      final third = journal.reconcile(serverState: 'playing');
      expect(third.operationKey, first.operationKey);
      expect(journal.events, hasLength(2));
    });

    test('server-acknowledged pieces are not resent; stale local drops',
        () async {
      final journal = PlacementJournal('attempt-ack');
      await journal.add(piece('piece_000'));
      await journal.add(piece('piece_001'));
      journal.placed.add('piece_999'); // stale local-only placement

      final result = journal.reconcile(
        serverState: 'paused',
        serverPlacedIds: {'piece_000'},
        validPieceIds: {'piece_000', 'piece_001'},
      );
      expect(result.acknowledgedPieceIds, {'piece_000'});
      expect(result.pendingEvents.map((e) => e['piece_id']), ['piece_001']);
      expect(result.placedIds, {'piece_000', 'piece_001'},
          reason: 'server set wins; stale piece_999 is not resurrected');

      await journal.applyReconciliation(result);
      expect(journal.placed, {'piece_000', 'piece_001'});
      expect(journal.events, hasLength(1));
    });

    test('server-completed discards journal and never re-claims reward',
        () async {
      final journal = PlacementJournal('attempt-done');
      await journal.add(piece('piece_000'));
      final result = journal.reconcile(
        serverState: 'completed',
        serverPlacedIds: {'piece_000'},
        totalPieces: 1,
      );
      expect(result.action, OfflineReconcileAction.discardServerCompleted);
      expect(result.pendingEvents, isEmpty);
      expect(result.operationKey, isEmpty);
      expect(result.rewardState, OfflineRewardState.serverConfirmed);
      expect(result.mayClaimRewardLocally, isFalse);

      await journal.applyReconciliation(result);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('pq.attempt.attempt-done'), isNull);
    });

    test('local completion is only pending server confirmation', () async {
      final journal = PlacementJournal('attempt-local-complete',
          offlineTicket: true);
      await journal.add(piece('piece_000'));
      final resume = journal.resumeState(totalPieces: 1);
      expect(resume.isLocallyComplete, isTrue);
      expect(resume.canResume, isFalse);
      expect(resume.rewardState,
          OfflineRewardState.pendingServerConfirmation);
      expect(resume.mayClaimRewardLocally, isFalse);

      final offline = journal.reconcile(totalPieces: 1);
      expect(offline.action, OfflineReconcileAction.resumeLocal);
      expect(offline.rewardState,
          OfflineRewardState.pendingServerConfirmation);
    });

    test('terminal/unknown server state keeps journal, replays nothing',
        () async {
      final journal = PlacementJournal('attempt-expired');
      await journal.add(piece('piece_000'));
      for (final state in ['timed_out', 'expired', 'something_new']) {
        final result = journal.reconcile(serverState: state);
        expect(result.action, OfflineReconcileAction.keepForReview,
            reason: state);
        expect(result.pendingEvents, isEmpty, reason: state);
        expect(result.operationKey, isEmpty, reason: state);
        expect(result.rewardState, OfflineRewardState.notEarned,
            reason: state);
      }
      await journal.applyReconciliation(
          journal.reconcile(serverState: 'timed_out'));
      expect(journal.events, hasLength(1),
          reason: 'evidence preserved untouched');
    });

    test('restore dedupes a crash-duplicated journal, first event wins',
        () async {
      SharedPreferences.setMockInitialValues({
        'pq.attempt.attempt-dupe': jsonEncode({
          'attempt_id': 'attempt-dupe',
          'events': [
            {'event_id': 'e1', 'piece_id': 'piece_000', 'anchor': [0, 0]},
            {'event_id': 'e1', 'piece_id': 'piece_000', 'anchor': [0, 0]},
            {'event_id': 'e2', 'piece_id': 'piece_000', 'anchor': [0, 0]},
            {'event_id': 'e3', 'piece_id': 'piece_001', 'anchor': [0, 0]},
            {'event_id': '', 'piece_id': 'piece_002', 'anchor': [0, 0]},
          ],
          'placed': ['piece_000', 'piece_001', ''],
          'elapsed_ms': -50,
        }),
      });
      final restored = await PlacementJournal.restore('attempt-dupe');
      expect(restored.events.map((e) => e['event_id']), ['e1', 'e3']);
      expect(restored.placed, {'piece_000', 'piece_001'});
      expect(restored.elapsedMs, 0);
    });

    test('corrupt journal is quarantined, resume starts clean', () async {
      SharedPreferences.setMockInitialValues({
        'pq.attempt.attempt-corrupt': '{not json',
      });
      final restored = await PlacementJournal.restore('attempt-corrupt');
      expect(restored.events, isEmpty);
      expect(restored.placed, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('pq.attempt_corrupt.attempt-corrupt'),
          '{not json');
      expect(prefs.getString('pq.attempt.attempt-corrupt'), isNull);
    });

    test('acknowledgement keeps placed state for resume', () async {
      final journal = PlacementJournal('attempt-ack-placed');
      await journal.add(piece('piece_000'));
      await journal.acknowledgePieces({'piece_000', 'piece_001'});
      expect(journal.events, isEmpty);
      expect(journal.placed, {'piece_000', 'piece_001'});
      final restored =
          await PlacementJournal.restore('attempt-ack-placed');
      expect(restored.placed, {'piece_000', 'piece_001'});
      expect(restored.events, isEmpty);
    });
  });
}
