/// Wave-2 "life" (3D-feel & village aliveness) presentation policy.
///
/// Pure Dart on purpose: every decision here is unit-testable without a
/// widget tree, and nothing in this file can influence scoring, rewards or
/// any server-authoritative state. It only decides how much decorative
/// motion the client may paint.
library;

/// How much decorative motion is allowed right now.
///
/// * [full]    – parallax, tilt, animated village life, star bursts.
/// * [lite]    – low-end mode: fewer/slower particles, no parallax/tilt,
///               still animated so the scene does not feel dead.
/// * [still]   – reduced motion (in-app toggle or OS disable-animations):
///               one static painted frame, no running tickers.
/// * [off]     – owner/player turned life effects off entirely.
enum LifeQuality { full, lite, still, off }

/// Resolve the effective quality from the player's preferences.
///
/// Precedence is deliberate: an explicit off wins over everything, then
/// reduced motion (accessibility) wins over the low-end performance mode.
LifeQuality resolveLifeQuality({
  required bool lifeEffectsEnabled,
  required bool reduceMotion,
  required bool disableAnimations,
  required bool lowEndMode,
}) {
  if (!lifeEffectsEnabled) return LifeQuality.off;
  if (reduceMotion || disableAnimations) return LifeQuality.still;
  if (lowEndMode) return LifeQuality.lite;
  return LifeQuality.full;
}

extension LifeQualityMotion on LifeQuality {
  /// Whether any AnimationController may run.
  bool get animates => this == LifeQuality.full || this == LifeQuality.lite;

  /// Pointer-driven 3D feel (parallax layers / card tilt). Disabled on
  /// low-end devices where the extra compositing layers cost the most.
  bool get pointerFeel => this == LifeQuality.full;

  /// Relative particle budget for painted effects (1 = full).
  double get particleBudget => switch (this) {
        LifeQuality.full => 1.0,
        LifeQuality.lite => 0.4,
        LifeQuality.still => 0.6,
        LifeQuality.off => 0.0,
      };
}

/// Clamp a normalized drag-parallax offset to [-1, 1] on both axes.
/// Non-finite input (should not happen from real pointers) becomes 0 so a
/// bad event can never fling a layer off-screen.
({double x, double y}) clampParallaxOffset(double x, double y) {
  double clampAxis(double v) =>
      v.isFinite ? v.clamp(-1.0, 1.0).toDouble() : 0.0;
  return (x: clampAxis(x), y: clampAxis(y));
}

/// Time-of-day tint for the village/world scenes, as plain ARGB parts so
/// this file stays Flutter-free. [alpha] is 0..1 overlay strength.
class LifeTint {
  const LifeTint(this.red, this.green, this.blue, this.alpha, this.phase);
  final int red, green, blue;
  final double alpha;

  /// 'dawn' | 'day' | 'dusk' | 'night' — for docs/tests, not shown raw.
  final String phase;
}

/// Tint by local hour (0-23). Day is almost clear so artwork stays true;
/// dawn/dusk are warm; night is a soft blue that never hides gameplay UI
/// (alpha stays well under 0.35).
LifeTint lifeTintForHour(int hour) {
  final h = ((hour % 24) + 24) % 24;
  if (h >= 5 && h < 8) return const LifeTint(255, 166, 88, 0.14, 'dawn');
  if (h >= 8 && h < 17) return const LifeTint(255, 244, 214, 0.04, 'day');
  if (h >= 17 && h < 20) return const LifeTint(255, 128, 84, 0.18, 'dusk');
  return const LifeTint(38, 54, 120, 0.26, 'night');
}

/// Cell index (row-major) for a piece anchor in board coordinates.
/// Returns -1 when the anchor/grid is unusable instead of guessing.
int lifeCellIndex({
  required double anchorX,
  required double anchorY,
  required double boardSize,
  required int gridSize,
}) {
  if (gridSize <= 0 || boardSize <= 0) return -1;
  if (!anchorX.isFinite || !anchorY.isFinite) return -1;
  final cell = boardSize / gridSize;
  final col = (anchorX / cell).floor().clamp(0, gridSize - 1).toInt();
  final row = (anchorY / cell).floor().clamp(0, gridSize - 1).toInt();
  return row * gridSize + col;
}

/// True when placing [cell] completes its full row or its full column.
/// [placedCells] must already include [cell]. Pure celebration logic only;
/// it never grants anything.
bool completesRowOrColumn({
  required int gridSize,
  required Set<int> placedCells,
  required int cell,
}) {
  if (gridSize <= 1 || cell < 0 || cell >= gridSize * gridSize) return false;
  final row = cell ~/ gridSize;
  final col = cell % gridSize;
  var rowDone = true, colDone = true;
  for (var i = 0; i < gridSize; i++) {
    if (!placedCells.contains(row * gridSize + i)) rowDone = false;
    if (!placedCells.contains(i * gridSize + col)) colDone = false;
  }
  return rowDone || colDone;
}
