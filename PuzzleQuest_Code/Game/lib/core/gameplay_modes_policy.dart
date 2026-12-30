/// Zoom / ghost-preview / zen-vs-timed presentation policy.
///
/// Pure Dart on purpose (like `life_motion_policy.dart` and
/// `guide_policy.dart`): every bound below is unit-testable without a
/// widget tree, and nothing here can influence scoring, rewards, hints,
/// preview entitlements or any other server-authoritative state.
///
/// Guardrails that callers must keep:
/// * The server owns attempt timers and preview entitlements. [GameplayMode.zen]
///   is a *presentation* choice for local/practice play; it never extends,
///   pauses or bypasses a server entitlement that was actually issued.
/// * Ghost opacity is capped well below opaque so the underlay can guide
///   without ever substituting for the (entitlement-gated) full preview.
/// * Reduced motion removes *animated* zoom/fades; it must never remove
///   user-driven pinch/pan zoom, which is an accessibility aid.
library;

import 'dart:math' as math;

/// How a board is presented to the player.
enum GameplayMode {
  /// No countdown pressure: no fail-on-timeout, ghost guide may stay on,
  /// preview is a local look at the picture. Local/practice only — a zen
  /// presentation must not be used to claim verified timed rewards.
  zen,

  /// The classic race against the clock: countdown shown, timeout ends
  /// the attempt, preview seconds are entitlement-gated by the server.
  timed,
}

/// Difficulty derived from piece count alone (the catalogue's only
/// difficulty signal today). Thresholds match the published boards
/// (16 / 36 / 64 / 100 pieces).
enum PieceDifficulty { relaxed, classic, challenge, expert }

/// Piece counts the content pipeline publishes. Difficulty selection
/// should offer exactly these rather than arbitrary counts the Studio
/// has not cut masks for.
const List<int> supportedPieceCounts = [16, 36, 64, 100];

PieceDifficulty difficultyForPieceCount(int pieceCount) {
  if (pieceCount <= 16) return PieceDifficulty.relaxed;
  if (pieceCount <= 36) return PieceDifficulty.classic;
  if (pieceCount <= 64) return PieceDifficulty.challenge;
  return PieceDifficulty.expert;
}

/// Snap an arbitrary/requested count to the nearest supported board.
/// Ties snap *down* (the gentler board), non-positive input yields the
/// smallest board, and anything above the largest clamps to it.
int normalizePieceCount(int pieceCount) {
  var best = supportedPieceCounts.first;
  for (final candidate in supportedPieceCounts) {
    if ((candidate - pieceCount).abs() < (best - pieceCount).abs()) {
      best = candidate;
    }
  }
  return best;
}

/// Grid side for a board (4/6/8/10 for the supported counts). For a
/// non-square count this is the ceiling root, never zero.
int gridSizeForPieceCount(int pieceCount) =>
    math.max(1, math.sqrt(math.max(1, pieceCount)).ceil());

/// Timed-mode limit, mirroring `PuzzleGameplayPolicy.durationSeconds`
/// in `models.dart` (kept in sync by the modes contract test). The
/// server re-derives and enforces its own limit; this is display only.
int timedLimitSeconds(int pieceCount) =>
    pieceCount <= 16 ? 120 : pieceCount <= 32 ? 150 : 240;

/// Immutable bundle of presentation rules for one board + mode.
class GameplayModeProfile {
  const GameplayModeProfile({
    required this.mode,
    required this.pieceCount,
    required this.difficulty,
    required this.gridSize,
    required this.maxZoom,
    required this.ghostOpacity,
    required this.timeLimitSeconds,
    required this.previewSeconds,
  });

  final GameplayMode mode;

  /// Normalized to [supportedPieceCounts].
  final int pieceCount;
  final PieceDifficulty difficulty;
  final int gridSize;

  /// Upper zoom bound; denser boards earn more zoom (see [BoardZoomPolicy]).
  final double maxZoom;

  /// Base ghost-underlay opacity, before progress fading.
  final double ghostOpacity;

  /// Null in zen (no countdown). Display only in timed — server enforces.
  final int? timeLimitSeconds;

  /// Entitlement preview length the UI may *request* in timed mode;
  /// null in zen, where preview is a local, unmetered look. The server
  /// decides what is actually granted either way.
  final int? previewSeconds;

  bool get isZen => mode == GameplayMode.zen;
  bool get showsCountdown => !isZen;
  bool get failsOnTimeout => !isZen;

  /// Zen is for relaxed/local play; it must not present itself as a
  /// verified timed result. Callers gate rewards on the server attempt,
  /// never on this flag alone.
  bool get presentsAsVerifiedTimed => !isZen;

  String get difficultyLabelAr => switch (difficulty) {
        PieceDifficulty.relaxed => 'مريحة',
        PieceDifficulty.classic => 'كلاسيكية',
        PieceDifficulty.challenge => 'تحدي',
        PieceDifficulty.expert => 'خبير',
      };

  String get difficultyLabelEn => switch (difficulty) {
        PieceDifficulty.relaxed => 'Relaxed',
        PieceDifficulty.classic => 'Classic',
        PieceDifficulty.challenge => 'Challenge',
        PieceDifficulty.expert => 'Expert',
      };
}

/// Resolve the profile for [mode] on a board of [pieceCount] pieces.
/// Unknown modes from persisted/remote strings fall back to timed —
/// the stricter presentation — never to zen.
GameplayModeProfile gameplayModeProfile({
  required GameplayMode mode,
  required int pieceCount,
}) {
  final pieces = normalizePieceCount(pieceCount);
  final zen = mode == GameplayMode.zen;
  return GameplayModeProfile(
    mode: mode,
    pieceCount: pieces,
    difficulty: difficultyForPieceCount(pieces),
    gridSize: gridSizeForPieceCount(pieces),
    maxZoom: BoardZoomPolicy.maxScaleForPieceCount(pieces),
    ghostOpacity: GhostPreviewPolicy.baseOpacity(mode: mode),
    timeLimitSeconds: zen ? null : timedLimitSeconds(pieces),
    previewSeconds: zen ? null : 10,
  );
}

GameplayMode gameplayModeFromName(String? name) =>
    name == GameplayMode.zen.name ? GameplayMode.zen : GameplayMode.timed;

/// Zoom/pan bounds for the square board.
///
/// Coordinates are plain doubles (viewport logical pixels) so this file
/// stays Flutter-free: `pan` is the translation applied after scaling,
/// i.e. a board point `p` lands at `p * scale + pan`.
abstract final class BoardZoomPolicy {
  /// Never zoom out past fit-to-viewport; the whole board is the floor.
  static const double minScale = 1.0;

  /// Absolute ceiling regardless of piece count, so a bad input can
  /// never strand the player inside one piece.
  static const double absoluteMaxScale = 4.0;

  /// Denser boards need more magnification to read interlocking tabs:
  /// 16→2.0, 36→2.5, 64→3.0, 100→4.0.
  static double maxScaleForPieceCount(int pieceCount) =>
      switch (difficultyForPieceCount(normalizePieceCount(pieceCount))) {
        PieceDifficulty.relaxed => 2.0,
        PieceDifficulty.classic => 2.5,
        PieceDifficulty.challenge => 3.0,
        PieceDifficulty.expert => absoluteMaxScale,
      };

  /// Clamp [scale] into `[minScale, max]`; non-finite input resets to
  /// fit-to-viewport instead of propagating NaN into the transform.
  static double clampScale(double scale, {required int pieceCount}) {
    if (!scale.isFinite) return minScale;
    return scale
        .clamp(minScale, maxScaleForPieceCount(pieceCount))
        .toDouble();
  }

  /// Clamp pan so the scaled board always covers the viewport: no
  /// empty gutters, no losing the board off-screen. At scale 1 the
  /// only legal pan is (0, 0). Non-finite components become 0.
  static ({double x, double y}) clampPan({
    required double panX,
    required double panY,
    required double scale,
    required double viewportWidth,
    required double viewportHeight,
    required int pieceCount,
  }) {
    final s = clampScale(scale, pieceCount: pieceCount);
    double axis(double pan, double viewport) {
      if (!pan.isFinite || !viewport.isFinite || viewport <= 0) return 0;
      final overflow = viewport * (s - 1);
      if (overflow <= 0) return 0;
      return pan.clamp(-overflow, 0).toDouble();
    }

    return (
      x: axis(panX, viewportWidth),
      y: axis(panY, viewportHeight),
    );
  }

  /// Zoom to [targetScale] keeping the board point under the focal
  /// point (pinch centre / double-tap location) stationary, then clamp
  /// both scale and pan. Returns the full legal transform.
  static ({double scale, double panX, double panY}) zoomAbout({
    required double currentScale,
    required double panX,
    required double panY,
    required double targetScale,
    required double focalX,
    required double focalY,
    required double viewportWidth,
    required double viewportHeight,
    required int pieceCount,
  }) {
    final from = clampScale(currentScale, pieceCount: pieceCount);
    final to = clampScale(targetScale, pieceCount: pieceCount);
    final fx = focalX.isFinite ? focalX : viewportWidth / 2;
    final fy = focalY.isFinite ? focalY : viewportHeight / 2;
    final ratio = to / from;
    final pan = clampPan(
      panX: fx - (fx - (panX.isFinite ? panX : 0)) * ratio,
      panY: fy - (fy - (panY.isFinite ? panY : 0)) * ratio,
      scale: to,
      viewportWidth: viewportWidth,
      viewportHeight: viewportHeight,
      pieceCount: pieceCount,
    );
    return (scale: to, panX: pan.x, panY: pan.y);
  }

  /// Double-tap toggles between fit and a comfortable reading zoom
  /// (half the board's max, at least 1.5×). Returns the target scale.
  static double doubleTapTargetScale({
    required double currentScale,
    required int pieceCount,
  }) {
    final current = clampScale(currentScale, pieceCount: pieceCount);
    if (current > minScale + 0.01) return minScale;
    return clampScale(
      math.max(1.5, maxScaleForPieceCount(pieceCount) / 2),
      pieceCount: pieceCount,
    );
  }

  static bool isZoomed(double scale) =>
      scale.isFinite && scale > minScale + 0.01;
}

/// Ghost (faint master-image underlay / translucent preview) rules.
abstract final class GhostPreviewPolicy {
  /// Hard ceiling: a ghost guides, it never replaces the real preview.
  static const double maxOpacity = 0.5;

  /// Matches the board's historical hardcoded 0.28 underlay in timed
  /// play; zen may be a little clearer because nothing is at stake.
  static double baseOpacity({required GameplayMode mode}) =>
      mode == GameplayMode.zen ? 0.35 : 0.28;

  /// Effective opacity for the current progress. In timed mode the
  /// ghost fades as the picture fills in (0.28 → 0.12) so placed
  /// pieces stay the visual focus; zen keeps its steady guide.
  /// [placedFraction] is clamped to 0..1, non-finite counts as 0.
  static double opacity({
    required GameplayMode mode,
    required bool enabled,
    double placedFraction = 0,
  }) {
    if (!enabled) return 0;
    final fraction =
        placedFraction.isFinite ? placedFraction.clamp(0.0, 1.0).toDouble() : 0.0;
    final value = mode == GameplayMode.zen
        ? baseOpacity(mode: mode)
        : baseOpacity(mode: mode) - 0.16 * fraction;
    return value.clamp(0.0, maxOpacity).toDouble();
  }

  static bool visible({
    required GameplayMode mode,
    required bool enabled,
    double placedFraction = 0,
  }) =>
      opacity(mode: mode, enabled: enabled, placedFraction: placedFraction) >
      0;
}

/// Reduced-motion resolution for board zoom/ghost transitions.
enum BoardMotion { full, reduced }

BoardMotion resolveBoardMotion({
  required bool reduceMotion,
  required bool disableAnimations,
}) =>
    (reduceMotion || disableAnimations)
        ? BoardMotion.reduced
        : BoardMotion.full;

extension BoardMotionRules on BoardMotion {
  bool get reduced => this == BoardMotion.reduced;

  /// Animated zoom (double-tap / reset) duration; zero = jump cut.
  Duration get zoomAnimation =>
      reduced ? Duration.zero : const Duration(milliseconds: 220);

  /// Ghost fade in/out duration; zero = appear/disappear instantly.
  Duration get ghostFade =>
      reduced ? Duration.zero : const Duration(milliseconds: 180);

  /// User-driven pinch/pan is never taken away by reduced motion.
  bool get allowsUserZoom => true;

  /// Decorative pulsing (e.g. a low-time preview throb) is motion.
  bool get allowsDecorativePulse => !reduced;
}
