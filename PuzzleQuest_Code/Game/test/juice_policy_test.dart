import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/juice/juice_events.dart';
import 'package:puzzlequest_game/features/juice/juice_policy.dart';

void main() {
  group('combo chain', () {
    test('first piece is x1, then x2..x10 capped', () {
      var state = ComboState.idle;
      final multipliers = <int>[];
      for (var i = 0; i < 12; i++) {
        final result = comboOnSnap(state, nowMs: i * 1000);
        state = result.state;
        multipliers.add(result.multiplierApplied);
      }
      expect(multipliers, <int>[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 10, 10]);
      expect(state.chain, 12);
    });

    test('chain continues inside window, restarts after decay', () {
      final first = comboOnSnap(ComboState.idle, nowMs: 0).state;
      // Window at x1 is 6000ms.
      final inside = comboOnSnap(first, nowMs: 6000);
      expect(inside.state.chain, 2);
      expect(inside.chainContinued, isTrue);

      final late = comboOnSnap(first, nowMs: 6001);
      expect(late.state.chain, 1);
      expect(late.chainContinued, isFalse);
      expect(late.multiplierApplied, 1);
    });

    test('window shrinks as multiplier grows, with a floor', () {
      expect(const ComboState(chain: 1).windowMs, 6000);
      expect(const ComboState(chain: 2).windowMs, 5650);
      expect(const ComboState(chain: 10).windowMs, 2850);
      expect(const ComboState(chain: 99).windowMs, 2850);
    });

    test('remaining fraction drains and expiry resets via tick', () {
      const state = ComboState(chain: 3, lastSnapMs: 1000);
      // Window at x3 is 5300ms.
      expect(state.remainingMs(1000), 5300);
      expect(state.remainingFraction(1000), 1);
      expect(state.remainingFraction(3650), closeTo(0.5, 0.01));
      expect(state.isExpired(6301), isTrue);
      expect(comboTick(state, nowMs: 2000), state);
      expect(comboTick(state, nowMs: 99999), ComboState.idle);
    });

    test('wrong placement halves the chain instead of wiping it', () {
      const state = ComboState(chain: 9, lastSnapMs: 0);
      final after = comboOnWrong(state, nowMs: 500);
      expect(after.chain, 4);
      expect(after.multiplier, 4);
      expect(after.lastSnapMs, 500);
      expect(comboOnWrong(const ComboState(chain: 1), nowMs: 0),
          ComboState.idle);
      expect(comboOnWrong(ComboState.idle, nowMs: 0), ComboState.idle);
    });

    test('reachedCap fires exactly on the 10th consecutive piece', () {
      var state = ComboState.idle;
      final caps = <bool>[];
      for (var i = 0; i < 11; i++) {
        final result = comboOnSnap(state, nowMs: i * 500);
        state = result.state;
        caps.add(result.reachedCap);
      }
      expect(caps.where((c) => c).length, 1);
      expect(caps[9], isTrue);
    });

    test('display points scale with multiplier and golden bonus', () {
      expect(juiceSnapPoints(multiplier: 1), 100);
      expect(juiceSnapPoints(multiplier: 5), 500);
      expect(juiceSnapPoints(multiplier: 10), 1000);
      expect(juiceSnapPoints(multiplier: 3, golden: true), 500);
      // Inputs are clamped, never absurd.
      expect(juiceSnapPoints(multiplier: 99), 1000);
      expect(juiceSnapPoints(basePoints: -50, multiplier: 5), 0);
    });

    test('tiers escalate with Arabic labels', () {
      expect(comboTierForMultiplier(1).labelAr, '');
      expect(comboTierForMultiplier(2).labelAr, 'كومبو!');
      expect(comboTierForMultiplier(4).labelAr, 'مذهل!');
      expect(comboTierForMultiplier(6).labelAr, 'رائع!');
      expect(comboTierForMultiplier(8).labelAr, 'ناري!');
      expect(comboTierForMultiplier(10).labelAr, 'أسطوري!');
      final argbs = <int>{
        for (final m in <int>[2, 4, 6, 8, 10])
          comboTierForMultiplier(m).argb,
      };
      expect(argbs.length, 5);
    });
  });

  group('particle budgets', () {
    test('full > lite > still == off == 0 for every effect', () {
      for (final effect in JuiceEffect.values) {
        final full = juiceParticleBudget(effect, LifeQuality.full);
        final lite = juiceParticleBudget(effect, LifeQuality.lite);
        expect(full, greaterThan(0), reason: '$effect');
        expect(lite, lessThan(full), reason: '$effect');
        expect(lite, greaterThan(0), reason: '$effect');
        expect(juiceParticleBudget(effect, LifeQuality.still), 0);
        expect(juiceParticleBudget(effect, LifeQuality.off), 0);
      }
    });

    test('concurrency cap shrinks on low-end and closes when off', () {
      expect(juiceMaxConcurrentEffects(LifeQuality.full), 6);
      expect(juiceMaxConcurrentEffects(LifeQuality.lite), 3);
      expect(juiceMaxConcurrentEffects(LifeQuality.off), 0);
    });

    test('deterministic particle fields: same seed, same burst', () {
      final a = juiceParticles(seed: 42, count: 20);
      final b = juiceParticles(seed: 42, count: 20);
      final c = juiceParticles(seed: 43, count: 20);
      expect(a.length, 20);
      for (var i = 0; i < 20; i++) {
        expect(a[i].angle, b[i].angle);
        expect(a[i].speed, inInclusiveRange(0.35, 1.0));
        expect(a[i].colorIndex, inInclusiveRange(0, 4));
        expect(a[i].shape, inInclusiveRange(0, 2));
        expect(a[i].delay, inInclusiveRange(0, 0.25));
      }
      expect(a.first.angle, isNot(c.first.angle));
      expect(juiceParticles(seed: 1, count: -5), isEmpty);
      expect(juiceParticles(seed: 1, count: 9999).length, 300);
    });
  });

  group('wrong / sweep / golden motion', () {
    test('shake is damped, settles at 0, and never moves in still/off', () {
      expect(juiceShakeOffset(0, LifeQuality.full), 0);
      expect(juiceShakeOffset(1, LifeQuality.full), 0);
      final early = juiceShakeOffset(0.08, LifeQuality.full).abs();
      final late = juiceShakeOffset(0.85, LifeQuality.full).abs();
      expect(early, greaterThan(late));
      expect(early, lessThanOrEqualTo(9));
      expect(juiceShakeOffset(0.1, LifeQuality.lite).abs(),
          lessThanOrEqualTo(5));
      expect(juiceShakeOffset(0.1, LifeQuality.still), 0);
      expect(juiceShakeOffset(0.1, LifeQuality.off), 0);
    });

    test('wrong flash peaks early, fades out, gentler in still', () {
      final peak = juiceWrongFlashAlpha(0.18, LifeQuality.full);
      expect(peak, closeTo(0.32, 0.001));
      expect(juiceWrongFlashAlpha(1, LifeQuality.full), 0);
      expect(juiceWrongFlashAlpha(0.18, LifeQuality.still),
          lessThan(peak));
      expect(juiceWrongFlashAlpha(0.18, LifeQuality.off), 0);
    });

    test('sweep eases out; golden pulse is steady in still, 0 in off', () {
      expect(juiceSweepPosition(0), 0);
      expect(juiceSweepPosition(1), 1);
      expect(juiceSweepPosition(0.5), greaterThan(0.5));
      expect(juiceGoldenPulse(0, LifeQuality.still), 0.55);
      expect(juiceGoldenPulse(12345, LifeQuality.still), 0.55);
      expect(juiceGoldenPulse(0, LifeQuality.off), 0);
      final values = <double>{
        for (var ms = 0; ms < 1400; ms += 175)
          juiceGoldenPulse(ms, LifeQuality.full),
      };
      expect(values.length, greaterThan(3));
      for (final v in values) {
        expect(v, inInclusiveRange(0, 1));
      }
    });

    test('sparkle trail fades toward the tail', () {
      final head = juiceTrailPoint(0, 10);
      final tail = juiceTrailPoint(9, 10);
      expect(head.factor, 0);
      expect(tail.factor, 1);
      expect(head.alpha, greaterThan(tail.alpha));
      expect(juiceTrailPoint(0, 0).alpha, 0);
    });
  });

  group('timer tension', () {
    test('warn at 30s, critical at 15s, none when untimed/plenty', () {
      expect(juiceTensionLevel(remainingMs: 31000, limitMs: 120000),
          TensionLevel.none);
      expect(juiceTensionLevel(remainingMs: 30000, limitMs: 120000),
          TensionLevel.warn);
      expect(juiceTensionLevel(remainingMs: 15000, limitMs: 120000),
          TensionLevel.critical);
      expect(juiceTensionLevel(remainingMs: 0, limitMs: 120000),
          TensionLevel.expired);
      expect(juiceTensionLevel(remainingMs: 5000, limitMs: 0),
          TensionLevel.none);
    });

    test('heartbeat is lub-dub, faster and stronger when critical', () {
      expect(juiceHeartbeatPeriodMs(TensionLevel.critical),
          lessThan(juiceHeartbeatPeriodMs(TensionLevel.warn)));
      final crit = juiceHeartbeatScale(0.12, TensionLevel.critical,
          LifeQuality.full);
      final warn =
          juiceHeartbeatScale(0.12, TensionLevel.warn, LifeQuality.full);
      expect(crit, greaterThan(warn));
      expect(warn, greaterThan(1));
      // Rest phase and reduced motion: exactly 1.
      expect(juiceHeartbeatScale(0.8, TensionLevel.critical,
          LifeQuality.full), 1);
      expect(juiceHeartbeatScale(0.12, TensionLevel.critical,
          LifeQuality.still), 1);
      expect(juiceHeartbeatScale(0.12, TensionLevel.none,
          LifeQuality.full), 1);
    });

    test('vignette alpha capped, steady in still, zero in off/none', () {
      for (var i = 0; i <= 20; i++) {
        final a = juiceTensionVignetteAlpha(
            i / 20, TensionLevel.critical, LifeQuality.full);
        expect(a, inInclusiveRange(0, 0.22));
      }
      expect(
        juiceTensionVignetteAlpha(0.1, TensionLevel.warn, LifeQuality.still),
        closeTo(0.13 * 0.6, 0.001),
      );
      expect(
        juiceTensionVignetteAlpha(0.1, TensionLevel.critical,
            LifeQuality.off),
        0,
      );
      expect(
        juiceTensionVignetteAlpha(0.1, TensionLevel.none, LifeQuality.full),
        0,
      );
    });
  });

  group('near-complete + streak', () {
    test('anticipation ramps from 80%, full at <=3 left, 0 when done', () {
      expect(juiceNearCompleteIntensity(placed: 10, total: 16), 0);
      expect(juiceNearCompleteIntensity(placed: 13, total: 16),
          greaterThan(0));
      expect(juiceNearCompleteIntensity(placed: 13, total: 16), 1);
      expect(juiceNearCompleteIntensity(placed: 90, total: 100),
          inInclusiveRange(0.5, 0.65));
      expect(juiceNearCompleteIntensity(placed: 97, total: 100), 1);
      expect(juiceNearCompleteIntensity(placed: 16, total: 16), 0);
      expect(juiceNearCompleteIntensity(placed: 0, total: 0), 0);
    });

    test('streak flame tiers and scale', () {
      expect(juiceStreakFlameTier(0), 0);
      expect(juiceStreakFlameTier(2), 0);
      expect(juiceStreakFlameTier(3), 1);
      expect(juiceStreakFlameTier(5), 2);
      expect(juiceStreakFlameTier(8), 3);
      expect(juiceStreakFlameTier(12), 4);
      expect(juiceStreakFlameTier(-4), 0);
      expect(juiceStreakFlameScale(0), 0);
      expect(juiceStreakFlameScale(4),
          greaterThan(juiceStreakFlameScale(1)));
    });
  });

  group('win celebration policy', () {
    test('stars reveal sequentially, all at once in still', () {
      final starts = <double>[
        for (var i = 0; i < 3; i++)
          juiceStarRevealStart(i, quality: LifeQuality.full),
      ];
      expect(starts, <double>[0.08, 0.30, 0.52]);
      expect(juiceStarRevealStart(2, quality: LifeQuality.still), 0);
      expect(juiceStarScale(0, 0, quality: LifeQuality.full), 0);
      expect(juiceStarScale(1, 2, quality: LifeQuality.full),
          closeTo(1, 0.001));
      // Overshoot during the pop.
      expect(juiceStarScale(0.20, 0, quality: LifeQuality.full),
          greaterThan(1));
      expect(juiceStarScale(0, 2, quality: LifeQuality.still), 1);
    });

    test('coin count-up is exact at the end and immediate in still', () {
      expect(juiceCoinCountUp(0, totalCoins: 250, quality: LifeQuality.full),
          0);
      expect(
          juiceCoinCountUp(0.25, totalCoins: 250, quality: LifeQuality.full),
          0);
      final mid =
          juiceCoinCountUp(0.6, totalCoins: 250, quality: LifeQuality.full);
      expect(mid, inInclusiveRange(1, 249));
      expect(juiceCoinCountUp(1, totalCoins: 250, quality: LifeQuality.full),
          250);
      expect(juiceCoinCountUp(0, totalCoins: 250, quality: LifeQuality.still),
          250);
      expect(juiceCoinCountUp(1, totalCoins: -10, quality: LifeQuality.full),
          0);
    });

    test('durations: still/off are zero, lite is shorter than full', () {
      expect(juiceWinDuration(LifeQuality.still), Duration.zero);
      expect(juiceWinDuration(LifeQuality.off), Duration.zero);
      expect(juiceWinDuration(LifeQuality.lite),
          lessThan(juiceWinDuration(LifeQuality.full)));
      for (final effect in JuiceEffect.values) {
        expect(juiceEffectDuration(effect, LifeQuality.still), Duration.zero);
        expect(juiceEffectDuration(effect, LifeQuality.full),
            greaterThan(Duration.zero));
      }
    });
  });

  group('events sanitize input', () {
    test('alignment/points/multiplier are clamped', () {
      final snap = JuiceSnapEvent(
        alignmentX: 99,
        alignmentY: double.nan,
        comboMultiplier: 99,
        points: -5,
      );
      expect(snap.alignmentX, 1);
      expect(snap.alignmentY, 0);
      expect(snap.comboMultiplier, 10);
      expect(snap.points, 0);
    });

    test('section line only kept when valid', () {
      final ok = JuiceSectionEvent(
        alignmentX: 0,
        alignmentY: 0,
        lineIndex: 2,
        gridSize: 4,
      );
      expect(ok.hasLine, isTrue);
      final bad = JuiceSectionEvent(
        alignmentX: 0,
        alignmentY: 0,
        lineIndex: 9,
        gridSize: 4,
      );
      expect(bad.hasLine, isFalse);
    });

    test('win stars/coins clamped; alignment axis conversion', () {
      final win = JuiceWinEvent(stars: 9, coins: -1);
      expect(win.stars, 3);
      expect(win.coins, 0);
      expect(win.isWin, isTrue);
      expect(juiceAlignmentAxis(0, 960), -1);
      expect(juiceAlignmentAxis(480, 960), 0);
      expect(juiceAlignmentAxis(960, 960), 1);
      expect(juiceAlignmentAxis(10, 0), 0);
    });
  });
}
