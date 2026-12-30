/// PuzzleQuest haptics — pure pattern policy (mega wave, worker 1/10).
///
/// This file is deliberately free of Flutter/platform imports so every
/// pattern decision is unit-testable on any host: which buzz a game moment
/// gets, how combo/win intensity escalates, how reduced-motion softens,
/// and when throttling/coalescing drops a low-value buzz so the battery
/// and the player's hand are not spammed.
///
/// Owner request (verbatim): «وبعدين عايزك تزود لي احساس الاهتزاز لما يحصل
/// failure لما ال puzzle ما تجيش في مكانها مظبوط وشوف الاماكن فين اللي ممكن
/// نزود فيها موضوع الاهتزاز» — a strong, unmistakable failure buzz when a
/// piece does not land in its place, plus haptics everywhere else they fit.
///
/// Haptics are presentation only. Nothing here can affect coins, stars,
/// attempts, wallet or any server-authoritative state.
library;

import '../../core/haptics_defaults.dart';

/// Every moment in the game that can buzz. One event = one recognisable
/// pattern, so players learn the language by feel:
/// failure is a heavy double-thump, success is a crisp single tick,
/// rewards rise, errors stutter.
enum HapticEvent {
  /// Piece dropped/tapped outside its snap threshold — THE failure buzz.
  wrongPlacement,

  /// Piece snapped into its correct cell.
  correctSnap,

  /// Dragged piece entered the magnet band around its target cell.
  nearSnapMagnet,

  /// Piece picked up from the tray.
  dragPickup,

  /// Piece released back to the tray / drag ended without a snap.
  dragDrop,

  /// Chain of correct placements in quick succession (level scales it).
  combo,

  /// Golden/special piece placed.
  goldenPiece,

  /// A full row or column completed.
  sectionComplete,

  /// Level won; the star sequence (1–3 rising pulses + finale).
  winStars,

  /// Fortune wheel passing a segment peg while spinning.
  wheelTick,

  /// Wheel stopped and the prize landed.
  wheelPrize,

  /// Ordinary button tap.
  buttonTap,

  /// Generic error / shake (form invalid, action refused).
  errorShake,

  /// Daily challenge attempt started.
  dailyChallengeStart,

  /// Daily challenge finished / reward claimed.
  dailyChallengeComplete,

  /// A gift was received.
  giftReceive,

  /// Promoted to a higher league.
  leaguePromotion,

  /// Purchase completed successfully.
  purchaseSuccess,

  /// Purchase failed / was refused.
  purchaseFailure,
}

/// Preemption rank. A pattern may interrupt a lower-priority pattern that
/// is still "playing"; equal/higher priority already playing wins, and
/// [critical] (failure, win) is never swallowed by throttling.
enum HapticPriority {
  low(0),
  normal(1),
  high(2),
  critical(3);

  const HapticPriority(this.rank);
  final int rank;
}

/// One vibration pulse. [delayBeforeMs] is the silent gap before it,
/// [durationMs] how long the motor runs, [intensity] 0..1 strength.
/// The native handlers (see native/) turn a pulse list into an Android
/// `VibrationEffect` waveform / iOS CoreHaptics pattern; the Dart fallback
/// maps intensity onto Flutter's `HapticFeedback` impacts.
class HapticPulse {
  const HapticPulse({
    this.delayBeforeMs = 0,
    required this.durationMs,
    required this.intensity,
  });

  final int delayBeforeMs;
  final int durationMs;
  final double intensity;

  HapticPulse scaled(double factor) => HapticPulse(
        delayBeforeMs: delayBeforeMs,
        durationMs: durationMs,
        intensity: (intensity * factor).clamp(0.0, 1.0).toDouble(),
      );

  Map<String, Object?> toChannelMap() => <String, Object?>{
        'delayMs': delayBeforeMs,
        'durationMs': durationMs,
        'intensity': intensity,
      };

  @override
  bool operator ==(Object other) =>
      other is HapticPulse &&
      other.delayBeforeMs == delayBeforeMs &&
      other.durationMs == durationMs &&
      other.intensity == intensity;

  @override
  int get hashCode => Object.hash(delayBeforeMs, durationMs, intensity);

  @override
  String toString() =>
      'HapticPulse(+${delayBeforeMs}ms ${durationMs}ms @${intensity.toStringAsFixed(2)})';
}

/// A resolved, ready-to-play pattern for one [HapticEvent].
class HapticPattern {
  const HapticPattern({
    required this.event,
    required this.pulses,
    required this.priority,
    required this.cooldownMs,
  });

  final HapticEvent event;
  final List<HapticPulse> pulses;
  final HapticPriority priority;

  /// Minimum gap before the same event may buzz again (battery + sanity).
  /// Critical patterns ignore their own cooldown — failure/win always land.
  final int cooldownMs;

  int get totalDurationMs => pulses.fold(
      0, (sum, p) => sum + p.delayBeforeMs + p.durationMs);

  double get peakIntensity =>
      pulses.fold(0.0, (peak, p) => p.intensity > peak ? p.intensity : peak);

  @override
  String toString() => 'HapticPattern(${event.name}, $pulses)';
}

/// Stateless policy: event + context → pattern (or null = stay silent).
abstract final class HapticsPolicy {
  /// User intensity setting (0..1) → motor multiplier. Even the lowest
  /// non-zero setting stays perceptible; the top end is a little stronger
  /// than the authored patterns (clamped per pulse at 1.0).
  static double intensityMultiplier(double userIntensity) {
    final v = PqHapticsDefaults.normalizeIntensity(userIntensity);
    return 0.35 + 0.95 * v.toDouble();
  }

  /// Resolve [event] to a pattern.
  ///
  /// Returns null when haptics are disabled, or when reduced-motion
  /// silences a low-priority decorative buzz (button ticks, wheel pegs,
  /// magnet pulses). Reduced motion *softens* everything else instead of
  /// removing it — and failure/win keep their full shape, only gentler,
  /// because that feedback is information, not decoration.
  static HapticPattern? resolve(
    HapticEvent event, {
    bool enabled = true,
    double userIntensity = PqHapticsDefaults.intensity,
    bool reducedMotion = false,
    int comboLevel = 0,
    int stars = 0,
    bool bigPrize = false,
  }) {
    if (!enabled) return null;
    final base = _basePattern(event,
        comboLevel: comboLevel, stars: stars, bigPrize: bigPrize);
    var factor = intensityMultiplier(userIntensity);
    var pulses = base.pulses;
    if (reducedMotion) {
      switch (base.priority) {
        case HapticPriority.low:
          return null;
        case HapticPriority.normal:
          pulses = pulses.take(1).toList();
          factor *= 0.45;
        case HapticPriority.high:
        case HapticPriority.critical:
          factor *= 0.6;
      }
    }
    return HapticPattern(
      event: event,
      pulses: pulses.map((p) => p.scaled(factor)).toList(growable: false),
      priority: base.priority,
      cooldownMs: base.cooldownMs,
    );
  }

  static HapticPattern _basePattern(
    HapticEvent event, {
    required int comboLevel,
    required int stars,
    required bool bigPrize,
  }) {
    HapticPulse p(int durationMs, double intensity, [int delayMs = 0]) =>
        HapticPulse(
            delayBeforeMs: delayMs,
            durationMs: durationMs,
            intensity: intensity);
    switch (event) {
      case HapticEvent.wrongPlacement:
        // THE failure buzz: heavy double-thump, second hit stronger and
        // longer — impossible to confuse with the correct-snap tick.
        return HapticPattern(
          event: event,
          priority: HapticPriority.critical,
          cooldownMs: 250,
          pulses: [p(90, 0.95), p(140, 1.0, 70)],
        );
      case HapticEvent.correctSnap:
        return HapticPattern(
          event: event,
          priority: HapticPriority.normal,
          cooldownMs: 90,
          pulses: [p(35, 0.55)],
        );
      case HapticEvent.nearSnapMagnet:
        // Feather-light "you're close" pulse; long cooldown so hovering
        // in the magnet band never becomes a rattle.
        return HapticPattern(
          event: event,
          priority: HapticPriority.low,
          cooldownMs: 450,
          pulses: [p(18, 0.28)],
        );
      case HapticEvent.dragPickup:
        return HapticPattern(
          event: event,
          priority: HapticPriority.low,
          cooldownMs: 120,
          pulses: [p(25, 0.4)],
        );
      case HapticEvent.dragDrop:
        return HapticPattern(
          event: event,
          priority: HapticPriority.low,
          cooldownMs: 120,
          pulses: [p(30, 0.32), p(20, 0.2, 45)],
        );
      case HapticEvent.combo:
        // Escalates with the chain: more pulses, each stronger.
        final level = comboLevel.clamp(1, 8).toInt();
        final count = 1 + (level ~/ 2).clamp(0, 3).toInt(); // 1..4 pulses
        final peak = (0.55 + 0.07 * level).clamp(0.55, 1.0).toDouble();
        return HapticPattern(
          event: event,
          priority: HapticPriority.high,
          cooldownMs: 150,
          pulses: [
            for (var i = 0; i < count; i++)
              p(30 + 8 * i, (peak * (0.7 + 0.3 * (i + 1) / count))
                  .clamp(0.0, 1.0)
                  .toDouble(), i == 0 ? 0 : 55),
          ],
        );
      case HapticEvent.goldenPiece:
        // Sparkle: three quick rising shimmers + a warm landing.
        return HapticPattern(
          event: event,
          priority: HapticPriority.high,
          cooldownMs: 300,
          pulses: [p(25, 0.5), p(25, 0.65, 50), p(25, 0.8, 50), p(90, 0.9, 70)],
        );
      case HapticEvent.sectionComplete:
        return HapticPattern(
          event: event,
          priority: HapticPriority.high,
          cooldownMs: 250,
          pulses: [p(45, 0.7), p(80, 0.9, 60)],
        );
      case HapticEvent.winStars:
        // One rising pulse per star; a 3-star win gets a finale thump.
        final n = stars.clamp(0, 3).toInt();
        if (n == 0) {
          return HapticPattern(
            event: event,
            priority: HapticPriority.critical,
            cooldownMs: 0,
            pulses: [p(70, 0.7), p(110, 0.9, 90)],
          );
        }
        return HapticPattern(
          event: event,
          priority: HapticPriority.critical,
          cooldownMs: 0,
          pulses: [
            for (var i = 0; i < n; i++)
              p(55, 0.6 + 0.15 * i, i == 0 ? 0 : 160),
            if (n == 3) p(160, 1.0, 200),
          ],
        );
      case HapticEvent.wheelTick:
        return HapticPattern(
          event: event,
          priority: HapticPriority.low,
          cooldownMs: 55,
          pulses: [p(12, 0.3)],
        );
      case HapticEvent.wheelPrize:
        return HapticPattern(
          event: event,
          priority: HapticPriority.high,
          cooldownMs: 400,
          pulses: bigPrize
              ? [p(50, 0.75), p(50, 0.9, 80), p(170, 1.0, 100)]
              : [p(45, 0.65), p(100, 0.85, 80)],
        );
      case HapticEvent.buttonTap:
        return HapticPattern(
          event: event,
          priority: HapticPriority.low,
          cooldownMs: 40,
          pulses: [p(15, 0.35)],
        );
      case HapticEvent.errorShake:
        // Stutter: three short equal knocks — distinct from the
        // wrong-placement double-thump (heavier, uneven).
        return HapticPattern(
          event: event,
          priority: HapticPriority.high,
          cooldownMs: 350,
          pulses: [p(45, 0.8), p(45, 0.8, 60), p(45, 0.8, 60)],
        );
      case HapticEvent.dailyChallengeStart:
        return HapticPattern(
          event: event,
          priority: HapticPriority.normal,
          cooldownMs: 500,
          pulses: [p(40, 0.55), p(70, 0.75, 70)],
        );
      case HapticEvent.dailyChallengeComplete:
        return HapticPattern(
          event: event,
          priority: HapticPriority.critical,
          cooldownMs: 0,
          pulses: [p(50, 0.7), p(50, 0.85, 90), p(140, 1.0, 110)],
        );
      case HapticEvent.giftReceive:
        return HapticPattern(
          event: event,
          priority: HapticPriority.high,
          cooldownMs: 400,
          pulses: [p(35, 0.55), p(35, 0.7, 70), p(90, 0.85, 80)],
        );
      case HapticEvent.leaguePromotion:
        // Fanfare climb.
        return HapticPattern(
          event: event,
          priority: HapticPriority.critical,
          cooldownMs: 0,
          pulses: [
            p(45, 0.6),
            p(45, 0.75, 80),
            p(45, 0.9, 80),
            p(180, 1.0, 110),
          ],
        );
      case HapticEvent.purchaseSuccess:
        return HapticPattern(
          event: event,
          priority: HapticPriority.high,
          cooldownMs: 400,
          pulses: [p(40, 0.6), p(90, 0.85, 70)],
        );
      case HapticEvent.purchaseFailure:
        // Descending "no": strong then weaker, longer tail.
        return HapticPattern(
          event: event,
          priority: HapticPriority.high,
          cooldownMs: 400,
          pulses: [p(110, 0.95), p(80, 0.6, 80)],
        );
    }
  }
}

enum GateDecision { play, droppedCooldown, droppedBusy }

/// Throttling / coalescing / preemption gate (pure, clock injected).
///
/// Rules, in order:
/// 1. Critical patterns (wrong placement, win, daily complete, league
///    promotion) ALWAYS play — never swallowed by cooldown or a busy motor.
/// 2. Same event inside its cooldown → dropped (coalesced).
/// 3. A pattern still playing blocks equal/lower priority; higher
///    priority preempts it.
class HapticsGate {
  final Map<HapticEvent, int> _lastPlayedAtMs = {};
  int _busyUntilMs = -1;
  int _busyPriorityRank = -1;

  /// Diagnostics: how many buzzes were coalesced away this session.
  int droppedCount = 0;

  GateDecision decide(HapticPattern pattern, int nowMs) {
    if (pattern.priority == HapticPriority.critical) {
      _record(pattern, nowMs);
      return GateDecision.play;
    }
    final last = _lastPlayedAtMs[pattern.event];
    if (last != null && nowMs - last < pattern.cooldownMs) {
      droppedCount++;
      return GateDecision.droppedCooldown;
    }
    if (nowMs < _busyUntilMs &&
        pattern.priority.rank <= _busyPriorityRank) {
      droppedCount++;
      return GateDecision.droppedBusy;
    }
    _record(pattern, nowMs);
    return GateDecision.play;
  }

  void _record(HapticPattern pattern, int nowMs) {
    _lastPlayedAtMs[pattern.event] = nowMs;
    _busyUntilMs = nowMs + pattern.totalDurationMs;
    _busyPriorityRank = pattern.priority.rank;
  }

  void reset() {
    _lastPlayedAtMs.clear();
    _busyUntilMs = -1;
    _busyPriorityRank = -1;
    droppedCount = 0;
  }
}

/// Edge-triggered near-snap detection: fires once when a dragged piece
/// enters the magnet band (just outside the snap threshold), re-arms only
/// after it leaves the band — so hovering never rattles.
class NearSnapTracker {
  bool _inside = false;

  /// Magnet band: farther than [threshold] (not snapped yet) but within
  /// [bandFactor]× of it. Returns true exactly on the entering edge.
  bool update({required double distance, required double threshold}) {
    const bandFactor = 1.7;
    final inside = threshold > 0 &&
        distance.isFinite &&
        distance > threshold &&
        distance <= threshold * bandFactor;
    final entered = inside && !_inside;
    _inside = inside;
    return entered;
  }

  void reset() => _inside = false;
}

/// Counts a chain of correct placements inside a rolling window.
/// A wrong placement breaks the chain.
class ComboTracker {
  ComboTracker({this.windowMs = 4000});

  final int windowMs;
  int _level = 0;
  int _lastCorrectAtMs = -1 << 30;

  int get level => _level;

  /// Register a correct placement; returns the new chain level (≥1).
  /// Level 1 is a lone placement; haptics escalate from level 2 up.
  int registerCorrect(int nowMs) {
    _level = (nowMs - _lastCorrectAtMs <= windowMs) ? _level + 1 : 1;
    _lastCorrectAtMs = nowMs;
    return _level;
  }

  void registerWrong() {
    _level = 0;
    _lastCorrectAtMs = -1 << 30;
  }

  void reset() => registerWrong();
}

/// Fires when a spinning wheel crosses a segment boundary, so the
/// integrator can tick once per peg instead of per animation frame.
/// The gate's 55ms cooldown additionally caps the tick rate at speed.
class WheelTickTracker {
  int? _lastSegment;

  /// [angleRadians] is the wheel's current rotation, [segmentCount] the
  /// number of prize segments. Returns true on a boundary crossing.
  bool update({required double angleRadians, required int segmentCount}) {
    if (segmentCount <= 0 || !angleRadians.isFinite) return false;
    const twoPi = 6.283185307179586;
    final sweep = twoPi / segmentCount;
    final segment = ((angleRadians % twoPi) / sweep).floor();
    final crossed = _lastSegment != null && segment != _lastSegment;
    _lastSegment = segment;
    return crossed;
  }

  void reset() => _lastSegment = null;
}
