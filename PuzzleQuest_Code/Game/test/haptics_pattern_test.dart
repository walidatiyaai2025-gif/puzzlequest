import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/haptics/haptic_pattern.dart';

void main() {
  group('pattern catalog', () {
    test('every event resolves to a non-empty pattern when enabled', () {
      for (final event in HapticEvent.values) {
        final pattern = HapticsPolicy.resolve(event, comboLevel: 3, stars: 3);
        expect(pattern, isNotNull, reason: event.name);
        expect(pattern!.pulses, isNotEmpty, reason: event.name);
        for (final pulse in pattern.pulses) {
          expect(pulse.durationMs, greaterThan(0), reason: event.name);
          expect(pulse.intensity, inInclusiveRange(0.0, 1.0),
              reason: event.name);
          expect(pulse.delayBeforeMs, greaterThanOrEqualTo(0),
              reason: event.name);
        }
      }
    });

    test('disabled haptics silence every event', () {
      for (final event in HapticEvent.values) {
        expect(HapticsPolicy.resolve(event, enabled: false), isNull,
            reason: event.name);
      }
    });

    test('wrong placement is a heavy double-thump, unlike the snap tick',
        () {
      final wrong = HapticsPolicy.resolve(HapticEvent.wrongPlacement)!;
      final snap = HapticsPolicy.resolve(HapticEvent.correctSnap)!;
      expect(wrong.pulses.length, 2);
      expect(wrong.pulses[1].intensity,
          greaterThan(wrong.pulses[0].intensity));
      expect(wrong.pulses[1].durationMs,
          greaterThan(wrong.pulses[0].durationMs));
      expect(wrong.peakIntensity, greaterThan(0.9));
      expect(wrong.priority, HapticPriority.critical);
      expect(snap.pulses.length, 1);
      expect(snap.peakIntensity, lessThan(wrong.peakIntensity));
      expect(wrong.pulses, isNot(equals(snap.pulses)));
    });

    test('error shake stutters (3 equal knocks), distinct from failure', () {
      final error = HapticsPolicy.resolve(HapticEvent.errorShake)!;
      final wrong = HapticsPolicy.resolve(HapticEvent.wrongPlacement)!;
      expect(error.pulses.length, 3);
      expect(error.pulses.map((p) => p.intensity).toSet().length, 1);
      expect(error.pulses, isNot(equals(wrong.pulses)));
    });

    test('purchase failure descends, purchase success rises', () {
      final fail = HapticsPolicy.resolve(HapticEvent.purchaseFailure)!;
      final ok = HapticsPolicy.resolve(HapticEvent.purchaseSuccess)!;
      expect(fail.pulses.first.intensity,
          greaterThan(fail.pulses.last.intensity));
      expect(ok.pulses.last.intensity, greaterThan(ok.pulses.first.intensity));
    });

    test('win stars: one rising pulse per star, finale only at 3', () {
      final one = HapticsPolicy.resolve(HapticEvent.winStars, stars: 1)!;
      final two = HapticsPolicy.resolve(HapticEvent.winStars, stars: 2)!;
      final three = HapticsPolicy.resolve(HapticEvent.winStars, stars: 3)!;
      expect(one.pulses.length, 1);
      expect(two.pulses.length, 2);
      expect(three.pulses.length, 4); // 3 stars + finale thump
      expect(two.pulses[1].intensity, greaterThan(two.pulses[0].intensity));
      expect(three.priority, HapticPriority.critical);
      // Out-of-range star counts clamp instead of crashing.
      expect(HapticsPolicy.resolve(HapticEvent.winStars, stars: 9)!.pulses,
          three.pulses);
      expect(
          HapticsPolicy.resolve(HapticEvent.winStars, stars: 0)!.pulses,
          isNotEmpty);
    });

    test('combo escalates: more and stronger pulses with level', () {
      final low = HapticsPolicy.resolve(HapticEvent.combo, comboLevel: 2)!;
      final mid = HapticsPolicy.resolve(HapticEvent.combo, comboLevel: 4)!;
      final high = HapticsPolicy.resolve(HapticEvent.combo, comboLevel: 8)!;
      expect(mid.pulses.length, greaterThanOrEqualTo(low.pulses.length));
      expect(high.pulses.length, greaterThan(low.pulses.length));
      expect(mid.peakIntensity, greaterThan(low.peakIntensity));
      expect(high.peakIntensity, greaterThanOrEqualTo(mid.peakIntensity));
      expect(high.peakIntensity, lessThanOrEqualTo(1.0));
    });

    test('user intensity scales strength monotonically', () {
      double peak(double user) => HapticsPolicy.resolve(
              HapticEvent.correctSnap, userIntensity: user)!
          .peakIntensity;
      expect(peak(0), lessThan(peak(0.5)));
      expect(peak(0.5), lessThan(peak(1)));
      expect(peak(0), greaterThan(0)); // lowest setting still perceptible
      expect(peak(double.nan), peak(0.6)); // non-finite -> canonical 0.6
    });

    test('reduced motion silences decorative, softens the rest', () {
      for (final event in [
        HapticEvent.buttonTap,
        HapticEvent.wheelTick,
        HapticEvent.nearSnapMagnet,
        HapticEvent.dragPickup,
      ]) {
        expect(HapticsPolicy.resolve(event, reducedMotion: true), isNull,
            reason: event.name);
      }
      final wrongSoft =
          HapticsPolicy.resolve(HapticEvent.wrongPlacement,
              reducedMotion: true)!;
      final wrongFull = HapticsPolicy.resolve(HapticEvent.wrongPlacement)!;
      // Failure keeps its double-thump shape, only gentler — never removed.
      expect(wrongSoft.pulses.length, wrongFull.pulses.length);
      expect(wrongSoft.peakIntensity, lessThan(wrongFull.peakIntensity));
      final winSoft = HapticsPolicy.resolve(HapticEvent.winStars,
          stars: 3, reducedMotion: true)!;
      expect(winSoft.pulses.length, 4);
      final snapSoft = HapticsPolicy.resolve(HapticEvent.correctSnap,
          reducedMotion: true)!;
      expect(snapSoft.peakIntensity,
          lessThan(HapticsPolicy.resolve(HapticEvent.correctSnap)!
              .peakIntensity));
    });
  });

  group('HapticsGate throttling / preemption', () {
    HapticPattern pattern(HapticEvent e) => HapticsPolicy.resolve(e)!;

    test('same event inside cooldown is coalesced', () {
      final gate = HapticsGate();
      final tick = pattern(HapticEvent.wheelTick);
      expect(gate.decide(tick, 1000), GateDecision.play);
      expect(gate.decide(tick, 1010), GateDecision.droppedCooldown);
      expect(gate.decide(tick, 1000 + tick.cooldownMs + 1),
          GateDecision.play);
      expect(gate.droppedCount, 1);
    });

    test('busy motor blocks equal/lower priority, higher preempts', () {
      final gate = HapticsGate();
      expect(gate.decide(pattern(HapticEvent.sectionComplete), 0),
          GateDecision.play);
      // Correct snap (normal) while section-complete (high) is playing.
      expect(gate.decide(pattern(HapticEvent.correctSnap), 10),
          GateDecision.droppedBusy);
      // Equal priority does not preempt either.
      expect(gate.decide(pattern(HapticEvent.goldenPiece), 10),
          GateDecision.droppedBusy);
      // Critical preempts anything.
      expect(gate.decide(pattern(HapticEvent.wrongPlacement), 10),
          GateDecision.play);
    });

    test('lower priority dropped while higher is playing', () {
      final gate = HapticsGate();
      expect(gate.decide(pattern(HapticEvent.goldenPiece), 0),
          GateDecision.play);
      expect(gate.decide(pattern(HapticEvent.buttonTap), 20),
          GateDecision.droppedBusy);
      // After the golden pattern finishes, taps work again.
      final golden = pattern(HapticEvent.goldenPiece);
      expect(
          gate.decide(
              pattern(HapticEvent.buttonTap), golden.totalDurationMs + 1),
          GateDecision.play);
    });

    test('critical failure/win are never swallowed', () {
      final gate = HapticsGate();
      expect(gate.decide(pattern(HapticEvent.goldenPiece), 0),
          GateDecision.play);
      // Immediately, mid-pattern, and repeatedly: always plays.
      expect(gate.decide(pattern(HapticEvent.wrongPlacement), 5),
          GateDecision.play);
      expect(gate.decide(pattern(HapticEvent.wrongPlacement), 6),
          GateDecision.play);
      expect(
          gate.decide(
              HapticsPolicy.resolve(HapticEvent.winStars, stars: 3)!, 7),
          GateDecision.play);
    });
  });

  group('trackers', () {
    test('near-snap fires once on entering the magnet band', () {
      final tracker = NearSnapTracker();
      expect(tracker.update(distance: 300, threshold: 100), isFalse);
      expect(tracker.update(distance: 150, threshold: 100), isTrue);
      expect(tracker.update(distance: 140, threshold: 100), isFalse);
      expect(tracker.update(distance: 90, threshold: 100), isFalse);
      expect(tracker.update(distance: 160, threshold: 100), isTrue);
      expect(tracker.update(distance: double.nan, threshold: 100), isFalse);
    });

    test('combo chain builds inside window, wrong placement breaks it', () {
      final combo = ComboTracker(windowMs: 4000);
      expect(combo.registerCorrect(0), 1);
      expect(combo.registerCorrect(1000), 2);
      expect(combo.registerCorrect(2000), 3);
      expect(combo.registerCorrect(9000), 1); // window expired
      combo.registerWrong();
      expect(combo.level, 0);
      expect(combo.registerCorrect(9500), 1);
    });

    test('wheel tick fires on segment crossings only', () {
      final tracker = WheelTickTracker();
      const sweep = 6.283185307179586 / 8;
      expect(tracker.update(angleRadians: 0, segmentCount: 8), isFalse);
      expect(tracker.update(angleRadians: sweep * 0.5, segmentCount: 8),
          isFalse);
      expect(tracker.update(angleRadians: sweep * 1.1, segmentCount: 8),
          isTrue);
      expect(tracker.update(angleRadians: sweep * 1.2, segmentCount: 8),
          isFalse);
      expect(tracker.update(angleRadians: sweep * 3.0, segmentCount: 8),
          isTrue);
      expect(tracker.update(angleRadians: 0, segmentCount: 0), isFalse);
    });
  });
}
