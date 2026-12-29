import 'models.dart';

/// Pure display policy for the daily challenge.
///
/// The server owns the pick, the attempt, the streak, the leaderboard and
/// every reward (GET/POST `daily-challenge*`); this file only turns that
/// state into labels and button availability so it can be unit-tested
/// without widgets. Nothing here grants, predicts or caches a reward.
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
  bool get claimable => entry['claimable'] == true;
  bool get claimed => entry['claimed'] == true;
  int get streakDays => number(state['streak_days']);
  int get nextStreakDay => number(state['next_streak_day'], 1);
  int get wheelStreakDays => number(state['wheel_streak_days']);
  List<Map<String, dynamic>> get rewardTiers =>
      arr(state['reward_tiers']).map(obj).toList();
  List<String> get pendingClaimDates =>
      arr(state['pending_claim_dates']).map((e) => '$e').toList();
  bool get guideTipDue => notStarted;
}

/// `mm:ss` for a leaderboard elapsed time; language-neutral digits.
String formatDailyElapsed(int elapsedMs) {
  final totalSeconds = (elapsedMs / 1000).ceil().clamp(0, 359999);
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// Reward label parts, e.g. `300 عملة + 2 تلميح` / `300 coins + 2 hints`.
String dailyRewardLabel(Map<String, dynamic> reward, bool arabic) {
  final coins = number(reward['coins']), hints = number(reward['hints']);
  final parts = <String>[
    if (coins > 0) arabic ? '$coins عملة' : '$coins coins',
    if (hints > 0) arabic ? '$hints تلميح' : '$hints hints',
  ];
  return parts.join(' + ');
}
