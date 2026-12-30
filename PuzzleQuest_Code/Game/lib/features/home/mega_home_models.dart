import 'package:flutter/material.dart';

/// Data contracts for MegaHomeScreen (see mega_home_screen.dart).
///
/// Everything here is a plain immutable value object supplied by the
/// integrator from real session/server state. The home screen never grants
/// currency, XP, or rewards itself — it only renders what it is given and
/// reports taps through callbacks.

/// One world/village shown in the hero carousel.
@immutable
class MegaHomeWorld {
  const MegaHomeWorld({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.completedLevels = 0,
    this.totalLevels = 0,
    this.locked = false,
    this.lockHint,
    this.gradient = const [Color(0xFF2E7D5B), Color(0xFF7BC96F)],
    this.icon = Icons.landscape_rounded,
  });

  final String id;
  final String title;
  final String subtitle;
  final int completedLevels;
  final int totalLevels;
  final bool locked;

  /// Arabic hint shown on a locked card, e.g. «أكمل الوادي الأخضر أولاً».
  final String? lockHint;

  /// Code-drawn card art: a two-stop gradient plus a large soft icon.
  /// Original art only — no image assets are required.
  final List<Color> gradient;
  final IconData icon;

  /// 0..1 completion, safe for empty/unknown totals.
  double get progress {
    if (totalLevels <= 0) return 0;
    return (completedLevels / totalLevels).clamp(0.0, 1.0).toDouble();
  }

  int get progressPercent => (progress * 100).round();

  /// Preview-only sample worlds for design review/tests. Integrators must
  /// pass real worlds; these grant nothing and unlock nothing.
  static const List<MegaHomeWorld> previewWorlds = [
    MegaHomeWorld(
      id: 'green_valley',
      title: 'الوادي الأخضر',
      subtitle: 'بداية المغامرة',
      completedLevels: 12,
      totalLevels: 40,
      gradient: [Color(0xFF1F6F4A), Color(0xFF8ED081)],
      icon: Icons.park_rounded,
    ),
    MegaHomeWorld(
      id: 'snow_land',
      title: 'أرض الثلج',
      subtitle: 'قمم بيضاء هادئة',
      completedLevels: 3,
      totalLevels: 40,
      gradient: [Color(0xFF2B5EA7), Color(0xFFBFE3FF)],
      icon: Icons.ac_unit_rounded,
    ),
    MegaHomeWorld(
      id: 'desert_ruins',
      title: 'أطلال الصحراء',
      subtitle: 'أسرار تحت الرمال',
      locked: true,
      lockHint: 'أكمل أرض الثلج لفتح هذا العالم',
      gradient: [Color(0xFF9A5B1E), Color(0xFFF2C879)],
      icon: Icons.temple_buddhist_rounded,
    ),
  ];
}

/// Player identity + progression shown in the header.
@immutable
class MegaHomePlayer {
  const MegaHomePlayer({
    this.name = 'بطل الألغاز',
    this.level = 1,
    this.xp = 0,
    this.xpForNextLevel = 100,
    this.coins = 0,
    this.gems = 0,
    this.justLeveledUp = false,
  });

  final String name;
  final int level;
  final int xp;
  final int xpForNextLevel;
  final int coins;

  /// Second wallet currency. If the live economy has no gems, the
  /// integrator may map hints here and relabel via `gemLabel`.
  final int gems;

  /// Set for one visit after a level-up to play the shimmer celebration.
  final bool justLeveledUp;

  double get xpFraction {
    if (xpForNextLevel <= 0) return 0;
    return (xp / xpForNextLevel).clamp(0.0, 1.0).toDouble();
  }

  int get xpRemaining =>
      (xpForNextLevel - xp).clamp(0, 1 << 31).toInt();
}

/// Daily-hub state: wheel, daily challenge, missions, streak.
@immutable
class MegaHomeDaily {
  const MegaHomeDaily({
    this.wheelFreeSpin = false,
    this.dailyChallengeDone = false,
    this.dailyChallengeHint = 'لغز جديد كل يوم',
    this.missionsDone = 0,
    this.missionsTotal = 0,
    this.missionsClaimable = 0,
    this.streakDays = 0,
  });

  final bool wheelFreeSpin;
  final bool dailyChallengeDone;

  /// e.g. a countdown label supplied by the integrator («ينتهي بعد ٣ ساعات»).
  final String dailyChallengeHint;
  final int missionsDone;
  final int missionsTotal;

  /// Completed-but-unclaimed missions; >0 shows a «جاهز للاستلام» badge.
  final int missionsClaimable;
  final int streakDays;

  double get missionsFraction {
    if (missionsTotal <= 0) return 0;
    return (missionsDone / missionsTotal).clamp(0.0, 1.0).toDouble();
  }
}

/// Optional event banner slot content. Null hides the banner entirely.
@immutable
class MegaHomeEvent {
  const MegaHomeEvent({
    required this.title,
    this.subtitle = '',
    this.ctaLabel = 'شارك الآن',
    this.gradient = const [Color(0xFF6A3DF0), Color(0xFFB388FF)],
    this.icon = Icons.celebration_rounded,
  });

  final String title;
  final String subtitle;
  final String ctaLabel;
  final List<Color> gradient;
  final IconData icon;
}

/// 1234567 -> "1,234,567". Western digits, matching in-game numerals.
String megaHomeFormatCount(int value) {
  final negative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer(negative ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}
