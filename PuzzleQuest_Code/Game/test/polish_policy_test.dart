import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/haptics_defaults.dart';
import 'package:puzzlequest_game/features/haptics/haptic_pattern.dart';
import 'package:puzzlequest_game/features/polish/polish_policy.dart';
import 'package:puzzlequest_game/features/settings/performance_policy.dart';
import 'package:puzzlequest_game/features/settings/settings_keys.dart';
import 'package:puzzlequest_game/features/settings/settings_state.dart';

void main() {
  group('haptics single source of truth', () {
    test('canonical default is 0.6 everywhere', () {
      expect(PqHapticsDefaults.intensity, 0.6);
      expect(const PqSettingsState().hapticsIntensity, 0.6);
      expect(PqSettingsKeys.hapticsIntensity,
          PqHapticsDefaults.intensityKey);
      expect(PqSettingsKeys.hapticsEnabled, PqHapticsDefaults.enabledKey);
    });

    test('normalizeIntensity: corrupt falls back, finite clamps', () {
      expect(PqHapticsDefaults.normalizeIntensity(null), 0.6);
      expect(PqHapticsDefaults.normalizeIntensity(double.nan), 0.6);
      expect(PqHapticsDefaults.normalizeIntensity(double.infinity), 0.6);
      expect(PqHapticsDefaults.normalizeIntensity(-1), 0);
      expect(PqHapticsDefaults.normalizeIntensity(2), 1);
      expect(PqHapticsDefaults.normalizeIntensity(0.4), 0.4);
    });

    test('settings fromValues: missing/corrupt intensity is canonical', () {
      PqSettingsState read(double? v) => PqSettingsState.fromValues(
            readBool: (_) => null,
            readDouble: (k) =>
                k == PqSettingsKeys.hapticsIntensity ? v : null,
            readString: (_) => null,
          );
      expect(read(null).hapticsIntensity, 0.6);
      expect(read(double.nan).hapticsIntensity, 0.6);
      expect(read(0.9).hapticsIntensity, 0.9);
    });

    test('default intensity keeps failure buzz heavy but unclamped', () {
      final pattern =
          HapticsPolicy.resolve(HapticEvent.wrongPlacement)!;
      // multiplier(0.6)=0.92 -> pulses 0.95*0.92, 1.0*0.92
      expect(pattern.peakIntensity, closeTo(0.92, 0.001));
      expect(pattern.peakIntensity, greaterThan(0.8));
    });
  });

  group('screen-state catalog', () {
    test('every main screen has Arabic copy for every placeholder state',
        () {
      for (final screen in PqMainScreen.values) {
        for (final state in [
          PqScreenState.loading,
          PqScreenState.empty,
          PqScreenState.error,
          PqScreenState.offline,
        ]) {
          final copy = PqStateCatalog.copyFor(screen, state);
          expect(copy.titleAr, isNotEmpty, reason: '$screen/$state');
          expect(copy.bodyAr, isNotEmpty, reason: '$screen/$state');
          expect(copy.titleEn, isNotEmpty, reason: '$screen/$state');
        }
      }
    });

    test('offline copy reassures progress is saved; error offers retry',
        () {
      final offline =
          PqStateCatalog.copyFor(PqMainScreen.shop, PqScreenState.offline);
      expect(offline.bodyAr, contains('محفوظ'));
      expect(offline.actionAr, 'إعادة المحاولة');
      final error =
          PqStateCatalog.copyFor(PqMainScreen.home, PqScreenState.error);
      expect(error.actionAr, 'إعادة المحاولة');
    });

    test('content has no placeholder copy', () {
      expect(
        () => PqStateCatalog.copyFor(
            PqMainScreen.home, PqScreenState.content),
        throwsArgumentError,
      );
    });

    test('resolve priority: content > offline > error > loading > empty',
        () {
      PqScreenState r(
              {bool loading = false,
              bool content = false,
              bool error = false,
              bool offline = false}) =>
          PqStateCatalog.resolve(
              loading: loading,
              hasContent: content,
              hasError: error,
              offline: offline);
      // Refresh over existing content never blanks the screen.
      expect(r(loading: true, content: true, offline: true),
          PqScreenState.content);
      expect(r(error: true, offline: true), PqScreenState.offline);
      expect(r(loading: true, error: true), PqScreenState.error);
      expect(r(loading: true), PqScreenState.loading);
      expect(r(), PqScreenState.empty);
    });

    test('skeleton count scales with tier', () {
      expect(PqStateCatalog.skeletonCount(PqGraphicsQuality.low), 3);
      expect(
          PqStateCatalog.skeletonCount(PqGraphicsQuality.high),
          greaterThan(
              PqStateCatalog.skeletonCount(PqGraphicsQuality.low)));
    });

    test('retry backoff doubles, caps, then gives up', () {
      expect(PqRetryPolicy.delayForAttempt(0),
          const Duration(milliseconds: 800));
      expect(PqRetryPolicy.delayForAttempt(1),
          const Duration(milliseconds: 1600));
      expect(PqRetryPolicy.delayForAttempt(2),
          const Duration(milliseconds: 3200));
      expect(PqRetryPolicy.delayForAttempt(3), isNull);
      expect(PqRetryPolicy.delayForAttempt(-1), isNull);
    });
  });

  group('micro-motion', () {
    test('reduced motion collapses durations and press scale', () {
      expect(
          PqMicroMotion.resolve(PqMicroMotion.coinFly,
              reducedMotion: true),
          Duration.zero);
      expect(PqMicroMotion.pressScale(reducedMotion: true), 1.0);
      expect(PqMicroMotion.pressScale(), 0.96);
      expect(PqMicroMotion.staggerFor(5, reducedMotion: true),
          Duration.zero);
    });

    test('stagger is capped', () {
      expect(PqMicroMotion.staggerFor(100),
          PqMicroMotion.staggerFor(8));
      expect(PqMicroMotion.staggerFor(0), Duration.zero);
    });

    test('low tier shortens decorative motion', () {
      final low = PqMicroMotion.resolve(PqMicroMotion.cardEntry,
          quality: PqGraphicsQuality.low);
      expect(low, lessThan(PqMicroMotion.cardEntry));
    });
  });

  group('coin flight + star burst geometry', () {
    final medium = pqBudgetFor(PqGraphicsQuality.medium);

    test('coin count caps by reward, tier and reduced motion', () {
      expect(
          PqCoinFlight.coinCount(rewardCoins: 500, budget: medium), 14);
      expect(PqCoinFlight.coinCount(rewardCoins: 3, budget: medium), 3);
      expect(PqCoinFlight.coinCount(rewardCoins: 0, budget: medium), 0);
      expect(
          PqCoinFlight.coinCount(
              rewardCoins: 50, budget: medium, reducedMotion: true),
          0);
    });

    test('bezier endpoints exact, arc rises above both', () {
      const flight = PqCoinFlight(index: 0, total: 1);
      final start =
          flight.pointAt(0, x0: 10, y0: 200, x1: 300, y1: 40);
      expect(start.x, 10);
      expect(start.y, 200);
      final end = flight.pointAt(1, x0: 10, y0: 200, x1: 300, y1: 40);
      expect(end.x, 300);
      expect(end.y, 40);
      final mid =
          flight.pointAt(0.5, x0: 10, y0: 200, x1: 300, y1: 200);
      expect(mid.y, lessThan(200));
      expect(flight.scaleAt(0), 0.6);
      expect(flight.scaleAt(1), closeTo(0.45, 0.001));
    });

    test('star burst: deterministic, tier-capped, silent reduced', () {
      final a = PqStarParticle.burst(stars: 3, budget: medium);
      final b = PqStarParticle.burst(stars: 3, budget: medium);
      expect(a.length, 30);
      expect(a.first.angleRadians, b.first.angleRadians);
      expect(
          PqStarParticle.burst(
                  stars: 3, budget: pqBudgetFor(PqGraphicsQuality.low))
              .length,
          12);
      expect(
          PqStarParticle.burst(
              stars: 3, budget: medium, reducedMotion: true),
          isEmpty);
      expect(PqStarParticle.burst(stars: 0, budget: medium), isEmpty);
      expect(a.first.opacityAt(0), 1);
      expect(a.first.opacityAt(1), 0);
    });
  });

  group('performance policy', () {
    test('decode size: display x DPR x texture scale, rounded to 16', () {
      final medium = pqBudgetFor(PqGraphicsQuality.medium);
      // 100 logical x 3 DPR x 0.85 = 255 -> 256
      expect(
          PqDecodeSize.cacheDimension(
              displayLogical: 100, devicePixelRatio: 3, budget: medium),
          256);
      expect(
          PqDecodeSize.cacheDimension(
              displayLogical: null, devicePixelRatio: 3, budget: medium),
          isNull);
      expect(
          PqDecodeSize.cacheDimension(
              displayLogical: 0, devicePixelRatio: 3, budget: medium),
          isNull);
    });

    test('lazy list cache extent + load-more trigger', () {
      expect(PqLazyList.cacheExtent(PqGraphicsQuality.low),
          lessThan(PqLazyList.cacheExtent(PqGraphicsQuality.high)));
      expect(
          PqLazyList.shouldLoadMore(
              pixels: 900,
              maxScrollExtent: 1000,
              hasMore: true,
              loadingMore: false),
          isTrue);
      expect(
          PqLazyList.shouldLoadMore(
              pixels: 100,
              maxScrollExtent: 1000,
              hasMore: true,
              loadingMore: false),
          isFalse);
      expect(
          PqLazyList.shouldLoadMore(
              pixels: 900,
              maxScrollExtent: 1000,
              hasMore: true,
              loadingMore: true),
          isFalse);
      expect(
          PqLazyList.shouldLoadMore(
              pixels: 0,
              maxScrollExtent: 0,
              hasMore: true,
              loadingMore: false),
          isTrue);
    });

    test('frame guard: window, miss rate, downgrade suggestion', () {
      final guard = PqFrameGuard(window: 60);
      for (var i = 0; i < 100; i++) {
        guard.addFrame(const Duration(milliseconds: 33));
      }
      expect(guard.sampleCount, 60);
      expect(guard.worstFrame, const Duration(milliseconds: 33));
      expect(guard.missRate(pqBudgetFor(PqGraphicsQuality.medium)), 1);
      expect(guard.suggestedQuality(PqGraphicsQuality.medium),
          PqGraphicsQuality.low);
      guard.clear();
      expect(guard.sampleCount, 0);
      expect(guard.suggestedQuality(PqGraphicsQuality.high),
          PqGraphicsQuality.high);
    });
  });

  group('accessibility floors', () {
    test('touch target floor 48', () {
      expect(PqA11y.touchDimension(24), 48);
      expect(PqA11y.touchDimension(64), 64);
      expect(PqA11y.touchDimension(double.nan), 48);
    });

    test('text scale clamped to settings bounds', () {
      expect(PqA11y.clampTextScale(2.5), 1.6);
      expect(PqA11y.clampTextScale(0.5), 0.85);
      expect(PqA11y.clampTextScale(double.nan), 1.0);
    });

    test('Arabic semantics labels', () {
      expect(PqA11y.balanceLabel(coins: 120, gems: 5, arabic: true),
          contains('120'));
      expect(PqA11y.starsLabel(stars: 9, arabic: true), contains('3'));
      expect(PqA11y.starsLabel(stars: 2, arabic: false),
          'You earned 2 of 3 stars');
    });
  });
}
