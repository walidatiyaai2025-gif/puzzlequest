/// Pure models + display policy for events, seasons and double-coins.
///
/// Server-authoritative: the backend owns event schedules, season XP,
/// premium ownership, claim state and every reward grant. These types only
/// carry server-provided state into the UI and derive labels / progress /
/// claim-button availability. Nothing here grants, predicts or caches a
/// reward; claiming always goes through a host callback to the server.
library;

enum GameEventKind { season, limited, doubleCoins, puzzleRush, daily }

extension GameEventKindAr on GameEventKind {
  String get labelAr => switch (this) {
        GameEventKind.season => 'موسم',
        GameEventKind.limited => 'حدث محدود',
        GameEventKind.doubleCoins => 'عملات مضاعفة',
        GameEventKind.puzzleRush => 'سباق الألغاز',
        GameEventKind.daily => 'يومي',
      };
}

/// One scheduled event as delivered by the server (times already converted
/// to the device's local zone by the host layer).
class GameEvent {
  const GameEvent({
    required this.id,
    required this.titleAr,
    required this.kind,
    required this.startsAt,
    required this.endsAt,
    this.subtitleAr = '',
    this.rewardLabelAr = '',
  });

  final String id;
  final String titleAr;
  final String subtitleAr;
  final GameEventKind kind;
  final DateTime startsAt;
  final DateTime endsAt;

  /// Server-written reward summary, e.g. `حتى ٥٠٠ عملة`. Display only.
  final String rewardLabelAr;

  bool isLiveAt(DateTime now) => !now.isBefore(startsAt) && now.isBefore(endsAt);
  bool isUpcomingAt(DateTime now) => now.isBefore(startsAt);
  bool hasEndedAt(DateTime now) => !now.isBefore(endsAt);

  /// Time until the event ends (live), starts (upcoming) or zero (ended).
  Duration remainingAt(DateTime now) {
    if (isUpcomingAt(now)) return startsAt.difference(now);
    if (isLiveAt(now)) return endsAt.difference(now);
    return Duration.zero;
  }

  String statusLabelAr(DateTime now) {
    if (isLiveAt(now)) return 'جارٍ الآن';
    if (isUpcomingAt(now)) return 'يبدأ قريباً';
    return 'انتهى';
  }

  /// True when the event covers any part of [day] (date-only comparison).
  bool coversDay(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    final first = DateTime(startsAt.year, startsAt.month, startsAt.day);
    final last = DateTime(endsAt.year, endsAt.month, endsAt.day);
    return !d.isBefore(first) && !d.isAfter(last);
  }
}

/// Arabic countdown label, e.g. `يومان و٣ ساعات`, `٥ ساعات و١٢ دقيقة`,
/// `٤٥ ثانية`. Western digits are kept to match the rest of the game HUD.
String formatCountdownAr(Duration d) {
  if (d <= Duration.zero) return 'انتهى';
  final days = d.inDays;
  final hours = d.inHours % 24;
  final minutes = d.inMinutes % 60;
  final seconds = d.inSeconds % 60;
  String unit(int n, String one, String two, String few, String many) {
    if (n == 1) return one;
    if (n == 2) return two;
    if (n >= 3 && n <= 10) return '$n $few';
    return '$n $many';
  }

  final parts = <String>[
    if (days > 0) unit(days, 'يوم واحد', 'يومان', 'أيام', 'يوماً'),
    if (hours > 0) unit(hours, 'ساعة واحدة', 'ساعتان', 'ساعات', 'ساعة'),
    if (days == 0 && minutes > 0)
      unit(minutes, 'دقيقة واحدة', 'دقيقتان', 'دقائق', 'دقيقة'),
    if (days == 0 && hours == 0 && minutes == 0 && seconds > 0)
      unit(seconds, 'ثانية واحدة', 'ثانيتان', 'ثوانٍ', 'ثانية'),
  ];
  return parts.isEmpty ? 'أقل من دقيقة' : parts.join(' و');
}

/// `HH:MM:SS` / `MM:SS` clock label for HUD timers.
String formatClock(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

const List<String> arabicMonthNames = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];

/// Weekday headers, Sunday first (the calendar grid's column order).
const List<String> arabicWeekdayShort = [
  'الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت',
];

class CalendarDay {
  const CalendarDay({
    required this.date,
    required this.inMonth,
    required this.isToday,
    required this.events,
  });

  final DateTime date;
  final bool inMonth;
  final bool isToday;
  final List<GameEvent> events;

  bool get hasEvents => events.isNotEmpty;
  bool get hasLiveEvent => events.any((e) => e.isLiveAt(date));
}

/// Builds the month grid (Sunday-first, whole weeks only, 28/35/42 cells).
/// Adjacent-month days pad the first/last weeks with [CalendarDay.inMonth]
/// false. Events are attached to every day they cover.
List<CalendarDay> buildMonthGrid({
  required int year,
  required int month,
  required DateTime today,
  required List<GameEvent> events,
}) {
  final first = DateTime(year, month, 1);
  final daysInMonth = DateTime(year, month + 1, 0).day;
  // Dart weekday: Mon=1 .. Sun=7; Sunday-first offset:
  final offset = first.weekday % 7;
  final cellCount = ((offset + daysInMonth + 6) ~/ 7) * 7;
  final todayDate = DateTime(today.year, today.month, today.day);
  return List<CalendarDay>.generate(cellCount, (i) {
    final date = DateTime(year, month, 1 - offset + i);
    return CalendarDay(
      date: date,
      inMonth: date.month == month,
      isToday: date == todayDate,
      events: events.where((e) => e.coversDay(date)).toList(),
    );
  });
}

/// Events live at [now], soonest-ending first (banner priority order).
List<GameEvent> liveEventsAt(List<GameEvent> events, DateTime now) {
  final live = events.where((e) => e.isLiveAt(now)).toList()
    ..sort((a, b) => a.endsAt.compareTo(b.endsAt));
  return live;
}

/// Next upcoming event, or null when none is scheduled.
GameEvent? nextUpcomingEvent(List<GameEvent> events, DateTime now) {
  final upcoming = events.where((e) => e.isUpcomingAt(now)).toList()
    ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  return upcoming.isEmpty ? null : upcoming.first;
}

// ---------------------------------------------------------------------------
// Season pass
// ---------------------------------------------------------------------------

enum SeasonRewardKind { coins, hints, gems, item }

class SeasonReward {
  const SeasonReward({
    required this.kind,
    this.amount = 0,
    this.itemLabelAr = '',
  });

  final SeasonRewardKind kind;
  final int amount;

  /// Server-written item name when [kind] is [SeasonRewardKind.item].
  final String itemLabelAr;

  String get labelAr => switch (kind) {
        SeasonRewardKind.coins => '$amount عملة',
        SeasonRewardKind.hints => '$amount تلميح',
        SeasonRewardKind.gems => '$amount جوهرة',
        SeasonRewardKind.item => itemLabelAr,
      };
}

class SeasonTier {
  const SeasonTier({
    required this.tier,
    required this.xpRequired,
    required this.freeReward,
    required this.premiumReward,
    this.freeClaimed = false,
    this.premiumClaimed = false,
  });

  /// 1-based tier number.
  final int tier;

  /// Cumulative season XP needed to unlock this tier.
  final int xpRequired;
  final SeasonReward freeReward;
  final SeasonReward premiumReward;

  /// Server-confirmed claim flags (never set locally after a tap).
  final bool freeClaimed;
  final bool premiumClaimed;
}

enum TierClaimState { locked, claimable, claimed, premiumLocked }

class SeasonPassState {
  const SeasonPassState({
    required this.seasonTitleAr,
    required this.endsAt,
    required this.currentXp,
    required this.premiumOwned,
    required this.tiers,
  });

  final String seasonTitleAr;
  final DateTime endsAt;

  /// Server-owned season XP.
  final int currentXp;

  /// Server-confirmed premium ownership (purchase happens outside this UI).
  final bool premiumOwned;

  /// Tiers in ascending [SeasonTier.tier] order.
  final List<SeasonTier> tiers;

  bool isUnlocked(SeasonTier t) => currentXp >= t.xpRequired;

  /// Highest unlocked tier number, 0 when none is unlocked yet.
  int get currentTier {
    var result = 0;
    for (final t in tiers) {
      if (isUnlocked(t) && t.tier > result) result = t.tier;
    }
    return result;
  }

  SeasonTier? get nextTier {
    for (final t in tiers) {
      if (!isUnlocked(t)) return t;
    }
    return null;
  }

  bool get isMaxed => tiers.isNotEmpty && nextTier == null;

  /// XP earned inside the current tier band.
  int get xpIntoTier {
    final current = currentTier;
    if (current == 0) return currentXp;
    final base = tiers.firstWhere((t) => t.tier == current).xpRequired;
    return currentXp - base;
  }

  /// XP span of the current tier band (0 when maxed).
  int get xpBandSize {
    final next = nextTier;
    if (next == null) return 0;
    final current = currentTier;
    final base = current == 0
        ? 0
        : tiers.firstWhere((t) => t.tier == current).xpRequired;
    return next.xpRequired - base;
  }

  /// 0..1 progress toward the next tier (1 when maxed).
  double get progressToNextTier {
    if (isMaxed) return 1;
    final band = xpBandSize;
    if (band <= 0) return 0;
    return (xpIntoTier / band).clamp(0.0, 1.0).toDouble();
  }

  int get xpToNextTier {
    final next = nextTier;
    if (next == null) return 0;
    final left = next.xpRequired - currentXp;
    return left < 0 ? 0 : left;
  }

  TierClaimState claimStateFor(SeasonTier t, {required bool premium}) {
    if (premium && !premiumOwned) return TierClaimState.premiumLocked;
    final claimed = premium ? t.premiumClaimed : t.freeClaimed;
    if (claimed) return TierClaimState.claimed;
    if (!isUnlocked(t)) return TierClaimState.locked;
    return TierClaimState.claimable;
  }

  /// Number of rewards waiting to be claimed right now.
  int get claimableCount {
    var n = 0;
    for (final t in tiers) {
      if (claimStateFor(t, premium: false) == TierClaimState.claimable) n++;
      if (claimStateFor(t, premium: true) == TierClaimState.claimable) n++;
    }
    return n;
  }
}

// ---------------------------------------------------------------------------
// Double-coins weekend
// ---------------------------------------------------------------------------

/// Server-scheduled double-coins window. The multiplier is applied by the
/// server when it credits a reward; this state only drives the visuals.
class DoubleCoinsState {
  const DoubleCoinsState({
    required this.multiplier,
    required this.startsAt,
    required this.endsAt,
  });

  final int multiplier;
  final DateTime startsAt;
  final DateTime endsAt;

  bool isActiveAt(DateTime now) =>
      multiplier > 1 && !now.isBefore(startsAt) && now.isBefore(endsAt);
  bool isUpcomingAt(DateTime now) => multiplier > 1 && now.isBefore(startsAt);

  String get badgeLabelAr => '×$multiplier';
  String get titleAr => 'عملات مضاعفة $badgeLabelAr';

  String statusLabelAr(DateTime now) {
    if (isActiveAt(now)) {
      return 'ينتهي خلال ${formatCountdownAr(endsAt.difference(now))}';
    }
    if (isUpcomingAt(now)) {
      return 'يبدأ خلال ${formatCountdownAr(startsAt.difference(now))}';
    }
    return 'غير مفعّلة الآن';
  }
}

/// Egypt's weekend (Friday–Saturday). Display hint only — whether double
/// coins actually run is decided by the server schedule above.
bool isEgyptWeekend(DateTime day) =>
    day.weekday == DateTime.friday || day.weekday == DateTime.saturday;
