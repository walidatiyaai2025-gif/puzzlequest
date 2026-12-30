/// SINGLE SOURCE OF TRUTH for haptics settings (polish wave).
///
/// The mega wave shipped two different defaults for the same key:
/// `HapticsService` defaulted intensity to 1.0 while the settings
/// feature (`PqSettingsState` / `PqSettingsKeys`) defaulted it to 0.6,
/// so a fresh install buzzed at full strength until the settings
/// screen was opened and persisted 0.6 — then suddenly got gentler.
///
/// Canonical default: **0.6**. Rationale: `HapticsPolicy.
/// intensityMultiplier(0.6) = 0.92`, i.e. the authored patterns play
/// essentially as designed (the critical wrong-placement double-thump
/// stays heavy at ~0.87/0.92), whereas 1.0 multiplies by 1.3 and
/// clamps most pulses to the motor maximum, flattening the authored
/// distinction between a snap tick and the failure buzz. Players who
/// want maximum can still slide to 100%.
///
/// Every reader/writer must use these constants — never re-declare a
/// key string or a numeric default elsewhere.
abstract final class PqHapticsDefaults {
  static const String enabledKey = 'puzzlequest.haptics_enabled';
  static const String intensityKey = 'puzzlequest.haptics_intensity';
  static const String reduceMotionKey = 'puzzlequest.reduce_motion';

  static const bool enabled = true;
  static const double intensity = 0.6;
  static const bool reducedMotion = false;

  /// Normalise a stored/slider value: non-finite (NaN/Infinity from a
  /// corrupt preference) falls back to [intensity]; finite values
  /// clamp to 0..1.
  static double normalizeIntensity(double? value) {
    if (value == null || !value.isFinite) return intensity;
    return value.clamp(0.0, 1.0).toDouble();
  }
}
