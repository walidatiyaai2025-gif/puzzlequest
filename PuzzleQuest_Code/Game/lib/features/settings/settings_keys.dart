import '../../core/haptics_defaults.dart';

/// Canonical SharedPreferences keys for every player-facing setting.
///
/// Keys marked "existing" are already read/written by
/// `lib/core/session.dart` (and `push_service.dart`); this feature reuses
/// them verbatim so the redesigned settings screen and the legacy session
/// never disagree. Keys marked "new (mega)" are introduced by this wave.
///
/// Worker-1 alignment (haptics): the toggle key is the EXISTING
/// [hapticsEnabled] (`puzzlequest.haptics_enabled`, bool, default true).
/// The intensity key is NEW: [hapticsIntensity]
/// (`puzzlequest.haptics_intensity`, double 0.0..1.0, default 0.6).
/// Gameplay haptic call sites should read both: skip feedback entirely
/// when the toggle is false, otherwise pick light/medium/heavy impact
/// from the intensity via `PqHapticsTier.fromIntensity` in
/// `settings_state.dart`.
abstract final class PqSettingsKeys {
  // --- Existing keys (session.dart) — do not rename. ---
  static const String arabic = 'puzzlequest.arabic'; // bool, default true
  static const String reduceMotion =
      'puzzlequest.reduce_motion'; // bool, default false
  static const String soundEnabled =
      'puzzlequest.sound_enabled'; // bool (SFX mute), default true
  static const String musicEnabled =
      'puzzlequest.music_enabled'; // bool, default true
  static const String musicVolume =
      'puzzlequest.music_volume'; // double 0..1, default 0.7
  static const String sfxVolume =
      'puzzlequest.sfx_volume'; // double 0..1, default 0.9
  static const String hapticsEnabled =
      PqHapticsDefaults.enabledKey; // bool, default true
  static const String lifeEffectsEnabled =
      'puzzlequest.life_effects_enabled'; // bool, default true
  static const String lowEndMode =
      'puzzlequest.low_end_mode'; // bool, default false (legacy graphics)
  static const String guideEnabled =
      'puzzlequest.guide_enabled'; // bool, default true
  static const String analyticsEnabled =
      'puzzlequest.analytics_enabled'; // bool, default true

  // --- New keys (mega wave 10). ---
  /// double 0.0..1.0, default 0.6 (PqHapticsDefaults.intensity,
  /// the single source shared with HapticsService).
  static const String hapticsIntensity = PqHapticsDefaults.intensityKey;

  /// String: 'low' | 'medium' | 'high', default 'medium'. Mirrored to the
  /// legacy [lowEndMode] bool (low => true, otherwise false) on write.
  static const String graphicsQuality = 'puzzlequest.graphics_quality';

  /// double 0.85..1.6, default 1.0.
  static const String fontScale = 'puzzlequest.font_scale';

  /// bool, default false. Shape markers on pieces for color-vision support.
  static const String colorblindMarkers = 'puzzlequest.colorblind_markers';

  /// bool, default false.
  static const String highContrast = 'puzzlequest.high_contrast';

  /// bool, default true. Player preference only; the OS permission state
  /// stays owned by push_service.dart.
  static const String notificationsEnabled =
      'puzzlequest.notifications_enabled';

  /// Every key this feature owns (used by "reset to defaults" and tests).
  static const List<String> all = [
    arabic,
    reduceMotion,
    soundEnabled,
    musicEnabled,
    musicVolume,
    sfxVolume,
    hapticsEnabled,
    hapticsIntensity,
    lifeEffectsEnabled,
    lowEndMode,
    guideEnabled,
    analyticsEnabled,
    graphicsQuality,
    fontScale,
    colorblindMarkers,
    highContrast,
    notificationsEnabled,
  ];
}
