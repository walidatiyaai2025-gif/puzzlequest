import '../../core/haptics_defaults.dart';
import 'settings_keys.dart';

/// Graphics quality tier chosen by the player. Drives the pure budgets in
/// `performance_policy.dart`; `low` also mirrors to the legacy
/// `puzzlequest.low_end_mode` bool for existing life-effects code.
enum PqGraphicsQuality {
  low('low'),
  medium('medium'),
  high('high');

  const PqGraphicsQuality(this.storageValue);
  final String storageValue;

  static PqGraphicsQuality fromStorage(String? value,
      {bool legacyLowEndMode = false}) {
    for (final quality in values) {
      if (quality.storageValue == value) return quality;
    }
    // First run after upgrade: honour the old low-end toggle.
    return legacyLowEndMode ? PqGraphicsQuality.low : PqGraphicsQuality.medium;
  }

  String labelAr() => switch (this) {
        PqGraphicsQuality.low => 'منخفضة',
        PqGraphicsQuality.medium => 'متوسطة',
        PqGraphicsQuality.high => 'عالية',
      };

  String labelEn() => switch (this) {
        PqGraphicsQuality.low => 'Low',
        PqGraphicsQuality.medium => 'Medium',
        PqGraphicsQuality.high => 'High',
      };
}

/// UI language. Persisted through the existing `puzzlequest.arabic` bool.
enum PqAppLanguage {
  arabic,
  english;

  bool get isArabic => this == PqAppLanguage.arabic;
}

/// Haptic strength bucket derived from the 0..1 intensity slider.
/// Worker-1 alignment: map [light] -> HapticFeedback.lightImpact /
/// selectionClick, [medium] -> mediumImpact, [strong] -> heavyImpact.
/// When `puzzlequest.haptics_enabled` is false, fire nothing at all.
enum PqHapticsTier {
  light,
  medium,
  strong;

  static PqHapticsTier fromIntensity(double intensity) {
    final value = clampUnit(intensity);
    if (value < 0.34) return PqHapticsTier.light;
    if (value < 0.67) return PqHapticsTier.medium;
    return PqHapticsTier.strong;
  }
}

double clampUnit(double value) =>
    value.isNaN ? 0 : value.clamp(0.0, 1.0).toDouble();

/// Font-scale bounds for the accessibility slider (multiplier on the
/// platform text scaler, applied by the integrator — see docs/27).
const double pqFontScaleMin = 0.85;
const double pqFontScaleMax = 1.6;

double clampFontScale(double value) => value.isNaN
    ? 1.0
    : value.clamp(pqFontScaleMin, pqFontScaleMax).toDouble();

/// Immutable snapshot of every player-facing setting. Presentation only:
/// nothing here may influence scoring, rewards or server state.
class PqSettingsState {
  const PqSettingsState({
    this.language = PqAppLanguage.arabic,
    this.musicEnabled = true,
    this.musicVolume = 0.7,
    this.soundEnabled = true,
    this.sfxVolume = 0.9,
    this.hapticsEnabled = PqHapticsDefaults.enabled,
    this.hapticsIntensity = PqHapticsDefaults.intensity,
    this.graphicsQuality = PqGraphicsQuality.medium,
    this.lifeEffectsEnabled = true,
    this.notificationsEnabled = true,
    this.guideEnabled = true,
    this.analyticsEnabled = true,
    this.fontScale = 1.0,
    this.colorblindMarkers = false,
    this.reducedMotion = PqHapticsDefaults.reducedMotion,
    this.highContrast = false,
  });

  final PqAppLanguage language;
  final bool musicEnabled;
  final double musicVolume;
  final bool soundEnabled;
  final double sfxVolume;
  final bool hapticsEnabled;
  final double hapticsIntensity;
  final PqGraphicsQuality graphicsQuality;
  final bool lifeEffectsEnabled;
  final bool notificationsEnabled;
  final bool guideEnabled;
  final bool analyticsEnabled;
  final double fontScale;
  final bool colorblindMarkers;
  final bool reducedMotion;
  final bool highContrast;

  bool get arabic => language.isArabic;
  PqHapticsTier get hapticsTier =>
      PqHapticsTier.fromIntensity(hapticsIntensity);

  /// Effective volumes after mute toggles (what the audio layer applies).
  double get effectiveMusicVolume => musicEnabled ? musicVolume : 0;
  double get effectiveSfxVolume => soundEnabled ? sfxVolume : 0;

  PqSettingsState copyWith({
    PqAppLanguage? language,
    bool? musicEnabled,
    double? musicVolume,
    bool? soundEnabled,
    double? sfxVolume,
    bool? hapticsEnabled,
    double? hapticsIntensity,
    PqGraphicsQuality? graphicsQuality,
    bool? lifeEffectsEnabled,
    bool? notificationsEnabled,
    bool? guideEnabled,
    bool? analyticsEnabled,
    double? fontScale,
    bool? colorblindMarkers,
    bool? reducedMotion,
    bool? highContrast,
  }) {
    return PqSettingsState(
      language: language ?? this.language,
      musicEnabled: musicEnabled ?? this.musicEnabled,
      musicVolume: clampUnit(musicVolume ?? this.musicVolume),
      soundEnabled: soundEnabled ?? this.soundEnabled,
      sfxVolume: clampUnit(sfxVolume ?? this.sfxVolume),
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      hapticsIntensity: clampUnit(hapticsIntensity ?? this.hapticsIntensity),
      graphicsQuality: graphicsQuality ?? this.graphicsQuality,
      lifeEffectsEnabled: lifeEffectsEnabled ?? this.lifeEffectsEnabled,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      guideEnabled: guideEnabled ?? this.guideEnabled,
      analyticsEnabled: analyticsEnabled ?? this.analyticsEnabled,
      fontScale: clampFontScale(fontScale ?? this.fontScale),
      colorblindMarkers: colorblindMarkers ?? this.colorblindMarkers,
      reducedMotion: reducedMotion ?? this.reducedMotion,
      highContrast: highContrast ?? this.highContrast,
    );
  }

  /// Reads a state from a key-value source (SharedPreferences in the app,
  /// a plain map in tests). Missing/corrupt values fall back to defaults,
  /// mirroring `Session.initialize`.
  factory PqSettingsState.fromValues({
    required bool? Function(String key) readBool,
    required double? Function(String key) readDouble,
    required String? Function(String key) readString,
  }) {
    const defaults = PqSettingsState();
    return PqSettingsState(
      language: (readBool(PqSettingsKeys.arabic) ?? true)
          ? PqAppLanguage.arabic
          : PqAppLanguage.english,
      musicEnabled: readBool(PqSettingsKeys.musicEnabled) ?? true,
      musicVolume: clampUnit(
          readDouble(PqSettingsKeys.musicVolume) ?? defaults.musicVolume),
      soundEnabled: readBool(PqSettingsKeys.soundEnabled) ?? true,
      sfxVolume:
          clampUnit(readDouble(PqSettingsKeys.sfxVolume) ?? defaults.sfxVolume),
      hapticsEnabled: readBool(PqSettingsKeys.hapticsEnabled) ?? true,
      hapticsIntensity: PqHapticsDefaults.normalizeIntensity(
          readDouble(PqSettingsKeys.hapticsIntensity)),
      graphicsQuality: PqGraphicsQuality.fromStorage(
        readString(PqSettingsKeys.graphicsQuality),
        legacyLowEndMode: readBool(PqSettingsKeys.lowEndMode) ?? false,
      ),
      lifeEffectsEnabled: readBool(PqSettingsKeys.lifeEffectsEnabled) ?? true,
      notificationsEnabled:
          readBool(PqSettingsKeys.notificationsEnabled) ?? true,
      guideEnabled: readBool(PqSettingsKeys.guideEnabled) ?? true,
      analyticsEnabled: readBool(PqSettingsKeys.analyticsEnabled) ?? true,
      fontScale:
          clampFontScale(readDouble(PqSettingsKeys.fontScale) ?? 1.0),
      colorblindMarkers: readBool(PqSettingsKeys.colorblindMarkers) ?? false,
      reducedMotion: readBool(PqSettingsKeys.reduceMotion) ?? false,
      highContrast: readBool(PqSettingsKeys.highContrast) ?? false,
    );
  }

  /// Flat key/value map for persistence. Includes the legacy mirrors
  /// (`arabic`, `low_end_mode`) so existing session code stays in sync.
  Map<String, Object> toValues() => {
        PqSettingsKeys.arabic: arabic,
        PqSettingsKeys.musicEnabled: musicEnabled,
        PqSettingsKeys.musicVolume: musicVolume,
        PqSettingsKeys.soundEnabled: soundEnabled,
        PqSettingsKeys.sfxVolume: sfxVolume,
        PqSettingsKeys.hapticsEnabled: hapticsEnabled,
        PqSettingsKeys.hapticsIntensity: hapticsIntensity,
        PqSettingsKeys.graphicsQuality: graphicsQuality.storageValue,
        PqSettingsKeys.lowEndMode: graphicsQuality == PqGraphicsQuality.low,
        PqSettingsKeys.lifeEffectsEnabled: lifeEffectsEnabled,
        PqSettingsKeys.notificationsEnabled: notificationsEnabled,
        PqSettingsKeys.guideEnabled: guideEnabled,
        PqSettingsKeys.analyticsEnabled: analyticsEnabled,
        PqSettingsKeys.fontScale: fontScale,
        PqSettingsKeys.colorblindMarkers: colorblindMarkers,
        PqSettingsKeys.reduceMotion: reducedMotion,
        PqSettingsKeys.highContrast: highContrast,
      };

  @override
  bool operator ==(Object other) =>
      other is PqSettingsState &&
      other.language == language &&
      other.musicEnabled == musicEnabled &&
      other.musicVolume == musicVolume &&
      other.soundEnabled == soundEnabled &&
      other.sfxVolume == sfxVolume &&
      other.hapticsEnabled == hapticsEnabled &&
      other.hapticsIntensity == hapticsIntensity &&
      other.graphicsQuality == graphicsQuality &&
      other.lifeEffectsEnabled == lifeEffectsEnabled &&
      other.notificationsEnabled == notificationsEnabled &&
      other.guideEnabled == guideEnabled &&
      other.analyticsEnabled == analyticsEnabled &&
      other.fontScale == fontScale &&
      other.colorblindMarkers == colorblindMarkers &&
      other.reducedMotion == reducedMotion &&
      other.highContrast == highContrast;

  @override
  int get hashCode => Object.hashAll([
        language,
        musicEnabled,
        musicVolume,
        soundEnabled,
        sfxVolume,
        hapticsEnabled,
        hapticsIntensity,
        graphicsQuality,
        lifeEffectsEnabled,
        notificationsEnabled,
        guideEnabled,
        analyticsEnabled,
        fontScale,
        colorblindMarkers,
        reducedMotion,
        highContrast,
      ]);
}
