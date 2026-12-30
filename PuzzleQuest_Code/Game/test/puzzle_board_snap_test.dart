import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/game/puzzle_board.dart';

void main() {
  group('BoardGeometry 960 space', () {
    test('square viewport maps board corners exactly, unmirrored', () {
      const geometry =
          BoardGeometry(viewportWidth: 480, viewportHeight: 480);
      expect(geometry.scale, 0.5);
      expect(geometry.boardToScreen(Offset.zero), Offset.zero);
      expect(geometry.boardToScreen(const Offset(960, 960)),
          const Offset(480, 480));
      // Board-left stays screen-left: RTL never mirrors the artwork/anchors.
      expect(geometry.boardToScreen(const Offset(96, 0)).dx, 48);
      expect(geometry.screenToBoard(const Offset(48, 24)),
          const Offset(96, 48));
    });

    test('non-square viewport letterboxes instead of stretching', () {
      const geometry =
          BoardGeometry(viewportWidth: 600, viewportHeight: 400);
      expect(geometry.side, 400);
      expect(geometry.origin, const Offset(100, 0));
      expect(geometry.boardToScreen(const Offset(960, 960)),
          const Offset(500, 400));
      expect(geometry.screenToBoard(const Offset(500, 400)),
          const Offset(960, 960));
    });

    test('padded target rect keeps negative tab padding; malformed is null',
        () {
      const geometry =
          BoardGeometry(viewportWidth: 960, viewportHeight: 960);
      expect(geometry.targetRectScreen([-65, -65, 370, 370]),
          const Rect.fromLTWH(-65, -65, 370, 370));
      expect(geometry.targetRectScreen([0, 0, 10]), isNull);
      expect(geometry.targetRectScreen([0, 0, double.nan, 10]), isNull);
      const degenerate = BoardGeometry(viewportWidth: 0, viewportHeight: 0);
      expect(degenerate.screenToBoard(const Offset(10, 10)), Offset.zero);
    });
  });

  group('magnetic snap', () {
    // Manifest thresholds/cells for 16/36/64/100 on the 960 board.
    const cases = <int, (double, double)>{
      16: (53, 240),
      36: (35, 160),
      64: (26, 120),
      100: (21, 96),
    };
    test('acceptance is exactly the manifest threshold at every size', () {
      for (final entry in cases.entries) {
        final (threshold, cell) = entry.value;
        SnapEvaluation at(double dx) => evaluateSnap(
              candidate: Offset(dx, 0),
              expected: Offset.zero,
              threshold: threshold,
              cellSize: cell,
            );
        expect(at(threshold).accepted, isTrue, reason: '${entry.key}');
        expect(at(threshold + 0.01).accepted, isFalse,
            reason: '${entry.key} magnet must not widen acceptance');
        expect(at(0).strength, 1);
        expect(at(cell).strength, 0);
        expect(at(cell).near, isFalse);
        // Attraction never reaches past half a cell (neighbouring slot).
        expect(at(0).attractionRadius, lessThanOrEqualTo(cell / 2));
        expect(at(0).attractionRadius, greaterThan(threshold));
      }
    });

    test('pull eases candidate toward target without teleporting', () {
      final result = evaluateSnap(
        candidate: const Offset(40, 0),
        expected: Offset.zero,
        threshold: 35,
        cellSize: 160,
      );
      expect(result.accepted, isFalse);
      expect(result.near, isTrue);
      expect(result.pulledCandidate.dx, lessThan(40));
      expect(result.pulledCandidate.dx, greaterThan(0));
      final onTarget = evaluateSnap(
        candidate: Offset.zero,
        expected: Offset.zero,
        threshold: 35,
        cellSize: 160,
      );
      expect(onTarget.pulledCandidate, Offset.zero);
    });

    test('non-finite candidate never accepts', () {
      final result = evaluateSnap(
        candidate: const Offset(double.nan, 0),
        expected: Offset.zero,
        threshold: 35,
        cellSize: 160,
      );
      expect(result.accepted, isFalse);
      expect(result.strength, 0);
    });

    test('settle duration honours reduced motion', () {
      expect(snapSettleDuration(1, reduceMotion: true), Duration.zero);
      expect(snapSettleDuration(1).inMilliseconds,
          lessThan(snapSettleDuration(0).inMilliseconds));
    });
  });

  group('alpha hit zones', () {
    // 10x10 RGBA: opaque centre block, transparent padded corners.
    List<int> rgba() {
      final bytes = List<int>.filled(10 * 10 * 4, 0);
      for (var y = 3; y < 7; y++) {
        for (var x = 3; x < 7; x++) {
          bytes[(y * 10 + x) * 4 + 3] = 255;
        }
      }
      return bytes;
    }

    test('transparent corner misses, opaque body and centre fallback hit',
        () {
      final bytes = rgba();
      bool hit(Offset point) => alphaHitZone(
            point: point,
            size: const Size(100, 100),
            alphaAt: (u, v) => alphaAtRgba(bytes, 10, 10, u, v),
          );
      expect(hit(const Offset(5, 5)), isFalse); // invisible padding corner
      expect(hit(const Offset(50, 50)), isTrue); // opaque centre
      expect(hit(const Offset(35, 50)), isTrue); // opaque edge of body
      expect(hit(const Offset(150, 50)), isFalse); // outside piece
      // Fully transparent piece still grabbable by its centre only.
      bool ghost(Offset point) => alphaHitZone(
            point: point,
            size: const Size(100, 100),
            alphaAt: (u, v) => 0,
          );
      expect(ghost(const Offset(50, 50)), isTrue);
      expect(ghost(const Offset(5, 5)), isFalse);
    });

    test('malformed RGBA buffer reads as transparent', () {
      expect(alphaAtRgba([1, 2, 3], 10, 10, 0.5, 0.5), 0);
    });
  });
}
