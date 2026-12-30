import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/features/settings/accessibility.dart';
import 'package:puzzlequest_game/features/settings/performance_policy.dart';
import 'package:puzzlequest_game/features/settings/settings_state.dart';

void main() {
  group('performance budgets', () {
    test('tiers scale particles, animations and texture quality', () {
      final low = pqBudgetFor(PqGraphicsQuality.low);
      final medium = pqBudgetFor(PqGraphicsQuality.medium);
      final high = pqBudgetFor(PqGraphicsQuality.high);
      expect(low.targetFps, 30);
      expect(medium.targetFps, 60);
      expect(high.targetFps, 60);
      expect(low.maxParticlesPerBurst, lessThan(medium.maxParticlesPerBurst));
      expect(medium.maxParticlesPerBurst, lessThan(high.maxParticlesPerBurst));
      expect(low.maxConcurrentParticles, lessThan(high.maxConcurrentParticles));
      expect(low.blurEnabled, isFalse);
      expect(high.blurEnabled, isTrue);
      expect(low.textureScale, lessThan(high.textureScale));
      expect(high.textureScale, 1.0);
      expect(low.frameBudget, greaterThan(medium.frameBudget));
    });

    test('low memory thins one notch without touching the saved choice', () {
      expect(pqBudgetFor(PqGraphicsQuality.high, lowMemory: true).quality,
          PqGraphicsQuality.medium);
      expect(pqBudgetFor(PqGraphicsQuality.medium, lowMemory: true).quality,
          PqGraphicsQuality.low);
      expect(pqBudgetFor(PqGraphicsQuality.low, lowMemory: true).quality,
          PqGraphicsQuality.low);
    });

    test('particle clamp honours cap and reduced motion always wins', () {
      final medium = pqBudgetFor(PqGraphicsQuality.medium);
      expect(medium.clampParticles(10), 10);
      expect(medium.clampParticles(10000), medium.maxParticlesPerBurst);
      expect(medium.clampParticles(0), 0);
      expect(medium.clampParticles(-5), 0);
      expect(medium.clampParticles(10, reducedMotion: true), 0);
      expect(medium.particleHeadroom(0), medium.maxConcurrentParticles);
      expect(medium.particleHeadroom(100000), 0);
      expect(medium.animationAllowed(0), isTrue);
      expect(medium.animationAllowed(medium.maxConcurrentAnimations), isFalse);
      expect(medium.animationAllowed(0, reducedMotion: true), isFalse);
    });
  });

  group('frame budget', () {
    final medium = pqBudgetFor(PqGraphicsQuality.medium); // 16.7ms

    test('classifies smooth/tight/jank/severe', () {
      expect(PqFrameBudget.classify(const Duration(milliseconds: 10), medium),
          PqFrameHealth.smooth);
      expect(PqFrameBudget.classify(const Duration(milliseconds: 20), medium),
          PqFrameHealth.tight);
      expect(PqFrameBudget.classify(const Duration(milliseconds: 40), medium),
          PqFrameHealth.jank);
      expect(PqFrameBudget.classify(const Duration(milliseconds: 120), medium),
          PqFrameHealth.severe);
    });

    test('miss rate and downgrade suggestion', () {
      final smooth = List.filled(60, const Duration(milliseconds: 10));
      final janky = List.filled(60, const Duration(milliseconds: 40));
      expect(PqFrameBudget.missRate(const [], medium), 0);
      expect(PqFrameBudget.missRate(smooth, medium), 0);
      expect(PqFrameBudget.missRate(janky, medium), 1);
      expect(pqSuggestedQuality(PqGraphicsQuality.high, smooth),
          PqGraphicsQuality.high);
      expect(pqSuggestedQuality(PqGraphicsQuality.high, janky),
          PqGraphicsQuality.medium);
      expect(pqSuggestedQuality(PqGraphicsQuality.medium, janky),
          PqGraphicsQuality.low);
      // Never below low, never on thin evidence, never an upgrade.
      expect(pqSuggestedQuality(PqGraphicsQuality.low, janky),
          PqGraphicsQuality.low);
      expect(
          pqSuggestedQuality(
              PqGraphicsQuality.high, janky.take(10).toList()),
          PqGraphicsQuality.high);
    });
  });

  group('image cache policy', () {
    test('scales with tier and clamps to sane bounds', () {
      const mb = 1024 * 1024;
      final low = PqImageCachePolicy.forQuality(PqGraphicsQuality.low);
      final high = PqImageCachePolicy.forQuality(PqGraphicsQuality.high);
      expect(low.maxBytes, 32 * mb);
      expect(high.maxBytes, 128 * mb);
      expect(low.maxEntries, lessThan(high.maxEntries));
      // 1 GB device: cache capped at 1/8 RAM but never below 24 MB floor
      // (128 MB tier -> 128 MB cap here equals tier size).
      final tiny = PqImageCachePolicy.forQuality(PqGraphicsQuality.high,
          deviceMemoryMb: 512);
      expect(tiny.maxBytes, 64 * mb);
      expect(tiny.maxEntries, 80);
      final floor = PqImageCachePolicy.forQuality(PqGraphicsQuality.low,
          deviceMemoryMb: 128);
      expect(floor.maxBytes, 24 * mb);
      // Unknown memory keeps tier defaults.
      expect(
          PqImageCachePolicy.forQuality(PqGraphicsQuality.medium,
                  deviceMemoryMb: 0)
              .maxBytes,
          64 * mb);
    });
  });

  group('colorblind markers', () {
    test('slot mapping is stable, wraps and clamps negatives', () {
      expect(pqMarkerForSlot(0), PqPieceMarker.circle);
      expect(pqMarkerForSlot(1), PqPieceMarker.triangle);
      expect(pqMarkerForSlot(7), PqPieceMarker.heart);
      expect(pqMarkerForSlot(8), PqPieceMarker.circle);
      expect(pqMarkerForSlot(-3), PqPieceMarker.circle);
      // Every slot in the legend has a unique shape.
      final markers = pqMarkerLegend().map((e) => e.marker).toSet();
      expect(markers.length, PqPieceMarker.values.length);
      expect(pqMarkerLegend(slots: 3).length, 3);
      expect(pqMarkerLegend(slots: 99).length, PqPieceMarker.values.length);
      expect(pqLegendSwatches.length, PqPieceMarker.values.length);
      for (final marker in PqPieceMarker.values) {
        expect(marker.labelAr(), isNotEmpty);
        expect(marker.labelEn(), isNotEmpty);
      }
    });
  });

  group('font scale and contrast', () {
    test('font scale clamps and combines with platform scale', () {
      expect(clampFontScale(0.1), pqFontScaleMin);
      expect(clampFontScale(9), pqFontScaleMax);
      expect(clampFontScale(double.nan), 1.0);
      expect(pqEffectiveTextScale(platformScale: 1, fontScale: 1), 1);
      expect(pqEffectiveTextScale(platformScale: 1.3, fontScale: 1.6), 2.0);
      expect(pqEffectiveTextScale(platformScale: 0, fontScale: 1), 1);
      expect(pqEffectiveTextScale(platformScale: 0.5, fontScale: 0.85), 0.8);
    });

    test('WCAG contrast math', () {
      const black = Color(0xFF000000);
      const white = Color(0xFFFFFFFF);
      expect(pqContrastRatio(black, white), closeTo(21, 0.1));
      expect(pqContrastRatio(white, white), closeTo(1, 0.001));
      expect(pqPassesWcagAa(white, black), isTrue);
      expect(pqPassesWcagAa(white, const Color(0xFFFFBB31)), isFalse);
      expect(pqBestForeground(black), white);
      expect(pqBestForeground(white), black);
      // Legend marker stamps always pick a readable foreground.
      for (final swatch in pqLegendSwatches) {
        expect(pqContrastRatio(pqBestForeground(swatch), swatch),
            greaterThan(3));
      }
    });
  });

  group('haptics tier (worker-1 alignment)', () {
    test('intensity buckets', () {
      expect(PqHapticsTier.fromIntensity(0), PqHapticsTier.light);
      expect(PqHapticsTier.fromIntensity(0.5), PqHapticsTier.medium);
      expect(PqHapticsTier.fromIntensity(1), PqHapticsTier.strong);
      expect(PqHapticsTier.fromIntensity(7), PqHapticsTier.strong);
      expect(PqHapticsTier.fromIntensity(-1), PqHapticsTier.light);
    });
  });
}
