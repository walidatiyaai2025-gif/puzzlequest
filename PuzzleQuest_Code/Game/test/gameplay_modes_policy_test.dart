import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/gameplay_modes_policy.dart';
import 'package:puzzlequest_game/core/session.dart';
import 'package:puzzlequest_game/game/timed_preview.dart';
import 'package:puzzlequest_game/widgets/puzzle_board_guides.dart';

void main() {
  group('piece-count difficulty', () {
    test('supported counts, difficulty, grid and normalization', () {
      expect(supportedPieceCounts, [16, 36, 64, 100]);
      expect(difficultyForPieceCount(16), PieceDifficulty.relaxed);
      expect(difficultyForPieceCount(36), PieceDifficulty.classic);
      expect(difficultyForPieceCount(64), PieceDifficulty.challenge);
      expect(difficultyForPieceCount(100), PieceDifficulty.expert);
      expect(gridSizeForPieceCount(16), 4);
      expect(gridSizeForPieceCount(100), 10);
      expect(gridSizeForPieceCount(0), 1);
      expect(normalizePieceCount(0), 16);
      expect(normalizePieceCount(26), 16, reason: 'ties snap down');
      expect(normalizePieceCount(30), 36);
      expect(normalizePieceCount(999), 100);
    });

    test('timed limits mirror PuzzleGameplayPolicy', () {
      expect(timedLimitSeconds(16), 120);
      expect(timedLimitSeconds(32), 150);
      expect(timedLimitSeconds(36), 240);
      expect(timedLimitSeconds(100), 240);
    });
  });

  group('zen vs timed', () {
    test('zen has no countdown, timeout or metered preview', () {
      final zen = gameplayModeProfile(mode: GameplayMode.zen, pieceCount: 64);
      expect(zen.isZen, isTrue);
      expect(zen.showsCountdown, isFalse);
      expect(zen.failsOnTimeout, isFalse);
      expect(zen.timeLimitSeconds, isNull);
      expect(zen.previewSeconds, isNull);
      expect(zen.presentsAsVerifiedTimed, isFalse);
      expect(zen.difficulty, PieceDifficulty.challenge);
    });

    test('timed keeps countdown, timeout and requested preview', () {
      final timed =
          gameplayModeProfile(mode: GameplayMode.timed, pieceCount: 16);
      expect(timed.showsCountdown, isTrue);
      expect(timed.failsOnTimeout, isTrue);
      expect(timed.timeLimitSeconds, 120);
      expect(timed.previewSeconds, 10);
    });

    test('unknown persisted mode falls back to timed, never zen', () {
      expect(gameplayModeFromName('zen'), GameplayMode.zen);
      expect(gameplayModeFromName('timed'), GameplayMode.timed);
      expect(gameplayModeFromName('bogus'), GameplayMode.timed);
      expect(gameplayModeFromName(null), GameplayMode.timed);
    });
  });

  group('zoom/pan bounds', () {
    test('max zoom grows with piece count and scale is clamped', () {
      expect(BoardZoomPolicy.maxScaleForPieceCount(16), 2);
      expect(BoardZoomPolicy.maxScaleForPieceCount(36), 2.5);
      expect(BoardZoomPolicy.maxScaleForPieceCount(64), 3);
      expect(BoardZoomPolicy.maxScaleForPieceCount(100), 4);
      expect(BoardZoomPolicy.clampScale(0.5, pieceCount: 16), 1);
      expect(BoardZoomPolicy.clampScale(99, pieceCount: 16), 2);
      expect(BoardZoomPolicy.clampScale(double.nan, pieceCount: 16), 1);
      expect(BoardZoomPolicy.clampScale(double.infinity, pieceCount: 16), 1);
    });

    test('pan always keeps the scaled board covering the viewport', () {
      // At fit there is exactly one legal pan.
      expect(
        BoardZoomPolicy.clampPan(
            panX: -50, panY: 50, scale: 1,
            viewportWidth: 300, viewportHeight: 300, pieceCount: 36),
        (x: 0.0, y: 0.0),
      );
      // Scale 2 on 300px: pan range is [-300, 0] per axis.
      expect(
        BoardZoomPolicy.clampPan(
            panX: 40, panY: -999, scale: 2,
            viewportWidth: 300, viewportHeight: 300, pieceCount: 36),
        (x: 0.0, y: -300.0),
      );
      expect(
        BoardZoomPolicy.clampPan(
            panX: double.nan, panY: -10, scale: 2,
            viewportWidth: 300, viewportHeight: 300, pieceCount: 36),
        (x: 0.0, y: -10.0),
      );
    });

    test('zoomAbout keeps the focal point stationary, then clamps', () {
      final zoomed = BoardZoomPolicy.zoomAbout(
        currentScale: 1, panX: 0, panY: 0, targetScale: 2,
        focalX: 150, focalY: 150,
        viewportWidth: 300, viewportHeight: 300, pieceCount: 36,
      );
      expect(zoomed.scale, 2);
      expect(zoomed.panX, -150);
      expect(zoomed.panY, -150);
      // Corner focal point cannot pan the board into empty space.
      final corner = BoardZoomPolicy.zoomAbout(
        currentScale: 1, panX: 0, panY: 0, targetScale: 99,
        focalX: 0, focalY: 300,
        viewportWidth: 300, viewportHeight: 300, pieceCount: 16,
      );
      expect(corner.scale, 2, reason: 'clamped to the 16-piece ceiling');
      expect(corner.panX, 0);
      expect(corner.panY, -300);
    });

    test('double-tap toggles fit <-> reading zoom', () {
      expect(
          BoardZoomPolicy.doubleTapTargetScale(
              currentScale: 1, pieceCount: 100),
          2);
      expect(
          BoardZoomPolicy.doubleTapTargetScale(
              currentScale: 2, pieceCount: 100),
          1);
      expect(BoardZoomPolicy.isZoomed(1), isFalse);
      expect(BoardZoomPolicy.isZoomed(1.5), isTrue);
    });
  });

  group('ghost preview', () {
    test('timed ghost matches the historical 0.28 and fades with progress',
        () {
      expect(
          GhostPreviewPolicy.opacity(mode: GameplayMode.timed, enabled: true),
          0.28);
      expect(
          GhostPreviewPolicy.opacity(
              mode: GameplayMode.timed, enabled: true, placedFraction: 1),
          closeTo(0.12, 1e-9));
      expect(
          GhostPreviewPolicy.opacity(
              mode: GameplayMode.timed, enabled: true, placedFraction: 5),
          closeTo(0.12, 1e-9),
          reason: 'fraction is clamped');
    });

    test('zen ghost is steadier, disabled is invisible, cap holds', () {
      expect(
          GhostPreviewPolicy.opacity(
              mode: GameplayMode.zen, enabled: true, placedFraction: 1),
          0.35);
      expect(
          GhostPreviewPolicy.opacity(mode: GameplayMode.zen, enabled: false),
          0);
      expect(
          GhostPreviewPolicy.opacity(
              mode: GameplayMode.zen, enabled: true, placedFraction: double.nan),
          0.35);
      for (final mode in GameplayMode.values) {
        expect(
            GhostPreviewPolicy.opacity(mode: mode, enabled: true),
            lessThanOrEqualTo(GhostPreviewPolicy.maxOpacity));
      }
    });
  });

  group('reduced motion', () {
    test('either signal stills animation but never user zoom', () {
      for (final motion in [
        resolveBoardMotion(reduceMotion: true, disableAnimations: false),
        resolveBoardMotion(reduceMotion: false, disableAnimations: true),
      ]) {
        expect(motion.reduced, isTrue);
        expect(motion.zoomAnimation, Duration.zero);
        expect(motion.ghostFade, Duration.zero);
        expect(motion.allowsDecorativePulse, isFalse);
        expect(motion.allowsUserZoom, isTrue);
      }
      final full =
          resolveBoardMotion(reduceMotion: false, disableAnimations: false);
      expect(full.reduced, isFalse);
      expect(full.zoomAnimation, greaterThan(Duration.zero));
    });
  });

  group('widgets', () {
    testWidgets('ghost preview opacity + reduced-motion fade', (tester) async {
      Widget host({required bool disableAnimations}) => MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: disableAnimations),
              child: const Scaffold(
                body: PuzzleGhostPreview(
                  mode: GameplayMode.timed,
                  placedFraction: 0.5,
                  child: SizedBox(width: 100, height: 100),
                ),
              ),
            ),
          );
      await tester.pumpWidget(host(disableAnimations: false));
      var opacity = tester.widget<AnimatedOpacity>(
          find.byType(AnimatedOpacity));
      expect(opacity.opacity, closeTo(0.20, 1e-9));
      expect(opacity.duration, greaterThan(Duration.zero));
      await tester.pumpWidget(host(disableAnimations: true));
      opacity =
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(opacity.duration, Duration.zero);
    });

    testWidgets('board viewport bounds + double-tap zoom (reduced motion)',
        (tester) async {
      final scales = <double>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 300,
              child: PuzzleBoardViewport(
                pieceCount: 100,
                reduceMotion: true,
                onZoomChanged: scales.add,
                child: const ColoredBox(color: Colors.teal),
              ),
            ),
          ),
        ),
      ));
      final viewer =
          tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
      expect(viewer.minScale, 1);
      expect(viewer.maxScale, 4);
      expect(viewer.boundaryMargin, EdgeInsets.zero);

      await tester.tap(find.byType(PuzzleBoardViewport));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.byType(PuzzleBoardViewport));
      await tester.pump(const Duration(milliseconds: 400));
      expect(scales, isNotEmpty);
      expect(scales.last, 2, reason: 'jump cut, no animation to wait for');

      await tester.tap(find.byType(PuzzleBoardViewport));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.byType(PuzzleBoardViewport));
      await tester.pump(const Duration(milliseconds: 400));
      expect(scales.last, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('guides skip placed pieces and honour ghost opacity',
        (tester) async {
      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(100, 0)
        ..lineTo(100, 100)
        ..lineTo(0, 100)
        ..close();
      const placed = {'piece_0'};
      final painter = PuzzleBoardGuides(
        boardSize: 960,
        contours: {'piece_0': path, 'piece_1': path},
        opacity: 0.28,
        placedIds: placed,
        zoomScale: 2,
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
              width: 200, height: 200, child: CustomPaint(painter: painter)),
        ),
      ));
      expect(tester.takeException(), isNull);
      expect(
        painter.shouldRepaint(PuzzleBoardGuides(
          boardSize: 960,
          contours: painter.contours,
          opacity: 1,
          placedIds: placed,
          zoomScale: 2,
        )),
        isTrue,
      );
    });

    testWidgets('zen local preview is unmetered, ghosted and zoomable',
        (tester) async {
      // 1x1 transparent PNG.
      final image = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=');
      var closed = false;
      final session = PuzzleSession()..arabic = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 340,
            child: TimedPreview(
              session: session,
              attemptId: '',
              entitlementId: '',
              image: image,
              remainingMs: 0,
              inline: true,
              mode: GameplayMode.zen,
              pieceCount: 100,
              ghost: true,
              reduceMotion: true,
              onClosed: () => closed = true,
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('Zen — no timer'), findsOneWidget);
      final viewer =
          tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
      expect(viewer.maxScale, 4);
      final opacity =
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(opacity.opacity, 0.35);
      expect(opacity.duration, Duration.zero);
      // No countdown ever fires in zen-local, even long past 0 ms.
      await tester.pump(const Duration(seconds: 30));
      expect(closed, isFalse);
      await tester.tap(find.text('Close preview'));
      await tester.pump();
      expect(closed, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
