import 'settings_state.dart';

/// Pure performance guards: frame budget, particle budget and image-cache
/// sizing per graphics tier. No Flutter imports — every rule is unit
/// tested in `test/settings_policy_test.dart` and can be called from
/// gameplay, life-effects and the image pipeline alike.
///
/// Integration hooks (docs/27_MEGA_SETTINGS_AR.md):
///  * `life_effects.dart` star bursts: cap spawn counts with
///    [PqPerformanceBudget.clampParticles].
///  * App start / quality change: apply [PqImageCachePolicy] to
///    `PaintingBinding.instance.imageCache`.
///  * Frame callbacks: classify overruns with [PqFrameBudget.classify]
///    and, on sustained jank, suggest a downgrade via
///    [pqSuggestedQuality].
class PqPerformanceBudget {
  const PqPerformanceBudget({
    required this.quality,
    required this.targetFps,
    required this.maxParticlesPerBurst,
    required this.maxConcurrentParticles,
    required this.maxConcurrentAnimations,
    required this.parallaxLayers,
    required this.blurEnabled,
    required this.shadowsEnabled,
    required this.textureScale,
  });

  final PqGraphicsQuality quality;

  /// Frame-rate the tier aims to hold (30 on low to save battery).
  final int targetFps;

  /// Hard cap for a single celebration/placement burst.
  final int maxParticlesPerBurst;

  /// Hard cap across all live particle systems.
  final int maxConcurrentParticles;

  /// Ambient looping animations allowed at once (village life, tilt...).
  final int maxConcurrentAnimations;

  /// Parallax layers rendered behind boards/village scenes.
  final int parallaxLayers;

  final bool blurEnabled;
  final bool shadowsEnabled;

  /// Decode scale for large artwork (1.0 = full resolution).
  final double textureScale;

  Duration get frameBudget =>
      Duration(microseconds: (1000000 / targetFps).round());

  /// Caps a requested burst size. Reduced motion always wins: no
  /// particles at all, matching the accessibility promise.
  int clampParticles(int requested, {bool reducedMotion = false}) {
    if (reducedMotion || requested <= 0) return 0;
    return requested > maxParticlesPerBurst
        ? maxParticlesPerBurst
        : requested;
  }

  /// Remaining particle headroom given what is already alive.
  int particleHeadroom(int alive, {bool reducedMotion = false}) {
    if (reducedMotion) return 0;
    final remaining = maxConcurrentParticles - alive;
    return remaining < 0 ? 0 : remaining;
  }

  bool animationAllowed(int running, {bool reducedMotion = false}) =>
      !reducedMotion && running < maxConcurrentAnimations;
}

/// Budget table. `lowMemory` (integrator passes true when the device
/// reports <= 2 GB RAM or an image-cache eviction storm) thins every
/// tier one notch without changing the player's saved choice.
PqPerformanceBudget pqBudgetFor(
  PqGraphicsQuality quality, {
  bool lowMemory = false,
}) {
  final effective = lowMemory
      ? switch (quality) {
          PqGraphicsQuality.high => PqGraphicsQuality.medium,
          PqGraphicsQuality.medium => PqGraphicsQuality.low,
          PqGraphicsQuality.low => PqGraphicsQuality.low,
        }
      : quality;
  return switch (effective) {
    PqGraphicsQuality.low => const PqPerformanceBudget(
        quality: PqGraphicsQuality.low,
        targetFps: 30,
        maxParticlesPerBurst: 12,
        maxConcurrentParticles: 40,
        maxConcurrentAnimations: 2,
        parallaxLayers: 1,
        blurEnabled: false,
        shadowsEnabled: false,
        textureScale: 0.6,
      ),
    PqGraphicsQuality.medium => const PqPerformanceBudget(
        quality: PqGraphicsQuality.medium,
        targetFps: 60,
        maxParticlesPerBurst: 36,
        maxConcurrentParticles: 140,
        maxConcurrentAnimations: 6,
        parallaxLayers: 2,
        blurEnabled: false,
        shadowsEnabled: true,
        textureScale: 0.85,
      ),
    PqGraphicsQuality.high => const PqPerformanceBudget(
        quality: PqGraphicsQuality.high,
        targetFps: 60,
        maxParticlesPerBurst: 80,
        maxConcurrentParticles: 320,
        maxConcurrentAnimations: 12,
        parallaxLayers: 3,
        blurEnabled: true,
        shadowsEnabled: true,
        textureScale: 1.0,
      ),
  };
}

enum PqFrameHealth { smooth, tight, jank, severe }

/// Frame-time classification against a tier budget. Pure; feed it the
/// total frame span from `FrameTiming` in the integrator.
abstract final class PqFrameBudget {
  static PqFrameHealth classify(Duration frameTime, PqPerformanceBudget b) {
    final budgetUs = b.frameBudget.inMicroseconds;
    final actualUs = frameTime.inMicroseconds;
    if (actualUs <= budgetUs) return PqFrameHealth.smooth;
    if (actualUs <= budgetUs * 1.5) return PqFrameHealth.tight;
    if (actualUs <= budgetUs * 3) return PqFrameHealth.jank;
    return PqFrameHealth.severe;
  }

  /// Fraction of frames that missed the budget (0..1). Empty => 0.
  static double missRate(List<Duration> frames, PqPerformanceBudget b) {
    if (frames.isEmpty) return 0;
    final missed =
        frames.where((f) => f > b.frameBudget).length;
    return missed / frames.length;
  }
}

/// Suggests a one-step downgrade when recent frames sustainably miss the
/// current tier's budget; never suggests an upgrade (the player owns the
/// setting) and never drops below low. Returns [current] when healthy
/// or when there is too little evidence (< 30 frames).
PqGraphicsQuality pqSuggestedQuality(
  PqGraphicsQuality current,
  List<Duration> recentFrames, {
  double missThreshold = 0.35,
}) {
  if (current == PqGraphicsQuality.low || recentFrames.length < 30) {
    return current;
  }
  final rate = PqFrameBudget.missRate(recentFrames, pqBudgetFor(current));
  if (rate < missThreshold) return current;
  return current == PqGraphicsQuality.high
      ? PqGraphicsQuality.medium
      : PqGraphicsQuality.low;
}

/// Image-cache sizing policy. Apply to
/// `PaintingBinding.instance.imageCache.maximumSizeBytes` /
/// `maximumSize` at startup and whenever quality changes.
class PqImageCachePolicy {
  const PqImageCachePolicy({required this.maxBytes, required this.maxEntries});

  final int maxBytes;
  final int maxEntries;

  static const int _mb = 1024 * 1024;

  /// [deviceMemoryMb] is optional integrator input (null = unknown);
  /// the cache never exceeds 1/8 of device RAM and is clamped to
  /// [24 MB, 192 MB] regardless of tier.
  factory PqImageCachePolicy.forQuality(
    PqGraphicsQuality quality, {
    int? deviceMemoryMb,
  }) {
    var bytes = switch (quality) {
      PqGraphicsQuality.low => 32 * _mb,
      PqGraphicsQuality.medium => 64 * _mb,
      PqGraphicsQuality.high => 128 * _mb,
    };
    var entries = switch (quality) {
      PqGraphicsQuality.low => 60,
      PqGraphicsQuality.medium => 120,
      PqGraphicsQuality.high => 220,
    };
    if (deviceMemoryMb != null && deviceMemoryMb > 0) {
      final eighth = deviceMemoryMb * _mb ~/ 8;
      if (eighth < bytes) bytes = eighth;
      if (deviceMemoryMb <= 2048 && entries > 80) entries = 80;
    }
    bytes = bytes.clamp(24 * _mb, 192 * _mb);
    return PqImageCachePolicy(maxBytes: bytes, maxEntries: entries);
  }
}
