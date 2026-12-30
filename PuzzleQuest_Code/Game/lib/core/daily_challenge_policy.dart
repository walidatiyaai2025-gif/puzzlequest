import 'models.dart';

/// Pure display policy for the daily challenge.
///
/// The server owns the pick, the attempt, the streak, the leaderboard and
/// every reward (GET/POST `daily-challenge*`); this file only turns that
/// state into labels and button availability so it can be unit-tested
/// without widgets. Nothing here grants, predicts or caches a reward, and
/// nothing here invents data: the optional difficulty options, streak
/// calendar and mission hooks below render ONLY when the server sends
/// them (`difficulties`, `calendar`/`streak_calendar`, `missions`/
/// `mission_hooks`); when absent the screen falls back to the single
/// server-picked level and the numeric streak, with no fake rows.

/// Display difficulty derived from the server's piece count. The shipped
/// piece counts are 16/36/64/100, i.e. easy/medium/hard(/hard).
enum DailyDifficulty { easy, medium, hard, unknown }

DailyDifficulty dailyDifficultyForPieces(int pieceCount) {
  if (pieceCount <= 0) return DailyDifficulty.unknown;
  if (pieceCount <= 25) return DailyDifficulty.easy;
  if (pieceCount <= 49) return DailyDifficulty.medium;
  return DailyDifficulty.hard;
}

DailyDifficulty dailyDifficultyFromKey(String key) => switch (key) {
      'easy' => DailyDifficulty.easy,
      'medium' || 'normal' => DailyDifficulty.medium,
      'hard' => DailyDifficulty.hard,
      _ => DailyDifficulty.unknown,
    };

String dailyDifficultyKey(DailyDifficulty difficulty) => switch (difficulty) {
      DailyDifficulty.easy => 'easy',
      DailyDifficulty.medium => 'medium',
      DailyDifficulty.hard => 'hard',
      DailyDifficulty.unknown => '',
    };

String dailyDifficultyLabel(DailyDifficulty difficulty, bool arabic) =>
    switch (difficulty) {
      DailyDifficulty.easy => arabic ? 'سهل' : 'Easy',
      DailyDifficulty.medium => arabic ? 'متوسط' : 'Medium',
      DailyDifficulty.hard => arabic ? 'صعب' : 'Hard',
      DailyDifficulty.unknown => '',
    };

/// One server-offered difficulty option (`state.difficulties[]`).
/// [levelId] is what the screen hands to gameplay; an option without a
/// level id is display-only and never playable from the client.
class DailyDifficultyOption {
  const DailyDifficultyOption({
    required this.difficulty,
    required this.levelId,
    required this.pieceCount,
    required this.entryState,
    required this.reward,
  });

  final DailyDifficulty difficulty;
  final String levelId;
  final int pieceCount;

  /// Per-option attempt state when the server tracks one
  /// (`playing`/`paused`/`completed`/`timed_out`/`claimed`), else ''.
  final String entryState;
  final Map<String, dynamic> reward;

  String get key => dailyDifficultyKey(difficulty);
  bool get playable =>
      levelId.isNotEmpty &&
      entryState != 'completed' &&
      entryState != 'timed_out' &&
      entryState != 'claimed';
}

/// One server-reported day in the streak calendar
/// (`state.calendar[]` / `state.streak_calendar[]`).
class DailyCalendarDay {
  const DailyCalendarDay({
    required this.dateUtc,
    required this.status,
    required this.isToday,
  });

  final String dateUtc;

  /// Normalized: `claimed`, `completed`, `today`, `missed`, `upcoming`,
  /// or `unknown` (unrecognized server value, rendered neutrally).
  final String status;
  final bool isToday;

  bool get done => status == 'claimed' || status == 'completed';
}

/// One server-reported mission hook (`state.missions[]` /
/// `state.mission_hooks[]` / `state.related_missions[]`): a daily-linked
/// mission the server wants surfaced here. Display-only on this screen;
/// claiming stays on the missions screen/server.
class DailyMissionHook {
  const DailyMissionHook({
    required this.id,
    required this.title,
    required this.progress,
    required this.target,
    required this.claimable,
    required this.completed,
    required this.reward,
  });

  final String id;
  final Map<String, dynamic> title;
  final int progress;
  final int target;
  final bool claimable;
  final bool completed;
  final Map<String, dynamic> reward;

  double get fraction =>
      target <= 0 ? 0 : (progress / target).clamp(0.0, 1.0).toDouble();
}

final _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

class DailyChallengeView {
  const DailyChallengeView(this.state);
  final Map<String, dynamic> state;

  bool get enabled => state['enabled'] == true;
  bool get available => enabled && state['available'] == true;
  String get dateUtc => '${state['date_utc'] ?? ''}';
  Map<String, dynamic> get level => obj(state['level']);
  Map<String, dynamic> get entry => obj(state['entry']);
  bool get hasEntry => entry.isNotEmpty;
  String get entryState => '${entry['state'] ?? ''}';
  bool get notStarted => available && !hasEntry;
  bool get resumable =>
      available && (entryState == 'playing' || entryState == 'paused');
  bool get completed => entryState == 'completed';
  bool get timedOut => entryState == 'timed_out';

  /// An entry state this build does not know: show a refresh prompt
  /// instead of a dead card with no action and no explanation.
  bool get unknownEntryState =>
      hasEntry && !resumable && !completed && !timedOut;

  /// Claimable only makes sense on a completed entry; never trust the
  /// flag alone on a playing/timed-out row.
  bool get claimable => completed && entry['claimable'] == true;
  bool get claimed => entry['claimed'] == true;
  int get streakDays => number(state['streak_days']);

  /// Server value when sane, else derived (streak + 1) so an older
  /// server omitting it cannot render "finishing today makes day 1"
  /// next to a 5-day streak.
  int get nextStreakDay {
    final server = number(state['next_streak_day']);
    return server > streakDays ? server : streakDays + 1;
  }

  int get wheelStreakDays => number(state['wheel_streak_days']);
  List<Map<String, dynamic>> get rewardTiers =>
      arr(state['reward_tiers']).map(obj).toList();

  /// Streak bonus economics (`state.streak_bonus`), 0 when not sent.
  int get streakBonusCoinsPerDay =>
      number(obj(state['streak_bonus'])['coins_per_day']);
  int get streakBonusCapCoins =>
      number(obj(state['streak_bonus'])['cap_coins']);

  /// When today's challenge resets (`state.next_reset_at`, ISO UTC).
  DateTime? get nextResetAt =>
      DateTime.tryParse('${state['next_reset_at'] ?? ''}')?.toUtc();

  /// Unclaimed completed days other than today: validated, de-duplicated,
  /// newest first. Malformed dates never reach a claim request.
  List<String> get pendingClaimDates {
    final dates = <String>{
      for (final raw in arr(state['pending_claim_dates']))
        if (_datePattern.hasMatch('$raw') && '$raw' != dateUtc) '$raw',
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    return dates;
  }

  bool get guideTipDue => notStarted;

  // --- 3 difficulties -------------------------------------------------

  /// Difficulty of the single server-picked level (always derivable
  /// from its piece count, even with no `difficulties` array).
  DailyDifficulty get levelDifficulty {
    final fromKey = dailyDifficultyFromKey(
        '${state['difficulty'] ?? entry['difficulty'] ?? level['difficulty'] ?? ''}');
    return fromKey != DailyDifficulty.unknown
        ? fromKey
        : dailyDifficultyForPieces(number(level['piece_count']));
  }

  /// Server-offered difficulty options, de-duplicated by difficulty and
  /// ordered easy → hard. Empty when the server offers one fixed level.
  List<DailyDifficultyOption> get difficulties {
    final byKey = <String, DailyDifficultyOption>{};
    for (final raw in arr(state['difficulties'])) {
      final option = obj(raw);
      final pieces = number(option['piece_count'] ??
          obj(option['level'])['piece_count']);
      var difficulty = dailyDifficultyFromKey(
          '${option['key'] ?? option['difficulty'] ?? option['id'] ?? ''}');
      if (difficulty == DailyDifficulty.unknown) {
        difficulty = dailyDifficultyForPieces(pieces);
      }
      if (difficulty == DailyDifficulty.unknown) continue;
      byKey.putIfAbsent(
        dailyDifficultyKey(difficulty),
        () => DailyDifficultyOption(
          difficulty: difficulty,
          levelId:
              '${option['level_id'] ?? obj(option['level'])['id'] ?? ''}',
          pieceCount: pieces,
          entryState: '${option['state'] ?? option['entry_state'] ?? ''}',
          reward: obj(option['reward']),
        ),
      );
    }
    return byKey.values.toList()
      ..sort((a, b) => a.difficulty.index.compareTo(b.difficulty.index));
  }

  /// True only when the server really offers a choice (>1 option).
  bool get hasDifficultyChoice => difficulties.length > 1;

  /// The option the attempt belongs to / defaults to: the entry's or
  /// level's difficulty when offered, else the first playable option.
  DailyDifficultyOption? get defaultDifficultyOption {
    final options = difficulties;
    if (options.isEmpty) return null;
    for (final option in options) {
      if (option.difficulty == levelDifficulty) return option;
    }
    for (final option in options) {
      if (option.playable) return option;
    }
    return options.first;
  }

  // --- Streak calendar ------------------------------------------------

  /// Server-reported calendar days, oldest → newest, de-duplicated,
  /// capped to the most recent 14. Empty when the server sends none —
  /// the screen then shows the numeric streak only (no invented dots).
  List<DailyCalendarDay> get calendarDays {
    final sent =
        state['calendar'] ?? state['streak_calendar'] ?? state['history'];
    // Accept both a bare day list and the unified-streak map shape
    // (`calendar: {month, today, days: [...]}` from PlayerStreak).
    final raw = sent is Map ? sent['days'] : sent;
    final byDate = <String, DailyCalendarDay>{};
    for (final item in arr(raw)) {
      final day = obj(item);
      final date = '${day['date_utc'] ?? day['date'] ?? ''}';
      if (!_datePattern.hasMatch(date)) continue;
      final isToday =
          day['is_today'] == true || day['today'] == true || date == dateUtc;
      final serverStatus = '${day['state'] ?? day['status'] ?? ''}';
      final status = switch (serverStatus) {
        'claimed' => 'claimed',
        'completed' || 'done' || 'active' || 'frozen' => 'completed',
        'missed' || 'skipped' || 'timed_out' => 'missed',
        'upcoming' || 'future' || 'locked' => 'upcoming',
        'today' || 'today_pending' || 'current' || 'playing' || 'paused' =>
          'today',
        _ => day['claimed'] == true
            ? 'claimed'
            : day['completed'] == true
                ? 'completed'
                : isToday
                    ? 'today'
                    : 'unknown',
      };
      byDate[date] =
          DailyCalendarDay(dateUtc: date, status: status, isToday: isToday);
    }
    final days = byDate.values.toList()
      ..sort((a, b) => a.dateUtc.compareTo(b.dateUtc));
    if (days.length <= 14) return days;
    // A month-shaped calendar would otherwise end on future days:
    // window around today (10 back, today, up to 3 ahead).
    final todayIndex = days.indexWhere((d) => d.isToday);
    if (todayIndex < 0) return days.sublist(days.length - 14);
    // Prefer 10 back / today / 3 ahead, but extend the other side
    // when today sits near an edge so the window always shows 14.
    final start = (todayIndex - 10).clamp(0, days.length - 14);
    return days.sublist(start, start + 14);
  }

  // --- Mission hooks --------------------------------------------------

  /// Server-reported daily-linked missions. Empty when none are sent.
  List<DailyMissionHook> get missionHooks {
    final raw =
        state['missions'] ?? state['mission_hooks'] ?? state['related_missions'];
    final hooks = <DailyMissionHook>[];
    final seen = <String>{};
    for (final item in arr(raw)) {
      final mission = obj(item);
      final id = '${mission['id'] ?? ''}';
      final title = mission['name'] ?? mission['title'];
      if (id.isEmpty && title == null) continue;
      if (id.isNotEmpty && !seen.add(id)) continue;
      final status = '${mission['state'] ?? mission['status'] ?? ''}';
      hooks.add(DailyMissionHook(
        id: id,
        title: title is Map
            ? obj(title)
            : {'ar': '${title ?? ''}', 'en': '${title ?? ''}'},
        progress: number(mission['progress']),
        target: number(mission['target'] ?? mission['goal']),
        claimable:
            mission['claimable'] == true || status == 'claimable',
        completed: mission['completed'] == true ||
            status == 'completed' ||
            status == 'claimed',
        reward: obj(mission['reward']),
      ));
    }
    return hooks;
  }
}

/// `mm:ss` for a leaderboard elapsed time; language-neutral digits.
String formatDailyElapsed(int elapsedMs) {
  final totalSeconds = (elapsedMs / 1000).ceil().clamp(0, 359999);
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// Reward label parts, e.g. `300 عملة + 2 تلميح` / `300 coins + 2 hints`.
/// Empty string when the server sent no reward amounts — callers must
/// then use a plain "claim" label instead of a dangling colon.
String dailyRewardLabel(Map<String, dynamic> reward, bool arabic) {
  final coins = number(reward['coins']), hints = number(reward['hints']);
  final parts = <String>[
    if (coins > 0)
      arabic ? '$coins عملة' : (coins == 1 ? '1 coin' : '$coins coins'),
    if (hints > 0)
      arabic ? '$hints تلميح' : (hints == 1 ? '1 hint' : '$hints hints'),
  ];
  return parts.join(' + ');
}
