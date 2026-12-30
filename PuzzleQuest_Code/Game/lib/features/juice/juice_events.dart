/// MEGA wave "gameplay juice" — hook events for the integrator.
///
/// The gameplay screen never imports effect widgets directly. It owns one
/// `JuiceController` (juice_overlay.dart), places one `JuiceOverlay` above
/// the board stack, and fires these events from the exact hook points
/// documented in docs/21_MEGA_JUICE_AR.md:
///
///   onSnap            -> JuiceSnapEvent        (piece accepted + placed)
///   onWrong           -> JuiceWrongEvent       (drop outside threshold)
///   onSectionComplete -> JuiceSectionEvent     (row/column completed)
///   onCombo           -> JuiceComboEvent       (multiplier rose to >= x2)
///   onGolden          -> JuiceGoldenEvent      (golden piece snapped)
///   onStreak          -> JuiceStreakEvent      (streak tier rose)
///   onWin             -> JuiceWinEvent         (verified server result)
///
/// Coordinates are Alignment space (-1..1 on both axes), the same space
/// the existing star burst uses: `(anchor / boardSize) * 2 - 1`
/// (see `juiceAlignmentAxis` in juice_policy.dart). All values are
/// sanitized/clamped on construction so a bad caller cannot fling an
/// effect off-screen or paint absurd numbers.
///
/// Events are presentation only. Firing (or dropping) one must never
/// change journal, scoring, rewards or server state.
library;

import 'juice_policy.dart';

/// Base type for every juice hook event.
sealed class JuiceEvent {
  const JuiceEvent();

  /// Deterministic particle seed. Derived from the event payload so the
  /// same snap always bursts the same way (no reshuffle on rebuild).
  int get seed;

  /// Win confetti is never dropped by the concurrency cap; everything
  /// else may be dropped oldest-first on low-end devices.
  bool get isWin => false;
}

/// A piece snapped into place. Fire AFTER the piece is durably placed
/// (journal + board), never on a merely-hovered candidate.
class JuiceSnapEvent extends JuiceEvent {
  JuiceSnapEvent({
    required double alignmentX,
    required double alignmentY,
    this.golden = false,
    int comboMultiplier = 1,
    int points = 0,
  })  : alignmentX = juiceClampAlignment(alignmentX),
        alignmentY = juiceClampAlignment(alignmentY),
        comboMultiplier = comboMultiplier.clamp(1, 10).toInt(),
        points = points.clamp(0, 100000).toInt();

  final double alignmentX;
  final double alignmentY;
  final bool golden;

  /// Multiplier applied to this piece (1 = no combo label).
  final int comboMultiplier;

  /// Display points to float up from the piece (0 = no floating label).
  final int points;

  @override
  int get seed =>
      1000 + ((alignmentX + 1) * 500).round() * 31 +
      ((alignmentY + 1) * 500).round() +
      comboMultiplier * 7 +
      (golden ? 5000 : 0);
}

/// A drop landed outside the snap threshold. Fire in the same branch that
/// plays the wrong-placement sound/haptic. The overlay paints the red
/// vignette flash; wrap the board in `JuiceShake` with the same trigger
/// count for the shake half.
class JuiceWrongEvent extends JuiceEvent {
  JuiceWrongEvent({double alignmentX = 0, double alignmentY = 0})
      : alignmentX = juiceClampAlignment(alignmentX),
        alignmentY = juiceClampAlignment(alignmentY);

  final double alignmentX;
  final double alignmentY;

  @override
  int get seed => 2000 + ((alignmentX + 1) * 100).round();
}

/// A full row or column completed. Fire alongside (or instead of) the
/// existing star burst when `completesRowOrColumn` returns true.
/// [lineIndex]/[gridSize] highlight the exact line when known;
/// [isRow] false means a column. Null line = sweep only.
class JuiceSectionEvent extends JuiceEvent {
  JuiceSectionEvent({
    required double alignmentX,
    required double alignmentY,
    this.isRow = true,
    int? lineIndex,
    int? gridSize,
  })  : alignmentX = juiceClampAlignment(alignmentX),
        alignmentY = juiceClampAlignment(alignmentY),
        gridSize = (gridSize != null && gridSize > 1) ? gridSize : null,
        lineIndex = (lineIndex != null &&
                gridSize != null &&
                gridSize > 1 &&
                lineIndex >= 0 &&
                lineIndex < gridSize)
            ? lineIndex
            : null;

  final double alignmentX;
  final double alignmentY;
  final bool isRow;
  final int? lineIndex;
  final int? gridSize;

  bool get hasLine => lineIndex != null && gridSize != null;

  @override
  int get seed => 3000 + (lineIndex ?? 0) * 17 + (isRow ? 0 : 500);
}

/// The combo multiplier rose (fire when `ComboSnapResult.chainContinued`
/// and the multiplier changed, or on every continued chain — the overlay
/// pops the meter either way; the meter itself is a persistent widget the
/// integrator places in the HUD, fed by the same [ComboState]).
class JuiceComboEvent extends JuiceEvent {
  JuiceComboEvent({required int multiplier, required int chain})
      : multiplier = multiplier.clamp(1, 10).toInt(),
        chain = chain.clamp(0, 999).toInt();

  final int multiplier;
  final int chain;

  @override
  int get seed => 4000 + multiplier * 13 + chain;
}

/// A golden piece snapped (in addition to its [JuiceSnapEvent] with
/// `golden: true`, or standalone if the integrator prefers). Paints the
/// sparkle trail burst at the piece. The persistent glow around a golden
/// piece still in the tray/board is `GoldenGlow`, not an event.
class JuiceGoldenEvent extends JuiceEvent {
  JuiceGoldenEvent({required double alignmentX, required double alignmentY})
      : alignmentX = juiceClampAlignment(alignmentX),
        alignmentY = juiceClampAlignment(alignmentY);

  final double alignmentX;
  final double alignmentY;

  @override
  int get seed =>
      5000 + ((alignmentX + 1) * 500).round() + ((alignmentY + 1) * 500).round() * 3;
}

/// Streak tier rose (consecutive correct pieces or daily streak days).
/// The persistent flame is `StreakFlame`; this event pops it / bursts
/// embers at the HUD anchor. Alignment defaults to top-centre HUD area.
class JuiceStreakEvent extends JuiceEvent {
  JuiceStreakEvent({
    required int streak,
    double alignmentX = 0,
    double alignmentY = -0.85,
  })  : streak = streak.clamp(0, 9999).toInt(),
        alignmentX = juiceClampAlignment(alignmentX),
        alignmentY = juiceClampAlignment(alignmentY);

  final int streak;
  final double alignmentX;
  final double alignmentY;

  int get tier => juiceStreakFlameTier(streak);

  @override
  int get seed => 6000 + streak * 11;
}

/// Level won. Fire ONLY from the verified completion result (server
/// rating/coins), never from local completion alone: [stars] and [coins]
/// are displayed as-is and must be the server-authoritative values.
/// The overlay paints confetti; the sequential stars + coin count-up are
/// `WinCelebration`, placed by the integrator in the win dialog.
class JuiceWinEvent extends JuiceEvent {
  JuiceWinEvent({required int stars, required int coins})
      : stars = stars.clamp(0, 3).toInt(),
        coins = coins.clamp(0, 1000000).toInt();

  final int stars;
  final int coins;

  @override
  bool get isWin => true;

  @override
  int get seed => 7000 + stars * 101 + (coins % 997);
}
