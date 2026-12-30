/// Pure data models for the profile / achievements / collection feature.
///
/// This file is intentionally free of Flutter imports so the state logic can
/// be unit-tested without a widget tree. All values are supplied by the
/// caller (ultimately the server): this feature never grants coins, hints,
/// unlocks or rewards by itself — claiming is a callback only.
library;

/// Rarity tier shared by achievements, stickers and frames.
enum BadgeRarity { common, rare, epic, legendary }

extension BadgeRarityLabel on BadgeRarity {
  /// Arabic display label.
  String get arabicLabel => switch (this) {
        BadgeRarity.common => 'عادي',
        BadgeRarity.rare => 'نادر',
        BadgeRarity.epic => 'ملحمي',
        BadgeRarity.legendary => 'أسطوري',
      };

  /// Sort weight, higher is rarer.
  int get weight => index;
}

/// Lifecycle of one achievement as derived from server-supplied progress.
enum AchievementState {
  /// No progress yet.
  locked,

  /// Some progress, target not reached.
  inProgress,

  /// Target reached, reward not yet claimed on the server.
  claimReady,

  /// Reward already claimed (server-confirmed).
  claimed,
}

/// Icon vocabulary for achievements/stickers. Mapped to Material icons in
/// `profile_theme.dart` so the models stay Flutter-free.
enum ProfileGlyph {
  star,
  trophy,
  flame,
  bolt,
  target,
  puzzle,
  crown,
  gem,
  moon,
  sun,
  tree,
  castle,
  balloon,
  snow,
  leaf,
  rocket,
  heart,
  medal,
  compass,
  key,
}

/// One achievement (badge) with server-supplied progress.
class ProfileAchievement {
  const ProfileAchievement({
    required this.id,
    required this.title,
    required this.description,
    required this.glyph,
    required this.rarity,
    required this.progress,
    required this.target,
    this.claimed = false,
    this.rewardLabel,
    this.unlockedAtLabel,
  });

  final String id;
  final String title;
  final String description;
  final ProfileGlyph glyph;
  final BadgeRarity rarity;

  /// Current progress units (server-authoritative, may exceed [target]).
  final int progress;

  /// Units required to unlock. Values below 1 are treated as 1.
  final int target;

  /// True only when the server has confirmed the reward was claimed.
  final bool claimed;

  /// Human-readable reward, e.g. «٥٠ عملة». Display only — never granted here.
  final String? rewardLabel;

  /// Pre-formatted unlock date label supplied by the caller, if any.
  final String? unlockedAtLabel;

  int get safeTarget => target < 1 ? 1 : target;

  /// Progress clamped to `0..1` for bars/rings.
  double get fraction {
    final value = progress / safeTarget;
    if (value.isNaN || value < 0) return 0;
    return value > 1 ? 1 : value;
  }

  bool get isComplete => progress >= safeTarget;

  AchievementState get state {
    if (claimed) return AchievementState.claimed;
    if (isComplete) return AchievementState.claimReady;
    if (progress > 0) return AchievementState.inProgress;
    return AchievementState.locked;
  }

  /// Progress text such as «7 / 10», capped at the target for display.
  String get progressLabel {
    final shown = progress < 0 ? 0 : (progress > safeTarget ? safeTarget : progress);
    return '$shown / $safeTarget';
  }

  ProfileAchievement copyWith({int? progress, bool? claimed}) {
    return ProfileAchievement(
      id: id,
      title: title,
      description: description,
      glyph: glyph,
      rarity: rarity,
      progress: progress ?? this.progress,
      target: target,
      claimed: claimed ?? this.claimed,
      rewardLabel: rewardLabel,
      unlockedAtLabel: unlockedAtLabel,
    );
  }
}

/// Aggregate player statistics shown on the dashboard and the share card.
class PlayerStats {
  const PlayerStats({
    this.puzzlesSolved = 0,
    this.totalStars = 0,
    this.bestTime = Duration.zero,
    this.streakDays = 0,
    this.accuracy = 0,
    this.perfectSolves = 0,
  });

  final int puzzlesSolved;
  final int totalStars;

  /// Fastest single-puzzle completion; [Duration.zero] means "no record yet".
  final Duration bestTime;

  /// Consecutive daily-play streak, in days.
  final int streakDays;

  /// Placement accuracy in `0..1` (clamped when displayed).
  final double accuracy;

  /// Puzzles finished with a perfect (3-star, no-mistake) result.
  final int perfectSolves;

  double get accuracyFraction {
    if (accuracy.isNaN || accuracy < 0) return 0;
    return accuracy > 1 ? 1 : accuracy;
  }

  int get accuracyPercent => (accuracyFraction * 100).round();

  bool get hasBestTime => bestTime > Duration.zero;
}

/// One collectible sticker inside a world album page.
class CollectionSticker {
  const CollectionSticker({
    required this.id,
    required this.name,
    required this.glyph,
    required this.rarity,
    this.unlocked = false,
    this.copies = 0,
    this.hint,
  });

  final String id;
  final String name;
  final ProfileGlyph glyph;
  final BadgeRarity rarity;

  /// Server-confirmed ownership. Locked stickers render as silhouettes.
  final bool unlocked;

  /// Number of copies owned (duplicates), shown as a «×N» chip when > 1.
  final int copies;

  /// How to earn it, shown in the detail sheet for locked stickers.
  final String? hint;
}

/// One world page of the collection album.
class CollectionWorldPage {
  const CollectionWorldPage({
    required this.worldId,
    required this.worldName,
    required this.stickers,
    this.accentSeed = 0,
  });

  final String worldId;
  final String worldName;
  final List<CollectionSticker> stickers;

  /// Caller-supplied hue seed so each world page can tint its backdrop
  /// without this model depending on Flutter's [Color].
  final int accentSeed;

  int get unlockedCount => stickers.where((s) => s.unlocked).length;

  double get completion =>
      stickers.isEmpty ? 0 : unlockedCount / stickers.length;

  bool get isComplete => stickers.isNotEmpty && unlockedCount == stickers.length;
}

/// Selectable avatar frame styles, drawn entirely in code (no assets).
enum AvatarFrameStyle { none, classicGold, royalCrown, laurel, neonGlow, rainbow }

/// One frame option in the picker. Unlock state is server-supplied.
class AvatarFrameOption {
  const AvatarFrameOption({
    required this.style,
    required this.name,
    this.unlocked = true,
    this.unlockHint,
    this.rarity = BadgeRarity.common,
  });

  final AvatarFrameStyle style;
  final String name;
  final bool unlocked;

  /// Shown under locked frames, e.g. «يُفتح عند المستوى ١٠».
  final String? unlockHint;
  final BadgeRarity rarity;
}

/// Everything the profile screen needs, supplied by the host app.
class ProfileData {
  const ProfileData({
    required this.displayName,
    this.title = 'مستكشف الألغاز',
    this.level = 1,
    this.levelProgress = 0,
    this.avatarInitials,
    this.selectedFrame = AvatarFrameStyle.classicGold,
    this.frames = defaultFrames,
    this.stats = const PlayerStats(),
    this.achievements = const [],
    this.collectionPages = const [],
  });

  final String displayName;

  /// Equipped player title shown under the name.
  final String title;
  final int level;

  /// Progress toward the next level, `0..1` (clamped when drawn).
  final double levelProgress;

  /// Fallback initials when no avatar image is provided.
  final String? avatarInitials;
  final AvatarFrameStyle selectedFrame;
  final List<AvatarFrameOption> frames;
  final PlayerStats stats;
  final List<ProfileAchievement> achievements;
  final List<CollectionWorldPage> collectionPages;

  double get levelFraction {
    if (levelProgress.isNaN || levelProgress < 0) return 0;
    return levelProgress > 1 ? 1 : levelProgress;
  }

  String get initials {
    final provided = avatarInitials?.trim() ?? '';
    if (provided.isNotEmpty) return provided;
    final name = displayName.trim();
    if (name.isEmpty) return '؟';
    return name.charactersFirst;
  }

  int get claimReadyCount =>
      achievements.where((a) => a.state == AchievementState.claimReady).length;

  int get unlockedAchievementCount => achievements
      .where((a) =>
          a.state == AchievementState.claimReady ||
          a.state == AchievementState.claimed)
      .length;

  int get totalStickers =>
      collectionPages.fold(0, (sum, page) => sum + page.stickers.length);

  int get unlockedStickers =>
      collectionPages.fold(0, (sum, page) => sum + page.unlockedCount);

  /// Default frame catalogue. The host app overrides unlock states.
  static const List<AvatarFrameOption> defaultFrames = [
    AvatarFrameOption(style: AvatarFrameStyle.none, name: 'بدون إطار'),
    AvatarFrameOption(
      style: AvatarFrameStyle.classicGold,
      name: 'الذهبي الكلاسيكي',
      rarity: BadgeRarity.rare,
    ),
    AvatarFrameOption(
      style: AvatarFrameStyle.laurel,
      name: 'إكليل الغار',
      rarity: BadgeRarity.rare,
    ),
    AvatarFrameOption(
      style: AvatarFrameStyle.neonGlow,
      name: 'توهّج نيون',
      rarity: BadgeRarity.epic,
    ),
    AvatarFrameOption(
      style: AvatarFrameStyle.royalCrown,
      name: 'التاج الملكي',
      rarity: BadgeRarity.legendary,
    ),
    AvatarFrameOption(
      style: AvatarFrameStyle.rainbow,
      name: 'قوس قزح',
      rarity: BadgeRarity.epic,
    ),
  ];

  /// Rich sample data for previews/tests. Not real player data.
  factory ProfileData.sample() {
    return const ProfileData(
      displayName: 'بطل الألغاز',
      title: 'سيد الوادي الأخضر',
      level: 12,
      levelProgress: 0.65,
      stats: PlayerStats(
        puzzlesSolved: 148,
        totalStars: 402,
        bestTime: Duration(minutes: 1, seconds: 37),
        streakDays: 9,
        accuracy: 0.87,
        perfectSolves: 36,
      ),
      achievements: [
        ProfileAchievement(
          id: 'first_steps',
          title: 'الخطوات الأولى',
          description: 'أكمل أول لغز لك',
          glyph: ProfileGlyph.puzzle,
          rarity: BadgeRarity.common,
          progress: 1,
          target: 1,
          claimed: true,
          rewardLabel: '٢٠ عملة',
        ),
        ProfileAchievement(
          id: 'star_collector',
          title: 'جامع النجوم',
          description: 'اجمع ٤٠٠ نجمة',
          glyph: ProfileGlyph.star,
          rarity: BadgeRarity.epic,
          progress: 402,
          target: 400,
          rewardLabel: '١٥٠ عملة',
        ),
        ProfileAchievement(
          id: 'on_fire',
          title: 'على نار',
          description: 'العب ١٤ يومًا متتاليًا',
          glyph: ProfileGlyph.flame,
          rarity: BadgeRarity.rare,
          progress: 9,
          target: 14,
          rewardLabel: 'تلميحان',
        ),
        ProfileAchievement(
          id: 'speed_demon',
          title: 'برق السرعة',
          description: 'أنهِ لغزًا في أقل من دقيقة',
          glyph: ProfileGlyph.bolt,
          rarity: BadgeRarity.legendary,
          progress: 0,
          target: 1,
          rewardLabel: 'إطار التاج الملكي',
        ),
      ],
      collectionPages: [
        CollectionWorldPage(
          worldId: 'green_valley',
          worldName: 'الوادي الأخضر',
          accentSeed: 120,
          stickers: [
            CollectionSticker(
              id: 'valley_tree',
              name: 'شجرة الوادي',
              glyph: ProfileGlyph.tree,
              rarity: BadgeRarity.common,
              unlocked: true,
              copies: 3,
            ),
            CollectionSticker(
              id: 'valley_sun',
              name: 'شمس الصباح',
              glyph: ProfileGlyph.sun,
              rarity: BadgeRarity.rare,
              unlocked: true,
            ),
            CollectionSticker(
              id: 'valley_castle',
              name: 'قلعة التلال',
              glyph: ProfileGlyph.castle,
              rarity: BadgeRarity.legendary,
              hint: 'أكمل كل مستويات الوادي الأخضر بثلاث نجوم',
            ),
          ],
        ),
        CollectionWorldPage(
          worldId: 'sky_islands',
          worldName: 'جزر السماء',
          accentSeed: 210,
          stickers: [
            CollectionSticker(
              id: 'sky_balloon',
              name: 'منطاد الغيوم',
              glyph: ProfileGlyph.balloon,
              rarity: BadgeRarity.rare,
              unlocked: true,
            ),
            CollectionSticker(
              id: 'sky_moon',
              name: 'قمر الجزر',
              glyph: ProfileGlyph.moon,
              rarity: BadgeRarity.epic,
              hint: 'العب تحدي الليل في جزر السماء',
            ),
          ],
        ),
      ],
    );
  }
}

extension on String {
  /// First grapheme-ish character (safe for Arabic combining marks in the
  /// common case; hosts may pass explicit initials for full control).
  String get charactersFirst {
    final runes = this.runes;
    if (runes.isEmpty) return '؟';
    return String.fromCharCode(runes.first);
  }
}

/// Formats a duration as `m:ss` (or `h:mm:ss` past an hour).
/// Zero/negative durations render as an em dash placeholder.
String formatProfileDuration(Duration value) {
  if (value <= Duration.zero) return '—';
  final totalSeconds = value.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final mm = minutes.toString().padLeft(2, '0');
    return '$hours:$mm:$ss';
  }
  return '$minutes:$ss';
}

/// Groups thousands with a thin separator for counters, e.g. `12,480`.
String formatProfileCount(int value) {
  final negative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return negative ? '-$buffer' : buffer.toString();
}
