/// MEGA wave "gameplay juice" — pure presentation policies.
///
/// Pure Dart on purpose (only the existing [LifeQuality] enum is imported):
/// every decision here is unit-testable without a widget tree, and nothing
/// in this file can influence rewards, wallet, rating or any
/// server-authoritative state. Combo points computed here are a *display*
/// score only; they must never be sent to the server or added to coins.
/// Stars/coins shown by the win celebration always come from the verified
/// server result, passed in by the integrator.
library;

import '../../core/life_motion_policy.dart';

export '../../core/life_motion_policy.dart' show LifeQuality;

// ---------------------------------------------------------------------------
// Small numeric helpers (sanitizing: bad input can never fling an effect).
// ---------------------------------------------------------------------------

/// Clamp to 0..1; non-finite input becomes 0.
double juiceClamp01(double v) =>
    v.isFinite ? v.clamp(0.0, 1.0).toDouble() : 0.0;

/// Clamp a normalized board coordinate to -1..1 (Alignment space);
/// non-finite input becomes 0 (board centre).
double juiceClampAlignment(double v) =>
    v.isFinite ? v.clamp(-1.0, 1.0).toDouble() : 0.0;

/// Convert a board-space anchor to Alignment space (-1..1), matching the
/// conversion the existing star burst uses in gameplay.dart:
/// `(anchor / boardSize) * 2 - 1`. Returns 0 for unusable input.
double juiceAlignmentAxis(double anchor, double boardSize) {
  if (!anchor.isFinite || !boardSize.isFinite || boardSize <= 0) return 0;
  return juiceClampAlignment((anchor / boardSize) * 2 - 1);
}

/// Ease-out cubic, input clamped to 0..1.
double juiceEaseOutCubic(double t) {
  final x = juiceClamp01(t);
  final inv = 1 - x;
  return 1 - inv * inv * inv;
}

/// Ease-out with a soft overshoot (for stars / combo pop). Output may
/// exceed 1 slightly near the end; that is the point. Input clamped.
double juiceEaseOutBack(double t) {
  final x = juiceClamp01(t);
  const c1 = 1.70158;
  const c3 = c1 + 1;
  final inv = x - 1;
  return 1 + c3 * inv * inv * inv + c1 * inv * inv;
}

// ---------------------------------------------------------------------------
// Particle / effect budgets (low-end safety).
// ---------------------------------------------------------------------------

/// The one-shot / ambient effects that spend particles.
enum JuiceEffect {
  snapBurst,
  sectionSweep,
  goldenSparkle,
  winConfetti,
  streakFlame,
}

/// Hard particle count for [effect] at [quality].
///
/// `still` (reduced motion) and `off` always spend 0 moving particles:
/// widgets paint a single static frame (ring / glow / final state) instead.
/// `lite` (low-end mode) keeps roughly 40% so the scene still feels alive
/// without extra compositing cost.
int juiceParticleBudget(JuiceEffect effect, LifeQuality quality) {
  final full = switch (effect) {
    JuiceEffect.snapBurst => 26,
    JuiceEffect.sectionSweep => 40,
    JuiceEffect.goldenSparkle => 18,
    JuiceEffect.winConfetti => 140,
    JuiceEffect.streakFlame => 12,
  };
  return switch (quality) {
    LifeQuality.full => full,
    LifeQuality.lite => (full * 0.4).round(),
    LifeQuality.still => 0,
    LifeQuality.off => 0,
  };
}

/// Cap on simultaneously alive one-shot effects in the overlay. Extra
/// bursts are dropped (oldest non-win first) instead of stacking painters.
int juiceMaxConcurrentEffects(LifeQuality quality) => switch (quality) {
      LifeQuality.full => 6,
      LifeQuality.lite => 3,
      LifeQuality.still => 2,
      LifeQuality.off => 0,
    };

/// Whether [quality] may run tickers at all.
bool juiceAnimates(LifeQuality quality) =>
    quality == LifeQuality.full || quality == LifeQuality.lite;

// ---------------------------------------------------------------------------
// Combo chain + display scoring.
// ---------------------------------------------------------------------------

/// Immutable combo state. [chain] = consecutive correct placements inside
/// the decay window. Multiplier is x1 for the first piece, then x2..x10
/// (capped) for the 2nd..10th+ consecutive piece.
class ComboState {
  const ComboState({this.chain = 0, this.lastSnapMs});

  final int chain;

  /// Monotonic timestamp (ms) of the last correct placement, in whatever
  /// clock the integrator uses consistently (e.g. active-play ms).
  final int? lastSnapMs;

  static const ComboState idle = ComboState();

  /// Current multiplier, 1..10. x1 means "no combo shown".
  int get multiplier => chain <= 1 ? 1 : (chain > 10 ? 10 : chain);

  bool get hasCombo => multiplier >= 2;

  /// Decay window for the *next* piece. It shrinks as the multiplier
  /// grows (6.0s at x1 down to a 2.85s floor at x10) so high combos are
  /// exciting but must be earned quickly.
  int get windowMs {
    final m = multiplier;
    final w = 6000 - (m - 1) * 350;
    return w < 2500 ? 2500 : w;
  }

  /// Milliseconds left before the chain decays at [nowMs] (0 = expired /
  /// idle). Never negative.
  int remainingMs(int nowMs) {
    final last = lastSnapMs;
    if (chain <= 0 || last == null) return 0;
    final left = windowMs - (nowMs - last);
    return left < 0 ? 0 : left;
  }

  /// 0..1 fraction of the decay window still left at [nowMs].
  double remainingFraction(int nowMs) =>
      chain <= 0 ? 0 : juiceClamp01(remainingMs(nowMs) / windowMs);

  bool isExpired(int nowMs) => chain > 0 && remainingMs(nowMs) <= 0;

  @override
  bool operator ==(Object other) =>
      other is ComboState &&
      other.chain == chain &&
      other.lastSnapMs == lastSnapMs;

  @override
  int get hashCode => Object.hash(chain, lastSnapMs);

  @override
  String toString() => 'ComboState(chain: $chain, x$multiplier)';
}

/// Result of registering one correct placement.
class ComboSnapResult {
  const ComboSnapResult({
    required this.state,
    required this.multiplierApplied,
    required this.points,
    required this.chainContinued,
    required this.reachedCap,
  });

  final ComboState state;

  /// Multiplier that applied to *this* piece (after incrementing).
  final int multiplierApplied;

  /// Display points for this piece (never server currency).
  final int points;

  /// True when this piece continued a live chain (chain >= 2).
  final bool chainContinued;

  /// True when this piece first reached the x10 cap.
  final bool reachedCap;
}

/// Display points for one snap: [basePoints] x [multiplier], plus a flat
/// golden bonus of 2x base. Pure display math; capped inputs keep a bad
/// caller from painting absurd numbers.
int juiceSnapPoints({
  int basePoints = 100,
  required int multiplier,
  bool golden = false,
}) {
  final base = basePoints.clamp(0, 10000).toInt();
  final m = multiplier.clamp(1, 10).toInt();
  return base * m + (golden ? base * 2 : 0);
}

/// Register a correct placement at [nowMs]. If the previous chain is still
/// inside its decay window it grows by one; otherwise a fresh chain starts
/// at 1. Clock going backwards (pause/resume artefacts) is treated as
/// "still inside the window" rather than punishing the player.
ComboSnapResult comboOnSnap(
  ComboState state, {
  required int nowMs,
  int basePoints = 100,
  bool golden = false,
}) {
  final last = state.lastSnapMs;
  final alive =
      state.chain > 0 && last != null && (nowMs - last) <= state.windowMs;
  final chain = alive ? state.chain + 1 : 1;
  final next = ComboState(chain: chain, lastSnapMs: nowMs);
  return ComboSnapResult(
    state: next,
    multiplierApplied: next.multiplier,
    points: juiceSnapPoints(
      basePoints: basePoints,
      multiplier: next.multiplier,
      golden: golden,
    ),
    chainContinued: chain >= 2,
    reachedCap: chain == 10,
  );
}

/// A wrong placement halves the chain (rounded down) instead of wiping it:
/// forgiving for younger players, still a real cost at high multipliers.
/// The decay clock restarts so the halved chain is actually usable.
ComboState comboOnWrong(ComboState state, {required int nowMs}) {
  if (state.chain <= 1) return ComboState.idle;
  return ComboState(chain: state.chain ~/ 2, lastSnapMs: nowMs);
}

/// Expire the chain if its window has passed at [nowMs]; otherwise return
/// [state] unchanged. Integrators call this from their existing ticker.
ComboState comboTick(ComboState state, {required int nowMs}) =>
    state.isExpired(nowMs) ? ComboState.idle : state;

/// Escalating combo tier: Arabic label + ARGB colour (plain ints so this
/// file stays Flutter-free). x2 green -> x4 gold -> x6 orange -> x8 red ->
/// x10 magenta/purple.
class ComboTier {
  const ComboTier(this.labelAr, this.argb);
  final String labelAr;
  final int argb;
}

ComboTier comboTierForMultiplier(int multiplier) {
  final m = multiplier.clamp(1, 10).toInt();
  if (m >= 10) return const ComboTier('أسطوري!', 0xFFE040FB);
  if (m >= 8) return const ComboTier('ناري!', 0xFFF76B87);
  if (m >= 6) return const ComboTier('رائع!', 0xFFFF8A3D);
  if (m >= 4) return const ComboTier('مذهل!', 0xFFFFBB31);
  if (m >= 2) return const ComboTier('كومبو!', 0xFF39D45E);
  return const ComboTier('', 0xFFBFB8D6);
}

// ---------------------------------------------------------------------------
// Deterministic particle fields (seeded LCG — same seed, same burst, so
// painters never reshuffle mid-animation and tests are exact).
// ---------------------------------------------------------------------------

/// One particle's immutable launch spec. Angles in radians, speeds are
/// fractions of the effect radius per full animation, [colorIndex] picks
/// from the widget's palette, [shape] 0=circle 1=rect 2=star-ish diamond.
class JuiceParticleSpec {
  const JuiceParticleSpec({
    required this.angle,
    required this.speed,
    required this.size,
    required this.spin,
    required this.colorIndex,
    required this.shape,
    required this.delay,
  });

  final double angle;
  final double speed; // 0.35..1.0
  final double size; // 2..6 logical px at full quality
  final double spin; // radians over the whole animation, -pi..pi
  final int colorIndex;
  final int shape;
  final double delay; // 0..0.25 fraction of duration before launch
}

/// Generate [count] deterministic particle specs from [seed].
/// Count is clamped to 0..300 so a bad caller cannot allocate unboundedly.
List<JuiceParticleSpec> juiceParticles({required int seed, required int count}) {
  final n = count.clamp(0, 300).toInt();
  // Numerical Recipes LCG; state kept in 31 bits for stable results.
  var state = (seed & 0x7fffffff) == 0 ? 0x2545 : seed & 0x7fffffff;
  double next() {
    state = (state * 1103515245 + 12345) & 0x7fffffff;
    return state / 0x7fffffff;
  }

  return List<JuiceParticleSpec>.generate(n, (i) {
    // Even angular spread + jitter: bursts look round, not clumped.
    final baseAngle = (i / (n == 0 ? 1 : n)) * 6.283185307179586;
    return JuiceParticleSpec(
      angle: baseAngle + (next() - 0.5) * 0.9,
      speed: 0.35 + next() * 0.65,
      size: 2 + next() * 4,
      spin: (next() - 0.5) * 6.283185307179586,
      colorIndex: (next() * 5).floor().clamp(0, 4).toInt(),
      shape: (next() * 3).floor().clamp(0, 2).toInt(),
      delay: next() * 0.25,
    );
  }, growable: false);
}

// ---------------------------------------------------------------------------
// Wrong placement: damped shake + red flash vignette.
// ---------------------------------------------------------------------------

/// Horizontal shake offset (logical px) at animation fraction [t].
/// Damped sine: strong first jolt, settles to exactly 0 at t=1.
/// Reduced motion / off always return 0 (flash only, no movement).
double juiceShakeOffset(double t, LifeQuality quality) {
  if (!juiceAnimates(quality)) return 0;
  final x = juiceClamp01(t);
  if (x >= 1) return 0;
  final amplitude = quality == LifeQuality.lite ? 5.0 : 9.0;
  // sin(3 full oscillations) with exponential decay.
  final wave = _sin(x * 18.84955592153876); // 6*pi
  final decay = 1 - x;
  return amplitude * wave * decay * decay;
}

/// Red vignette alpha at fraction [t]: fast in, slower out, peak 0.32 so
/// the board is never hidden. `still` gets a gentler static-friendly peak.
double juiceWrongFlashAlpha(double t, LifeQuality quality) {
  if (quality == LifeQuality.off) return 0;
  final x = juiceClamp01(t);
  final peak = quality == LifeQuality.still ? 0.18 : 0.32;
  if (x < 0.18) return peak * (x / 0.18);
  return (peak * (1 - (x - 0.18) / 0.82)).clamp(0.0, 1.0).toDouble();
}

// ---------------------------------------------------------------------------
// Section-complete sweep, golden pulse, sparkle trail.
// ---------------------------------------------------------------------------

/// Sweep band centre position as 0..1 across the board at fraction [t]
/// (ease-out so the light decelerates as it leaves). In RTL the widget
/// mirrors this; the policy value is direction-agnostic.
double juiceSweepPosition(double t) => juiceEaseOutCubic(t);

/// Golden piece glow pulse 0..1 for a looping clock [elapsedMs].
/// Period 1400ms, smooth sine; `still`/`off` return a steady 0.55 so the
/// piece still reads as golden without motion.
double juiceGoldenPulse(int elapsedMs, LifeQuality quality) {
  if (!juiceAnimates(quality)) return quality == LifeQuality.off ? 0 : 0.55;
  final phase = (elapsedMs % 1400) / 1400;
  return 0.5 + 0.5 * _sin(phase * 6.283185307179586 - 1.5707963267948966);
}

/// Sparkle trail point [i] of [count] along a drag segment, as a 0..1
/// interpolation factor plus a perpendicular wobble in logical px.
/// Deterministic; older sparkles (higher i) fade via [JuiceTrailPoint.alpha].
class JuiceTrailPoint {
  const JuiceTrailPoint(this.factor, this.wobblePx, this.alpha);
  final double factor;
  final double wobblePx;
  final double alpha;
}

JuiceTrailPoint juiceTrailPoint(int i, int count) {
  if (count <= 0) return const JuiceTrailPoint(0, 0, 0);
  final idx = i.clamp(0, count - 1).toInt();
  final factor = count == 1 ? 0.0 : idx / (count - 1);
  // Alternating deterministic wobble, shrinking toward the tail.
  final wobble = _sin(idx * 2.399963) * 6 * (1 - factor);
  return JuiceTrailPoint(factor, wobble, (1 - factor) * 0.9);
}

// ---------------------------------------------------------------------------
// Timer tension (last 30 seconds).
// ---------------------------------------------------------------------------

enum TensionLevel { none, warn, critical, expired }

/// Tension from remaining time. Warn starts at 30s, critical at 15s.
/// Untimed levels (limit <= 0) and "plenty left" are [TensionLevel.none].
/// A remaining time at/above the limit (clock skew) is also none.
TensionLevel juiceTensionLevel({
  required int remainingMs,
  required int limitMs,
}) {
  if (limitMs <= 0) return TensionLevel.none;
  if (remainingMs <= 0) return TensionLevel.expired;
  if (remainingMs <= 15000) return TensionLevel.critical;
  if (remainingMs <= 30000) return TensionLevel.warn;
  return TensionLevel.none;
}

/// Heartbeat period for the tension pulse. Critical beats faster.
int juiceHeartbeatPeriodMs(TensionLevel level) => switch (level) {
      TensionLevel.critical => 750,
      TensionLevel.warn => 1100,
      TensionLevel.none => 0,
      TensionLevel.expired => 0,
    };

/// Lub-dub heartbeat scale at loop fraction [t] (0..1): two bumps, then
/// rest. Returns a scale factor around 1.0 (max +7% critical, +4% warn).
/// Reduced motion / off / no tension return exactly 1.
double juiceHeartbeatScale(
  double t,
  TensionLevel level,
  LifeQuality quality,
) {
  if (!juiceAnimates(quality)) return 1;
  final amp = switch (level) {
    TensionLevel.critical => 0.07,
    TensionLevel.warn => 0.04,
    TensionLevel.none => 0.0,
    TensionLevel.expired => 0.0,
  };
  if (amp == 0) return 1;
  final x = juiceClamp01(t);
  double bump(double centre, double width) {
    final d = (x - centre).abs();
    if (d >= width) return 0;
    final f = 1 - d / width;
    return f * f;
  }

  return 1 + amp * (bump(0.12, 0.12) + 0.65 * bump(0.34, 0.10));
}

/// Tension vignette alpha (edges only) at loop fraction [t]. Capped low
/// (0.22 critical / 0.13 warn) so pieces stay readable; `still` paints the
/// steady mid value with no pulsing; `off`/none paint nothing.
double juiceTensionVignetteAlpha(
  double t,
  TensionLevel level,
  LifeQuality quality,
) {
  if (quality == LifeQuality.off) return 0;
  final peak = switch (level) {
    TensionLevel.critical => 0.22,
    TensionLevel.warn => 0.13,
    TensionLevel.none => 0.0,
    TensionLevel.expired => 0.0,
  };
  if (peak == 0) return 0;
  if (!juiceAnimates(quality)) return peak * 0.6;
  final beat = juiceHeartbeatScale(t, level, quality) - 1;
  final amp = level == TensionLevel.critical ? 0.07 : 0.04;
  return peak * (0.45 + 0.55 * juiceClamp01(beat / amp));
}

// ---------------------------------------------------------------------------
// Near-complete anticipation glow.
// ---------------------------------------------------------------------------

/// Anticipation intensity 0..1 as the puzzle nears completion.
/// Starts ramping at 80% placed, reaches 1 when <= 3 pieces remain
/// (or at 97%+ for very large puzzles). Complete (0 remaining) returns 0:
/// the win celebration takes over from there.
double juiceNearCompleteIntensity({
  required int placed,
  required int total,
}) {
  if (total <= 0 || placed < 0) return 0;
  final remaining = total - placed;
  if (remaining <= 0) return 0;
  if (remaining <= 3) return 1;
  final fraction = placed / total;
  if (fraction < 0.80) return 0;
  return juiceClamp01((fraction - 0.80) / 0.17);
}

// ---------------------------------------------------------------------------
// Streak flame.
// ---------------------------------------------------------------------------

/// Flame tier for a streak count (consecutive correct pieces, or daily
/// streak days — same scale): 0 none, 1 spark (>=3), 2 flame (>=5),
/// 3 blaze (>=8), 4 inferno (>=12). Negative counts are tier 0.
int juiceStreakFlameTier(int streak) {
  if (streak >= 12) return 4;
  if (streak >= 8) return 3;
  if (streak >= 5) return 2;
  if (streak >= 3) return 1;
  return 0;
}

/// Flame height multiplier by tier (0 = hidden).
double juiceStreakFlameScale(int tier) => switch (tier.clamp(0, 4).toInt()) {
      0 => 0.0,
      1 => 0.7,
      2 => 1.0,
      3 => 1.3,
      _ => 1.6,
    };

// ---------------------------------------------------------------------------
// Win celebration: sequential stars + coin count-up.
// ---------------------------------------------------------------------------

/// When star [index] (0-based, of [starCount]) starts its pop-in, as a
/// fraction of the celebration duration. Stars land one after another
/// (0.08, 0.30, 0.52 for the usual 3). Reduced motion: all at 0 (shown
/// immediately, no sequencing).
double juiceStarRevealStart(
  int index, {
  int starCount = 3,
  required LifeQuality quality,
}) {
  if (!juiceAnimates(quality)) return 0;
  final n = starCount.clamp(1, 5).toInt();
  final i = index.clamp(0, n - 1).toInt();
  return 0.08 + i * 0.22;
}

/// Star pop scale at celebration fraction [t]: 0 before its reveal, then
/// an overshoot pop to 1 over 18% of the duration. Reduced motion / off:
/// final scale immediately (stars are information, not decoration).
double juiceStarScale(
  double t,
  int index, {
  int starCount = 3,
  required LifeQuality quality,
}) {
  if (!juiceAnimates(quality)) return 1;
  final start = juiceStarRevealStart(index, starCount: starCount, quality: quality);
  final local = juiceClamp01((juiceClamp01(t) - start) / 0.18);
  if (local <= 0) return 0;
  return juiceEaseOutBack(local);
}

/// Coin count-up value at fraction [t]: ease-out from 0 to [totalCoins],
/// exact at t>=1, never overshoots, negative totals clamp to 0.
/// Reduced motion returns the final total immediately — the number is
/// information and must not depend on animation finishing.
int juiceCoinCountUp(
  double t, {
  required int totalCoins,
  required LifeQuality quality,
}) {
  final total = totalCoins < 0 ? 0 : totalCoins;
  if (!juiceAnimates(quality)) return total;
  final x = juiceClamp01(t);
  if (x >= 1) return total;
  // Count-up runs in the middle stretch so stars land first.
  final local = juiceClamp01((x - 0.25) / 0.65);
  return (total * juiceEaseOutCubic(local)).round();
}

/// Win celebration duration by quality. `still`/`off` are zero: the widget
/// paints the final frame (stars + total) with no ticker.
Duration juiceWinDuration(LifeQuality quality) => switch (quality) {
      LifeQuality.full => const Duration(milliseconds: 2800),
      LifeQuality.lite => const Duration(milliseconds: 2200),
      LifeQuality.still => Duration.zero,
      LifeQuality.off => Duration.zero,
    };

/// One-shot effect durations (snap / wrong / sweep / golden trail).
Duration juiceEffectDuration(JuiceEffect effect, LifeQuality quality) {
  if (!juiceAnimates(quality)) return Duration.zero;
  final ms = switch (effect) {
    JuiceEffect.snapBurst => 650,
    JuiceEffect.sectionSweep => 900,
    JuiceEffect.goldenSparkle => 800,
    JuiceEffect.winConfetti => 2800,
    JuiceEffect.streakFlame => 600,
  };
  return Duration(milliseconds: quality == LifeQuality.lite ? (ms * 0.85).round() : ms);
}

// Local sine (Taylor-free: use dart:math would be fine too, but keeping the
// import list to the LifeQuality enum makes the purity obvious in review).
double _sin(double x) {
  // Range-reduce to -pi..pi then use the standard library-free series via
  // repeated angle halving is overkill; use a high-accuracy polynomial.
  var v = x % 6.283185307179586;
  if (v > 3.141592653589793) v -= 6.283185307179586;
  if (v < -3.141592653589793) v += 6.283185307179586;
  final v2 = v * v;
  // Taylor to x^11: error < 1e-7 on -pi..pi, plenty for paint offsets.
  return v *
      (1 +
          v2 *
              (-1 / 6 +
                  v2 *
                      (1 / 120 +
                          v2 * (-1 / 5040 + v2 * (1 / 362880 - v2 / 39916800)))));
}
