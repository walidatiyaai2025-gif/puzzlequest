import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/events/rush_policy.dart';

// Written but NOT run in the worker environment (no Flutter/Dart); CI must
// run it. Pure scoring/timer policy — rewards stay server-side.
void main() {
  group('RushEngine combo scoring', () {
    test('chained placements grow multiplier, capped at config max', () {
      final e = RushEngine();
      expect(e.placePiece(atMs: 0), 100); // combo 1 x1
      expect(e.placePiece(atMs: 1000), 200); // combo 2 x2
      expect(e.placePiece(atMs: 2000), 300);
      expect(e.placePiece(atMs: 3000), 400);
      expect(e.placePiece(atMs: 4000), 500);
      expect(e.placePiece(atMs: 5000), 500); // capped x5
      expect(e.combo, 6);
      expect(e.bestCombo, 6);
      expect(e.score, 2000);
    });

    test('late placement restarts combo at 1', () {
      final e = RushEngine();
      e.placePiece(atMs: 0);
      e.placePiece(atMs: 1000);
      expect(e.placePiece(atMs: 1000 + 4001), 100);
      expect(e.combo, 1);
      expect(e.bestCombo, 2);
    });

    test('placement exactly at window edge still chains', () {
      final e = RushEngine();
      e.placePiece(atMs: 0);
      expect(e.placePiece(atMs: 4000), 200);
    });

    test('mistake breaks combo and burns clock', () {
      final e = RushEngine();
      e.placePiece(atMs: 0);
      e.placePiece(atMs: 500);
      e.registerMistake();
      expect(e.combo, 0);
      expect(e.comboMultiplier, 1);
      expect(e.mistakes, 1);
      expect(e.remainingAt(Duration.zero), const Duration(seconds: 87));
      expect(e.placePiece(atMs: 1000), 100);
    });
  });

  group('RushEngine timer', () {
    test('remaining / expiry / fraction / danger', () {
      final e = RushEngine();
      expect(e.remainingAt(const Duration(seconds: 30)),
          const Duration(seconds: 60));
      expect(e.remainingFractionAt(const Duration(seconds: 45)), 0.5);
      expect(e.isExpiredAt(const Duration(seconds: 90)), isTrue);
      expect(e.isExpiredAt(const Duration(seconds: 89)), isFalse);
      expect(e.remainingAt(const Duration(seconds: 200)), Duration.zero);
      expect(e.isInDangerAt(const Duration(seconds: 85)), isTrue);
      expect(e.isInDangerAt(const Duration(seconds: 10)), isFalse);
      expect(e.isInDangerAt(const Duration(seconds: 95)), isFalse);
    });

    test('completing a puzzle adds points and bonus time', () {
      final e = RushEngine();
      expect(e.completePuzzle(), 500);
      expect(e.puzzlesCompleted, 1);
      expect(e.remainingAt(const Duration(seconds: 90)),
          const Duration(seconds: 10));
      // Bar fraction never exceeds full despite bonus time.
      expect(e.remainingFractionAt(Duration.zero), 1);
    });

    test('custom config is honoured', () {
      final e = RushEngine(
          config: const RushConfig(
              durationSeconds: 60, basePiecePoints: 10, maxComboMultiplier: 2));
      e.placePiece(atMs: 0);
      expect(e.placePiece(atMs: 100), 20);
      expect(e.placePiece(atMs: 200), 20);
      expect(e.remainingAt(Duration.zero), const Duration(seconds: 60));
    });
  });

  group('summary', () {
    test('accuracy, grade and reset', () {
      final e = RushEngine();
      e.placePiece(atMs: 0);
      e.placePiece(atMs: 100);
      e.placePiece(atMs: 200);
      e.registerMistake();
      final s = e.summary();
      expect(s.piecesPlaced, 3);
      expect(s.accuracy, 0.75);
      expect(s.bestCombo, 3);
      e.reset();
      expect(e.score, 0);
      expect(e.summary().accuracy, 1);
      expect(e.remainingAt(Duration.zero), const Duration(seconds: 90));
    });

    test('grade bands', () {
      expect(rushGradeAr(25000), 'أسطوري');
      expect(rushGradeAr(12000), 'رائع');
      expect(rushGradeAr(6000), 'جيد جداً');
      expect(rushGradeAr(2500), 'جيد');
      expect(rushGradeAr(0), 'محاولة طيبة');
    });
  });
}
