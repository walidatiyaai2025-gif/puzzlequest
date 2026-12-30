/// Accessibility + AR/EN direction policy for PuzzleQuest.
///
/// Pure Dart on purpose (no Flutter import): every decision here is
/// unit-testable without a widget tree, and nothing in this file can
/// influence scoring, rewards, hints, unlocks or any server-authoritative
/// state. It only decides how the client *presents* the same game:
/// piece size/count caps, non-colour cues, motion, text scaling and
/// start/end (RTL-aware) layout signs.
///
/// Wiring (owned by session/screens/gameplay, not this file):
/// * persist [AccessibilityPreferences.toJson] under
///   [AccessibilityPreferences.prefsKey] in SharedPreferences and expose it
///   from `PuzzleSession` next to `reduceMotion`/`arabic`;
/// * feed `MediaQuery.disableAnimationsOf(context)` and
///   `MediaQuery.textScalerOf(context).scale(1)` into
///   [resolveAccessibility] and apply the result via `MediaQuery.copyWith`
///   (`textScaler: TextScaler.linear(effective.textScale)`,
///   `disableAnimations: effective.reduceMotion`);
/// * wrap the app in `Directionality(textDirection: language.isRtl ?
///   TextDirection.rtl : TextDirection.ltr)` and use start/end alignment
///   (never physical left/right) for anything [mirrorsInRtl] covers;
/// * cap the offered piece count with [recommendedPieceCount], scale tray
///   pieces/snap tolerance with [trayPieceScale]/[snapToleranceMultiplier],
///   and paint state cues from [cueFor] (shape + pattern + label), never
///   colour alone.
library;

/// Supported UI languages. Arabic is the game's primary language and is
/// right-to-left; English mirrors to left-to-right.
enum PqLanguage { ar, en }

extension PqLanguageDirection on PqLanguage {
  bool get isRtl => this == PqLanguage.ar;

  /// `'rtl'` / `'ltr'` — for contracts, analytics and web-style direction.
  String get directionName => isRtl ? 'rtl' : 'ltr';

  /// BCP-47-ish tag for `Locale(...)` wiring.
  String get localeTag => this == PqLanguage.ar ? 'ar' : 'en';

  /// Pick copy by language. Call sites keep both strings side by side,
  /// matching the existing `session.tr(ar, en)` convention.
  String tr(String ar, String en) => this == PqLanguage.ar ? ar : en;

  /// Horizontal sign for "towards the end side": +1 in LTR, -1 in RTL.
  /// Multiply directional offsets (slide-in, marquee, progress sheen) by
  /// this instead of hard-coding a physical direction.
  double get endSign => isRtl ? -1.0 : 1.0;
}

/// Parse a stored/session language value tolerantly; unknown values fall
/// back to Arabic (the primary language), never to a broken state.
PqLanguage pqLanguageFrom(Object? raw, {bool? arabic}) {
  if (arabic != null) return arabic ? PqLanguage.ar : PqLanguage.en;
  final value = '${raw ?? ''}'.trim().toLowerCase();
  if (value.startsWith('en')) return PqLanguage.en;
  return PqLanguage.ar;
}

/// Whether an icon/affordance flips horizontally in RTL. Directional
/// glyphs (forward/back arrows, "next" chevrons, undo/redo) mirror;
/// symmetric or time/media glyphs (play, clock, check, star) do not.
bool mirrorsInRtl(String iconName) => const {
      'arrow_forward',
      'arrow_back',
      'chevron_next',
      'chevron_previous',
      'undo',
      'redo',
      'send',
      'reply',
      'trending',
    }.contains(iconName);

/// Colour-vision support. [none] still gets shape/pattern cues for game
/// state (see [cueFor]); the other modes additionally swap the state
/// palette to hues that stay separable for that vision type.
enum ColorVisionMode { none, protanopia, deuteranopia, tritanopia, monochrome }

/// How big pieces should feel. This caps the *offered* piece count and
/// enlarges tray pieces, touch targets and snap tolerance; it never
/// changes a level's server-side identity, stars or rewards. A player who
/// explicitly picks a denser board still can — see
/// [recommendedPieceCount]'s `explicitChoice` escape hatch.
enum PieceSizePreference { standard, large, extraLarge }

/// Game states that must never be communicated by colour alone.
enum PqStateCue { correct, wrong, hint, selected, locked, complete }

/// A non-colour cue: shape + pattern + localised label, plus the ARGB
/// colour to paint it with for the active [ColorVisionMode].
class AccessibilityCue {
  const AccessibilityCue({
    required this.shape,
    required this.pattern,
    required this.argb,
    required this.labelAr,
    required this.labelEn,
  });

  /// 'check' | 'cross' | 'bulb' | 'ring' | 'lock' | 'star'
  final String shape;

  /// 'solid' | 'stripes' | 'dots' | 'outline' | 'crosshatch'
  final String pattern;

  /// 0xAARRGGBB, separable from the other cues in the same mode.
  final int argb;
  final String labelAr;
  final String labelEn;

  String label(PqLanguage language) => language.tr(labelAr, labelEn);
}

/// Cue for [state] under [mode]. Shapes/patterns/labels are identical in
/// every mode (muscle memory survives a settings change); only the hue
/// changes, and correct/wrong never rely on a red-vs-green distinction.
AccessibilityCue cueFor(PqStateCue state, ColorVisionMode mode) {
  final (shape, pattern, ar, en) = switch (state) {
    PqStateCue.correct => ('check', 'solid', 'قطعة صحيحة', 'Correct piece'),
    PqStateCue.wrong => ('cross', 'stripes', 'مش مكانها', 'Not its place'),
    PqStateCue.hint => ('bulb', 'dots', 'تلميح', 'Hint'),
    PqStateCue.selected => ('ring', 'outline', 'محددة', 'Selected'),
    PqStateCue.locked => ('lock', 'crosshatch', 'مقفولة', 'Locked'),
    PqStateCue.complete => ('star', 'solid', 'اكتملت', 'Complete'),
  };
  // Palettes avoid red/green pairs: blue-vs-orange is the safe axis for
  // protan/deutan vision, teal-vs-magenta for tritan, and luminance steps
  // for monochrome. Values are presentation only.
  final argb = switch ((mode, state)) {
    (ColorVisionMode.protanopia || ColorVisionMode.deuteranopia, PqStateCue.correct) =>
      0xFF0072B2, // blue
    (ColorVisionMode.protanopia || ColorVisionMode.deuteranopia, PqStateCue.wrong) =>
      0xFFD55E00, // vermillion/orange
    (ColorVisionMode.protanopia || ColorVisionMode.deuteranopia, PqStateCue.hint) =>
      0xFFF0E442, // yellow
    (ColorVisionMode.tritanopia, PqStateCue.correct) => 0xFF009E73, // teal-green
    (ColorVisionMode.tritanopia, PqStateCue.wrong) => 0xFFCC79A7, // magenta-pink
    (ColorVisionMode.tritanopia, PqStateCue.hint) => 0xFFE69F00, // amber
    (ColorVisionMode.monochrome, PqStateCue.correct) => 0xFF1A1A1A,
    (ColorVisionMode.monochrome, PqStateCue.wrong) => 0xFF8A8A8A,
    (ColorVisionMode.monochrome, PqStateCue.hint) => 0xFF4D4D4D,
    (_, PqStateCue.correct) => 0xFF1E9E57,
    (_, PqStateCue.wrong) => 0xFFD64545,
    (_, PqStateCue.hint) => 0xFFF2B705,
    (_, PqStateCue.selected) => 0xFF3E7CB1,
    (_, PqStateCue.locked) => 0xFF6B7280,
    (_, PqStateCue.complete) => 0xFFF5A623,
  };
  return AccessibilityCue(
    shape: shape,
    pattern: pattern,
    argb: argb,
    labelAr: ar,
    labelEn: en,
  );
}

/// Stored player preferences. All fields have safe defaults so a fresh
/// install (or corrupt storage) behaves exactly like today, except that
/// system reduced-motion / text scale are honoured via
/// [resolveAccessibility].
class AccessibilityPreferences {
  const AccessibilityPreferences({
    this.language = PqLanguage.ar,
    this.pieceSize = PieceSizePreference.standard,
    this.colorVision = ColorVisionMode.none,
    this.reduceMotion = false,
    this.highContrast = false,
    this.patternCues = true,
    this.textScale = 1.0,
  });

  final PqLanguage language;
  final PieceSizePreference pieceSize;
  final ColorVisionMode colorVision;

  /// In-app toggle. The OS disable-animations setting is OR-ed in by
  /// [resolveAccessibility]; neither can be overridden by the other.
  final bool reduceMotion;
  final bool highContrast;

  /// Shape/pattern overlays on pieces and board guides. On by default:
  /// colour alone is never the only signal.
  final bool patternCues;

  /// Player multiplier (0.9–1.5), combined with the OS text scale and
  /// clamped in [resolveAccessibility] so layouts cannot explode.
  final double textScale;

  static const String prefsKey = 'puzzlequest.accessibility.v1';
  static const double minTextScale = 0.85;
  static const double maxTextScale = 2.0;
  static const double minUserTextScale = 0.9;
  static const double maxUserTextScale = 1.5;

  bool get largePieces => pieceSize != PieceSizePreference.standard;

  AccessibilityPreferences copyWith({
    PqLanguage? language,
    PieceSizePreference? pieceSize,
    ColorVisionMode? colorVision,
    bool? reduceMotion,
    bool? highContrast,
    bool? patternCues,
    double? textScale,
  }) =>
      AccessibilityPreferences(
        language: language ?? this.language,
        pieceSize: pieceSize ?? this.pieceSize,
        colorVision: colorVision ?? this.colorVision,
        reduceMotion: reduceMotion ?? this.reduceMotion,
        highContrast: highContrast ?? this.highContrast,
        patternCues: patternCues ?? this.patternCues,
        textScale: clampUserTextScale(textScale ?? this.textScale),
      );

  Map<String, dynamic> toJson() => {
        'v': 1,
        'language': language.name,
        'piece_size': pieceSize.name,
        'color_vision': colorVision.name,
        'reduce_motion': reduceMotion,
        'high_contrast': highContrast,
        'pattern_cues': patternCues,
        'text_scale': clampUserTextScale(textScale),
      };

  /// Tolerant decode: unknown enum names / wrong types fall back to the
  /// safe default for that field instead of discarding every setting.
  factory AccessibilityPreferences.fromJson(Map<String, dynamic> json) {
    T pick<T extends Enum>(List<T> values, Object? raw, T fallback) {
      for (final value in values) {
        if (value.name == raw) return value;
      }
      return fallback;
    }

    final rawScale = json['text_scale'];
    return AccessibilityPreferences(
      language: pqLanguageFrom(json['language']),
      pieceSize: pick(PieceSizePreference.values, json['piece_size'],
          PieceSizePreference.standard),
      colorVision:
          pick(ColorVisionMode.values, json['color_vision'], ColorVisionMode.none),
      reduceMotion: json['reduce_motion'] == true,
      highContrast: json['high_contrast'] == true,
      patternCues: json['pattern_cues'] != false,
      textScale: clampUserTextScale(rawScale is num ? rawScale.toDouble() : 1.0),
    );
  }
}

double clampUserTextScale(double value) {
  if (!value.isFinite) return 1.0;
  return value
      .clamp(AccessibilityPreferences.minUserTextScale,
          AccessibilityPreferences.maxUserTextScale)
      .toDouble();
}

/// Effective, ready-to-apply accessibility values for one frame/session.
class ResolvedAccessibility {
  const ResolvedAccessibility({
    required this.preferences,
    required this.reduceMotion,
    required this.textScale,
  });

  final AccessibilityPreferences preferences;

  /// In-app toggle OR OS disable-animations. Accessibility wins over any
  /// decorative-motion quality setting (mirrors `life_motion_policy`).
  final bool reduceMotion;

  /// OS scale × player multiplier, clamped to
  /// [AccessibilityPreferences.minTextScale]–[maxTextScale].
  final double textScale;

  PqLanguage get language => preferences.language;
  bool get isRtl => language.isRtl;

  /// Animation duration to actually run: zero under reduced motion so
  /// widgets settle instantly instead of merely animating faster.
  Duration animationDuration(Duration normal) =>
      reduceMotion ? Duration.zero : normal;

  /// Decorative parallax/tilt/marquee motion is allowed only when motion
  /// is not reduced.
  bool get allowDecorativeMotion => !reduceMotion;

  /// Line-height grows slightly with text scale so Arabic diacritics and
  /// tall glyphs are not clipped at large scales.
  double get lineHeightMultiplier =>
      textScale <= 1.0 ? 1.25 : (1.25 + (textScale - 1.0) * 0.2).clamp(1.25, 1.45).toDouble();
}

/// Combine stored preferences with OS settings. Pure: same inputs, same
/// answer, so it can run in `build` or in a unit test identically.
ResolvedAccessibility resolveAccessibility({
  AccessibilityPreferences preferences = const AccessibilityPreferences(),
  bool systemDisableAnimations = false,
  double systemTextScale = 1.0,
}) {
  final system = systemTextScale.isFinite && systemTextScale > 0
      ? systemTextScale
      : 1.0;
  final combined = (system * clampUserTextScale(preferences.textScale))
      .clamp(AccessibilityPreferences.minTextScale,
          AccessibilityPreferences.maxTextScale)
      .toDouble();
  return ResolvedAccessibility(
    preferences: preferences,
    reduceMotion: preferences.reduceMotion || systemDisableAnimations,
    textScale: combined,
  );
}

/// Largest board the preference *recommends*. Existing boards are
/// 16/36/64/100 pieces; large caps the default offer at 36 and
/// extra-large at 16 so pieces stay grabbable.
int maxRecommendedPieces(PieceSizePreference size) => switch (size) {
      PieceSizePreference.standard => 100,
      PieceSizePreference.large => 36,
      PieceSizePreference.extraLarge => 16,
    };

/// Piece count to offer for a level that supports [requested] pieces.
/// Snaps down to a supported board size (16/36/64/100) at or below the
/// preference cap. [explicitChoice] (the player tapped a denser board
/// themselves) is honoured verbatim — accessibility defaults must not
/// become a lock-out.
int recommendedPieceCount(
  int requested,
  PieceSizePreference size, {
  bool explicitChoice = false,
}) {
  const supported = [16, 36, 64, 100];
  if (requested <= 0) return 16;
  if (explicitChoice) return requested;
  final cap = maxRecommendedPieces(size);
  final target = requested < cap ? requested : cap;
  var best = supported.first;
  for (final option in supported) {
    if (option <= target) best = option;
  }
  return best;
}

/// Tray piece render scale and snap forgiveness grow with piece size so
/// large-piece mode is genuinely easier to aim, not just fewer pieces.
double trayPieceScale(PieceSizePreference size) => switch (size) {
      PieceSizePreference.standard => 1.0,
      PieceSizePreference.large => 1.25,
      PieceSizePreference.extraLarge => 1.5,
    };

double snapToleranceMultiplier(PieceSizePreference size) => switch (size) {
      PieceSizePreference.standard => 1.0,
      PieceSizePreference.large => 1.35,
      PieceSizePreference.extraLarge => 1.6,
    };

/// Minimum touch target in dp. 48 is the platform floor; large modes go
/// above it instead of relying on pixel-perfect taps.
double minTouchTargetDp(PieceSizePreference size) => switch (size) {
      PieceSizePreference.standard => 48,
      PieceSizePreference.large => 56,
      PieceSizePreference.extraLarge => 64,
    };

/// Screen-reader label for a piece, in the player's language, stating
/// position/state in words (never colour or icon alone).
String pieceSemanticsLabel({
  required PqLanguage language,
  required int index,
  required int total,
  required bool placed,
}) {
  final safeTotal = total < 1 ? 1 : total;
  final safeIndex = index.clamp(0, safeTotal - 1).toInt() + 1;
  return language.tr(
    'قطعة $safeIndex من $safeTotal، ${placed ? 'محطوطة في مكانها' : 'لسه ما اتحطتش'}',
    'Piece $safeIndex of $safeTotal, ${placed ? 'placed' : 'not placed yet'}',
  );
}

/// Settings-row copy (AR/EN) for the accessibility section, so screens do
/// not invent divergent wording. Keys are stable for contracts/tests.
const Map<String, ({String ar, String en})> accessibilityCopy = {
  'title': (ar: 'إمكانية الوصول', en: 'Accessibility'),
  'large_pieces': (ar: 'قطع كبيرة', en: 'Large pieces'),
  'extra_large_pieces': (ar: 'قطع كبيرة جدًا', en: 'Extra-large pieces'),
  'color_vision': (ar: 'دعم عمى الألوان', en: 'Colour-vision support'),
  'reduce_motion': (ar: 'تقليل الحركة', en: 'Reduce motion'),
  'text_size': (ar: 'حجم النص', en: 'Text size'),
  'high_contrast': (ar: 'تباين عالٍ', en: 'High contrast'),
  'pattern_cues': (ar: 'علامات بالشكل والنقشة', en: 'Shape & pattern cues'),
  'language': (ar: 'اللغة', en: 'Language'),
};
