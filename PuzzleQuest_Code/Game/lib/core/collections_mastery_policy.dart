import 'models.dart';

/// Pure display policy for collections / albums / mastery / badges.
///
/// The server (CollectionsMastery) owns album progress, mastery points
/// and badge earning/claiming; this file only turns that state into
/// labels, fractions and button availability so it can be unit-tested
/// without widgets. Nothing here derives "earned" or "claimable" from
/// local progress, grants a badge, or predicts a reward — badges carry
/// no economic reward, and a claim is a one-time server stamp whose
/// retry returns `duplicate: true`.
class CollectionsMasteryView {
  const CollectionsMasteryView(this.state);
  final Map<String, dynamic> state;

  List<Map<String, dynamic>> get albums =>
      arr(state['albums']).map(obj).toList();
  Map<String, dynamic> get albumTotals => obj(state['album_totals']);
  Map<String, dynamic> get mastery => obj(state['mastery']);
  List<Map<String, dynamic>> get masteryLevels =>
      arr(mastery['levels']).map(obj).toList();
  List<Map<String, dynamic>> get badges =>
      arr(state['badges']).map(obj).toList();

  int get collected => number(albumTotals['collected']);
  int get albumTotal => number(albumTotals['total']);
  int get albumPercent => number(albumTotals['percent']).clamp(0, 100).toInt();
  int get totalMasteryPoints => number(mastery['total_points']);
  int get masterLevels => number(mastery['master_levels']);
  int get noHintLevels => number(mastery['no_hint_levels']);
  int get speedLevels => number(mastery['speed_levels']);
  int get largePieceLevels => number(mastery['large_piece_levels']);

  /// Server-flagged claimable badges only; never recomputed locally.
  List<Map<String, dynamic>> get claimableBadges =>
      badges.where((b) => b['claimable'] == true).toList();
  List<String> get claimableBadgeIds =>
      arr(state['claimable_badge_ids']).map((e) => '$e').toList();
  bool get hasClaimableBadge => claimableBadges.isNotEmpty;

  Map<String, dynamic>? albumForWorld(String worldId) {
    for (final album in albums) {
      if ('${album['world_id']}' == worldId) return album;
    }
    return null;
  }

  Map<String, dynamic>? masteryForLevel(String levelId) {
    for (final level in masteryLevels) {
      if ('${level['level_id']}' == levelId) return level;
    }
    return null;
  }
}

/// Album completion fraction in [0, 1]; an empty album is 0, not NaN.
double albumFraction(Map<String, dynamic> album) {
  final total = number(album['total']);
  if (total <= 0) return 0;
  return (number(album['collected']) / total).clamp(0.0, 1.0).toDouble();
}

/// `3 / 5 · 60%` — language-neutral digits, server percent preferred.
String albumProgressLabel(Map<String, dynamic> album) {
  final collected = number(album['collected']);
  final total = number(album['total']);
  final percent = album.containsKey('percent')
      ? number(album['percent']).clamp(0, 100).toInt()
      : (total <= 0 ? 0 : (collected * 100) ~/ total);
  return '$collected / $total · $percent%';
}

/// Badge progress fraction in [0, 1] from server current/target.
double badgeFraction(Map<String, dynamic> badge) {
  final target = number(badge['progress_target']);
  if (target <= 0) return badge['earned'] == true ? 1 : 0;
  return (number(badge['progress_current']) / target).clamp(0.0, 1.0).toDouble();
}

/// Localized mastery tier label; unknown tiers fall back to bronze/none
/// by points so a newer server tier never renders blank.
String masteryTierLabel(Map<String, dynamic> level, bool arabic) {
  final tier = '${level['tier'] ?? ''}';
  return switch (tier) {
    'master' => arabic ? 'إتقان كامل' : 'Master',
    'gold' => arabic ? 'ذهبي' : 'Gold',
    'silver' => arabic ? 'فضي' : 'Silver',
    'bronze' => arabic ? 'برونزي' : 'Bronze',
    _ => arabic ? 'غير مكتمل' : 'Not mastered yet',
  };
}

/// One-line mastery summary, e.g. `Master · 90 · no hints · 36 pieces`.
String masterySummaryLabel(Map<String, dynamic> level, bool arabic) {
  final parts = <String>[
    masteryTierLabel(level, arabic),
    '${number(level['points'])}',
    if (level['no_hint'] == true) arabic ? 'بدون تلميحات' : 'no hints',
    if (number(level['piece_count']) > 0)
      arabic
          ? '${number(level['piece_count'])} قطعة'
          : '${number(level['piece_count'])} pieces',
  ];
  return parts.join(' · ');
}
