import 'models.dart';

/// Retention loops (wave 4) — display-only projection of server state.
///
/// The server owns every number here (GET `retention`): streak days,
/// freezes, comeback tier, league division/points, season XP/levels and
/// event windows. This file only turns that payload into typed views and
/// Arabic/English labels; it never computes a reward the server would
/// honour, and claim buttons only name which server-defined reward to
/// claim.
class RetentionView {
  RetentionView(this.state);
  final Map<String, dynamic> state;

  Map<String, dynamic> get streak => obj(state['streak']);
  Map<String, dynamic> get comeback => obj(state['comeback']);
  Map<String, dynamic> get league => obj(state['league']);
  Map<String, dynamic> get season => obj(state['season']);
  Map<String, dynamic> get events => obj(state['events']);

  int get streakDays => number(streak['streak_days']);
  bool get activeToday => streak['active_today'] == true;
  int get freezes => number(streak['freezes']);
  int get freezeCap => number(streak['freeze_cap']);
  int get freezeCostCoins => number(streak['freeze_cost_coins']);
  Map<String, dynamic>? get repair =>
      streak['repair'] is Map ? obj(streak['repair']) : null;
  bool get canBuyFreeze => freezes < freezeCap;

  bool get comebackPending => comeback['pending'] == true;
  int get comebackTierDays => number(comeback['tier_days']);
  Map<String, dynamic> get comebackReward => obj(comeback['reward']);

  bool get leagueEnabled => league['enabled'] == true;
  int get division => number(league['division']);
  List<dynamic> get divisions => arr(league['divisions']);
  List<dynamic> get leagueRows => arr(league['rows']);
  int get promoteTop => number(league['promote_top'], 5);
  int get relegateBottom => number(league['relegate_bottom'], 5);
  String divisionName(bool arabic) {
    if (division < 0 || division >= divisions.length) return '';
    final d = obj(divisions[division]);
    return '${arabic ? d['name_ar'] ?? '' : d['name_en'] ?? ''}';
  }

  /// Zone for a 1-based rank inside a cohort of [cohortSize].
  String leagueZone(int rank, int cohortSize) {
    if (rank <= promoteTop) return 'promotion';
    if (cohortSize > promoteTop + relegateBottom &&
        rank > cohortSize - relegateBottom) {
      return 'relegation';
    }
    return 'safe';
  }

  int get seasonXp => number(season['xp']);
  int get seasonLevel => number(season['level']);
  bool get seasonActive => season['active'] == true;
  List<dynamic> get seasonLevels => arr(season['levels']);
  String seasonName(bool arabic) =>
      '${arabic ? season['name_ar'] ?? '' : season['name_en'] ?? ''}';

  /// XP still needed for the next locked level, or null at max level.
  int? get xpToNextLevel {
    for (final raw in seasonLevels) {
      final level = obj(raw);
      if (level['unlocked'] != true) {
        final need = number(level['xp_required']) - seasonXp;
        return need < 0 ? 0 : need;
      }
    }
    return null;
  }

  Map<String, dynamic> get doubleCoins => obj(events['double_coins_weekend']);
  bool get doubleCoinsActive => doubleCoins['active'] == true;
  int get coinMultiplier => number(doubleCoins['multiplier'], 1);

  Map<String, dynamic> get rush => obj(events['puzzle_rush']);
  bool get rushEnabled => rush['enabled'] == true;
  int get rushDurationMinutes => number(rush['duration_minutes'], 15);
  int get rushRunsToday => number(rush['runs_today']);
  int get rushMaxRuns => number(rush['max_runs_per_day'], 3);
  Map<String, dynamic>? get activeRun =>
      rush['active_run'] is Map ? obj(rush['active_run']) : null;
  bool get canStartRush => rushEnabled && rushRunsToday < rushMaxRuns;
}

/// Human label for a server reward map, e.g. «٥٠٠ عملة + تلميحان».
String retentionRewardLabel(Map<String, dynamic> reward, bool arabic) {
  final parts = <String>[];
  void add(String key, String ar, String en) {
    final n = number(reward[key]);
    if (n > 0) parts.add(arabic ? '$n $ar' : '$n $en');
  }

  add('coins', 'عملة', 'coins');
  add('hints', 'تلميح', 'hints');
  add('shuffle_uses', 'خلط', 'shuffles');
  add('full_image_uses', 'صورة كاملة', 'full images');
  return parts.join(' + ');
}
